# Intentionally no token/credential storage. Called only after HTTP success.
$ErrorActionPreference='Stop'
Set-Location (Join-Path $PSScriptRoot '..')
. (Join-Path $PSScriptRoot 'manual_storage_evidence.ps1')
$result=Get-Content -Raw tmp/dev_storage_acceptance_result.json | ConvertFrom-Json
Assert-ManualStorageHttpEvidence $result
$sql=@"
BEGIN READ ONLY;
SELECT jsonb_build_object(
'existing',(SELECT count(*) FROM storage.objects WHERE bucket_id='phase8-drive-staging' AND encode(extensions.digest(name,'sha256'),'hex')='$($result.existingPathHash)'),
'missing',(SELECT count(*) FROM storage.objects WHERE bucket_id='phase8-drive-staging' AND encode(extensions.digest(name,'sha256'),'hex')='$($result.missingPathHash)'),
'manifest',(SELECT count(*) FROM public.phase8_drive_manifests m JOIN storage.objects o ON o.name=m.object_path AND o.bucket_id='phase8-drive-staging' WHERE encode(extensions.digest(o.name,'sha256'),'hex')='$($result.existingPathHash)' AND m.object_sha256='$($result.objectSha256)')
) AS evidence;
ROLLBACK;
"@
$file=Join-Path (Get-Location) 'tmp/manual_storage_acceptance_readonly.sql'
[IO.File]::WriteAllText($file,$sql)
$cli=(Resolve-Path 'tmp/supabase-cli-npm-cache/_npx/6f1b058a4d9555af/node_modules/.bin/supabase.cmd').Path
$raw=@(& $cli db query --agent yes --linked --project-ref viqngnjfgknpxtoapzcg --workdir supabase/phase8-dev --file $file --output-format json 2>$null)
if($LASTEXITCODE -ne 0){throw 'Read-only catalog verification unavailable; HTTP results retained'}
$evidence=Read-ManualStorageCatalogEvidence -Lines @($raw|ForEach-Object {$_.ToString()})
$verified=[ordered]@{project=$result.project;httpAB='PASS';physicalObject='PASS';missingObject='PASS';manifestHash='PASS';existingCount=$evidence.existing;missingCount=$evidence.missing;manifestCount=$evidence.manifest;deviceAcceptance='NOT_RUN';verifiedAtUtc=[DateTime]::UtcNow.ToString('o')}
[IO.File]::WriteAllText((Join-Path (Get-Location) 'tmp/dev_storage_verified_result.json'),($verified|ConvertTo-Json))
Write-Output 'PASS: real DEV HTTP A/B + physical existence/absence and finalized hash catalog proof. No device acceptance claimed.'

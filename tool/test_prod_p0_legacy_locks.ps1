$ErrorActionPreference='Stop'
$passed=0
foreach($file in @('apply_prod_upgrade.ps1','deploy_prod_functions.ps1')){
 $output=@(& pwsh -NoProfile -File (Join-Path $PSScriptRoot $file) -PackageDirectory tmp/nonexistent 2>&1)
 if($LASTEXITCODE -eq 0 -or ($output -join ' ') -notmatch 'P0 preparation-only lock'){throw 'Legacy write tool did not reject before credentials/network'};$passed++
}
foreach($file in @('apply_prod_upgrade.ps1','deploy_prod_functions.ps1','audit_prod_policies.ps1','audit_prod_upgrade.ps1','prod_readiness_audit.ps1','r4_email_delivery.ps1','run_hosted_acceptance.ps1','test_prod_unauthenticated.ps1','verify_hosted_cleanup.ps1')){
 $s=Get-Content -Raw (Join-Path $PSScriptRoot $file);$guard=$s.IndexOf("throw 'P0 preparation-only lock")
 if($guard -lt 0){throw 'Missing retired-tool lock'}
 foreach($op in @('Import-Clixml','Invoke-WebRequest')){if($s.IndexOf($op) -ge 0 -and $s.IndexOf($op) -lt $guard){throw 'Sensitive operation precedes lock'}};$passed++
}
Write-Output "PASS $passed legacy-tool lock checks (including two actual invocation rejections)"

param([switch]$LibraryOnly,[switch]$UseProcessCredential)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'p2_prod_auth_transaction.ps1')

function Compare-P2TemplateMetadata {
    param([Collections.IDictionary]$Before,[Collections.IDictionary]$Current,[Collections.IDictionary]$Expected)
    $a=$Before['mailer_templates_custom_contents'];$b=$Current['mailer_templates_custom_contents']
    $comparison=Get-P2ConfigComparison $Before $Current $Expected
    $result=[ordered]@{decision='UNKNOWN';targetNonsecretMatch=$comparison.targetNonsecretMatch;signupClosed=$comparison.signupClosed;smtpCredentialStorage='UNVERIFIED_API_OPAQUE';otherProtectedMismatchFields=@($comparison.protectedMismatchFields|Where-Object {$_ -cne 'mailer_templates_custom_contents'});beforeType=$(if($null -eq $a){'null'}else{$a.GetType().Name});afterType=$(if($null -eq $b){'null'}else{$b.GetType().Name});metadataKeySetMatch=$false;details=@();otherTemplateBodiesUnchanged=$false}
    if($a -isnot [Collections.IDictionary] -or $b -isnot [Collections.IDictionary]){return $result}
    $keysA=@($a.Keys|Sort-Object);$keysB=@($b.Keys|Sort-Object)
    $result.metadataKeySetMatch=Test-P2DeepEqual $keysA $keysB
    $details=[Collections.Generic.List[object]]::new();$otherBodiesSame=$true
    $safeFlags=$a.Contains('MAILER_TEMPLATES_CONFIRMATION_CONTENT') -and $a.Contains('MAILER_TEMPLATES_RECOVERY_CONTENT') -and $b.Contains('MAILER_TEMPLATES_CONFIRMATION_CONTENT') -and $b.Contains('MAILER_TEMPLATES_RECOVERY_CONTENT')
    foreach($key in @($keysA+$keysB|Sort-Object -Unique)){
        # Metadata must consist only of canonical schema names, never arbitrary user data.
        if($key -cnotmatch '^MAILER_TEMPLATES_[A-Z_]+_CONTENT$'){$safeFlags=$false;continue}
        $field=$key.ToLowerInvariant();$approved=$field -cin @('mailer_templates_confirmation_content','mailer_templates_recovery_content')
        $oldFlag=if($a.Contains($key) -and $a[$key] -is [bool]){$a[$key]}else{$null}
        $newFlag=if($b.Contains($key) -and $b[$key] -is [bool]){$b[$key]}else{$null}
        $sameBody=$Before.Contains($field) -and $Current.Contains($field) -and (Test-P2DeepEqual $Before[$field] $Current[$field])
        if(-not $approved -and -not $sameBody){$otherBodiesSame=$false}
        if($null -eq $oldFlag -or $null -eq $newFlag -or ($approved -and $newFlag -ne $true) -or (-not $approved -and $oldFlag -ne $newFlag)){$safeFlags=$false}
        $details.Add([ordered]@{key=$key;beforeFlag=$oldFlag;afterFlag=$newFlag;bodyChanged=(-not $sameBody);approvedTemplate=$approved})
    }
    $result.details=@($details);$result.otherTemplateBodiesUnchanged=$otherBodiesSame
    if(-not $otherBodiesSame){$result.decision='REPAIR_REQUIRED'}
    elseif($result.metadataKeySetMatch -and $safeFlags -and $comparison.targetNonsecretMatch -and $comparison.signupClosed -and $result.otherProtectedMismatchFields.Count -eq 0){$result.decision='ACCEPTABLE'}
    return $result
}

if($LibraryOnly){return}
$root=Split-Path $PSScriptRoot
$recordPath=Join-Path $root 'tmp/p2-prod-auth-apply-result.json'
$intentPath=Join-Path $root 'tmp/p2-prod-auth-single-write-intent.json'
$outputPath=Join-Path $root 'tmp/p2-template-metadata-reconciliation.json'
$result=[ordered]@{decision='UNKNOWN';prodWriteAttempted=$false;emailSent=$false;smtpCredentialStorage='UNVERIFIED_API_OPAQUE'}
$handler=[Net.Http.HttpClientHandler]::new();$handler.AllowAutoRedirect=$false
$client=[Net.Http.HttpClient]::new($handler);$client.Timeout=[TimeSpan]::FromSeconds(30)
$secure=$null;$before=$null;$current=$null;$credential=$null;$artifactHashes=@{}
try {
    $record=Get-Content -LiteralPath $recordPath -Raw|ConvertFrom-Json -AsHashtable
    $intent=Get-Content -LiteralPath $intentPath -Raw|ConvertFrom-Json -AsHashtable
    if($intent.project -cne 'arwnbogcswisfesayosy' -or $intent.runId -cne $record.diagnostics.runId){throw 'run_identity_mismatch'}
    foreach($path in @($recordPath,$intentPath,$record.diagnostics.journalPath)){$artifactHashes[$path]=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash}
    $backup=$record.diagnostics.backupPath
    $expectedPrefix=[IO.Path]::GetFullPath((Join-Path $env:USERPROFILE 'AppData/Local/DriveIt/ProdAuthBackup/'))
    if(-not [IO.Path]::GetFullPath($backup).StartsWith($expectedPrefix,[StringComparison]::OrdinalIgnoreCase)){throw 'backup_path_mismatch'}
    if((Get-FileHash -LiteralPath $backup -Algorithm SHA256).Hash -cne $record.diagnostics.backupSha256){throw 'backup_hash_mismatch'}
    $saved=Import-Clixml -LiteralPath $backup;$pointer=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($saved)
    try{$before=[Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)|ConvertFrom-Json -AsHashtable}
    finally{[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer);$saved.Dispose()}
    if($UseProcessCredential){$credential=$env:SUPABASE_ACCESS_TOKEN}
    else{$secure=Read-Host 'Mevcut PROD management token (gizli, yalnız iki GET)' -AsSecureString;$credential=[Net.NetworkCredential]::new('',$secure).Password}
    if([string]::IsNullOrWhiteSpace($credential)){throw 'credential_missing'}
    $client.DefaultRequestHeaders.Authorization=[Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer',$credential.Trim());$credential=$null
    foreach($path in @('/v1/projects/arwnbogcswisfesayosy','/v1/projects/arwnbogcswisfesayosy/config/auth')){
        $response=$client.GetAsync('https://api.supabase.com'+$path).GetAwaiter().GetResult()
        try{
            $result['endpoint']=$path;$result['httpStatus']=[int]$response.StatusCode
            if(-not $response.IsSuccessStatusCode){throw ('http_'+[int]$response.StatusCode)}
            $value=$response.Content.ReadAsStringAsync().GetAwaiter().GetResult()|ConvertFrom-Json -AsHashtable
            if($path -notlike '*/config/auth'){if($value.id -cne 'arwnbogcswisfesayosy' -or $value.name -cne 'DriveIt-PROD'){throw 'project_mismatch'}}
            else{$current=$value}
            $value=$null
        }finally{$response.Dispose()}
    }
    $redirects=@(([string]$before.uri_allow_list).Split(',',[StringSplitOptions]::RemoveEmptyEntries)|ForEach-Object{$_.Trim()})
    $expected=[ordered]@{smtp_host='smtp.resend.com';smtp_port='465';smtp_user='resend';smtp_admin_email='noreply@driveit.com.tr';smtp_sender_name='DriveIt';site_url='https://driveit.com.tr';uri_allow_list=((@($redirects)+@('com.osaracx.driveit://auth/callback')|Select-Object -Unique)-join ',');mailer_templates_confirmation_content=[IO.File]::ReadAllText((Join-Path $root 'supabase/prod/email-templates/confirmation.html'));mailer_templates_recovery_content=[IO.File]::ReadAllText((Join-Path $root 'supabase/prod/email-templates/recovery.html'))}
    $result['comparison']=Compare-P2TemplateMetadata $before $current $expected
    $result.decision=$result.comparison.decision
}catch{
    $code=$_.Exception.Message
    if($code -cnotmatch '^(http_[0-9]{3}|credential_missing|project_mismatch|run_identity_mismatch|backup_path_mismatch|backup_hash_mismatch)$'){$code='readonly_reconciliation_failed'}
    $result['code']=$code
}finally{
    $credential=$null;$before=$null;$current=$null;$value=$null
    if($secure){$secure.Dispose()};$client.Dispose()
    $preserved=$true
    foreach($path in $artifactHashes.Keys){if((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -cne $artifactHashes[$path]){$preserved=$false}}
    $result['applyArtifactsPreserved']=$preserved
    if(-not $preserved){$result.decision='UNKNOWN';$result['code']='apply_artifact_changed'}
    $result|ConvertTo-Json -Depth 10|Set-Content -LiteralPath $outputPath -Encoding utf8
    $result|ConvertTo-Json -Depth 10
}

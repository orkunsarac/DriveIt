param(
    [string]$BackupPath=(Join-Path $env:USERPROFILE 'AppData/Local/DriveIt/ProdAuthBackup/2b108356e67846fca0dc6ddaa93c7039/before-auth.dpapi.clixml'),
    [string]$ResultPath=(Join-Path $PSScriptRoot '../tmp/p2-rollback-readonly-audit.json'),
    [switch]$UseProcessCredential
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'p2_rollback_comparison.ps1')
$client=[Net.Http.HttpClient]::new();$client.Timeout=[TimeSpan]::FromSeconds(30)
$secure=$null;$saved=$null;$before=$null;$current=$null;$credential=$null
$result=[ordered]@{status='BLOCKED';stage='backup_read';prodWriteAttempted=$false;emailSent=$false}
try {
    $saved=Import-Clixml -LiteralPath $BackupPath
    $pointer=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($saved)
    try {$before=[Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)|ConvertFrom-Json -AsHashtable}
    finally {[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer);$saved.Dispose();$saved=$null}
    $result['backupDecrypted']=$true
    $result['backupSha256']=(Get-FileHash -LiteralPath $BackupPath -Algorithm SHA256).Hash
    $result['stage']='credential_input'
    if($UseProcessCredential){$credential=$env:SUPABASE_ACCESS_TOKEN}
    else {$secure=Read-Host 'Mevcut Supabase management token (gizli; yalnız GET audit)' -AsSecureString;$credential=[Net.NetworkCredential]::new('',$secure).Password}
    if([string]::IsNullOrWhiteSpace($credential)){throw 'credential_missing'}
    $client.DefaultRequestHeaders.Authorization=[Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer',$credential.Trim())
    $credential=$null
    foreach($path in @('/v1/projects/arwnbogcswisfesayosy','/v1/projects/arwnbogcswisfesayosy/config/auth')){
        $result['stage']=if($path -like '*/config/auth'){'auth_config_get'}else{'project_identity_get'}
        $result['endpoint']=$path;$result['method']='GET'
        $response=$client.GetAsync('https://api.supabase.com'+$path).GetAwaiter().GetResult()
        try {
            $result['httpStatus']=[int]$response.StatusCode
            if(-not $response.IsSuccessStatusCode){throw ('http_'+[int]$response.StatusCode)}
            $value=$response.Content.ReadAsStringAsync().GetAwaiter().GetResult()|ConvertFrom-Json -AsHashtable
            if($path -notlike '*/config/auth'){
                if($value['id'] -cne 'arwnbogcswisfesayosy' -or $value['name'] -cne 'DriveIt-PROD'){throw 'project_mismatch'}
                $result['liveIdentityVerified']=$true
            }else{$current=$value}
            $value=$null
        } finally {$response.Dispose()}
    }
    $result['comparison']=Compare-P2RollbackConfig -Before $before -Current $current
    $result['stage']='comparison_complete'
    # Password/secret recovery is never certified by this GET-only audit.
    $result['status']=if($result.comparison.nonsecretBaselineMatches -and $result.comparison.signupClosed){'PARTIAL'}else{'FAIL'}
}catch{
    $code=$_.Exception.Message
    if($code -cnotmatch '^(http_[0-9]{3}|credential_missing|project_mismatch)$'){$code='readonly_audit_failed'}
    $result['code']=$code
}finally{
    $credential=$null;$before=$null;$current=$null;$value=$null
    if($secure){$secure.Dispose()};if($saved){$saved.Dispose()};$client.Dispose()
    $result|ConvertTo-Json -Depth 8|Set-Content -LiteralPath $ResultPath -Encoding utf8
    $result|ConvertTo-Json -Depth 8
}

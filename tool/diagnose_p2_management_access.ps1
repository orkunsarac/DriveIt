param([switch]$UseProcessCredential)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# GET-only diagnosis. Never invoke this script as an application/permission test by PATCH.
$client=[Net.Http.HttpClient]::new()
$client.Timeout=[TimeSpan]::FromSeconds(30)
$secure=$null;$credential=$null
try {
    if ($UseProcessCredential) {$credential=$env:SUPABASE_ACCESS_TOKEN}
    else {
        $secure=Read-Host 'Mevcut Supabase management token (gizli; yalnız GET teşhisi)' -AsSecureString
        $credential=[Net.NetworkCredential]::new('',$secure).Password
    }
    if ([string]::IsNullOrWhiteSpace($credential)) {throw 'credential_missing'}
    if ($credential.Trim() -match '^(sb_publishable_|sb_secret_|re_|eyJ)') {throw 'wrong_management_credential_type'}
    $kind=if ($credential -match '^sbp_') {'personal_management_token'} else {'unrecognized_management_credential'}
    $client.DefaultRequestHeaders.Authorization=[Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer',$credential.Trim())
    $credential=$null
    foreach ($path in @('/v1/projects','/v1/projects/arwnbogcswisfesayosy','/v1/projects/arwnbogcswisfesayosy/config/auth')) {
        $response=$client.GetAsync('https://api.supabase.com'+$path).GetAwaiter().GetResult()
        try {
            $raw=$response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
            $category='unclassified';$visible=$null;$closed=$null
            if ($response.IsSuccessStatusCode) {
                $value=$raw|ConvertFrom-Json
                $category='authorized_read'
                if ($path -ceq '/v1/projects') {$visible=@($value|Where-Object {$_.id -ceq 'arwnbogcswisfesayosy'}).Count -eq 1}
                if ($path -like '*/config/auth') {$closed=$value.disable_signup}
            } elseif ($raw -match 'permiss|privileg|not authorized|not allowed|access denied|forbidden|access to this project') {$category='authorization_denied'}
            elseif ($raw -match 'Invalid.*token|invalid.*JWT|JWT.*invalid|expired') {$category='credential_invalid_or_expired'}
            elseif ($raw -match 'Cloudflare|captcha|Just a moment') {$category='edge_security_denial'}
            [ordered]@{service='supabase-management';credentialSource=$(if($UseProcessCredential){'process_environment'}else{'local_hidden_input'});credentialType=$kind;method='GET';endpoint=$path;http=[int]$response.StatusCode;category=$category;targetVisible=$visible;signupClosed=$closed;prodWriteAttempted=$false}|ConvertTo-Json -Compress
        } finally {$raw=$null;$value=$null;$response.Dispose()}
    }
} catch {
    $code=$_.Exception.Message
    if ($code -cnotmatch '^(credential_missing|wrong_management_credential_type)$') {$code='read_only_diagnosis_failed'}
    Write-Output ('BLOCKED: '+$code+'; no writes attempted')
} finally {$credential=$null;$client.Dispose();if($secure){$secure.Dispose()}}

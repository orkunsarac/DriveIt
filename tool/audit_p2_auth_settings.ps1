Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
# Explicit operator-supplied management credential. Never discover cached keys.
# Read-only endpoint; never output raw Auth config (it may contain SMTP secrets).
$secret = Read-Host 'Supabase management access token for read-only PROD config audit (hidden)' -AsSecureString
$pointer = [IntPtr]::Zero
$client = [Net.Http.HttpClient]::new()
$response = $null
$config = $null
try {
    $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secret)
    $client.Timeout = [TimeSpan]::FromSeconds(30)
    $client.DefaultRequestHeaders.Authorization = [Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer', [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer))
    $response = $client.GetAsync('https://api.supabase.com/v1/projects/arwnbogcswisfesayosy/config/auth').GetAwaiter().GetResult()
    if (-not $response.IsSuccessStatusCode) { throw 'Read-only Auth config request rejected' }
    $config = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult() | ConvertFrom-Json -AsHashtable
    $allowlist = @(([string]$config['uri_allow_list']).Split(',', [StringSplitOptions]::RemoveEmptyEntries) | ForEach-Object { $_.Trim() })
    $callback = 'com.osaracx.driveit://auth/callback'
    $templateGuard = '{{ if eq .RedirectTo "' + $callback + '" }}'
    $checks = [ordered]@{
        smtpHost = $config['smtp_host'] -ceq 'smtp.resend.com'
        smtpPort = [string]$config['smtp_port'] -ceq '465'
        smtpUser = $config['smtp_user'] -ceq 'resend'
        senderEmail = $config['smtp_admin_email'] -ceq 'noreply@driveit.com.tr'
        senderName = $config['smtp_sender_name'] -ceq 'DriveIt'
        siteUrl = $config['site_url'] -ceq 'https://driveit.com.tr'
        exactAndroidAllowlist = $allowlist.Count -eq 1 -and $allowlist[0] -ceq $callback
        signupClosed = $config['disable_signup'] -eq $true
        confirmationRequired = $config['mailer_autoconfirm'] -eq $false
        emailRate30 = $config['rate_limit_email_sent'] -eq 30
        captchaEnabled = $config['security_captcha_enabled'] -eq $true
    }
    foreach ($name in @('confirmation','recovery')) {
        $template = [string]$config[('mailer_templates_' + $name + '_content')]
        $checks[($name + 'TemplateGuard')] = $template.Contains($templateGuard) -and $template.Contains('{{ .ConfirmationURL }}')
    }
    [pscustomobject]@{ project='arwnbogcswisfesayosy'; mode='read-only'; checks=$checks; smtpPasswordInspected=$false; liveDeliveryVerified=$false } | ConvertTo-Json -Depth 4
    # A CAPTCHA false status is a finding, not permission to enable it without client integration.
} catch {
    throw 'Read-only Auth audit failed; response content and credentials suppressed'
} finally {
    $config = $null
    if ($response) { $response.Dispose() }
    $client.Dispose()
    if ($pointer -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer) }
    $secret.Dispose()
}

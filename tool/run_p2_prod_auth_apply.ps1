param([switch]$Console, [switch]$ApplyApproved, [string]$ResultPath=(Join-Path $PSScriptRoot '../tmp/p2-prod-auth-apply-result.json'))
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'p2_prod_auth_transaction.ps1')
if(-not $ApplyApproved){throw 'explicit_apply_switch_required_no_write'}
$runId=[guid]::NewGuid().ToString('N')
$journalPath=Join-Path (Split-Path $ResultPath) ('p2-prod-auth-run-'+$runId+'.json')
$intentPath=Join-Path $PSScriptRoot '../tmp/p2-prod-auth-single-write-intent.json'
if(Test-Path -LiteralPath $intentPath){throw 'prior_write_intent_requires_review'}
$mutex=[Threading.Mutex]::new($false,'Local\DriveItP2ProdAuthApply')
if (-not $mutex.WaitOne(0)) { $mutex.Dispose(); throw 'another_apply_is_running' }
$form=$null; $patBox=$null; $keyBox=$null
$patSecret=$null; $keySecret=$null; $patValue=$null; $keyValue=$null
if (-not $Console) {
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$form=[Windows.Forms.Form]::new()
$form.Text='DriveIt PROD — onaylı SMTP/Auth yapılandırması'
$form.Size=[Drawing.Size]::new(720,440)
$form.StartPosition='CenterScreen'
$form.TopMost=$true
$intro=[Windows.Forms.Label]::new(); $intro.Location=[Drawing.Point]::new(20,15); $intro.Size=[Drawing.Size]::new(660,68)
$intro.Text='Hedef: arwnbogcswisfesayosy / DriveIt-PROD. Yalnız SMTP, Site URL, Android redirect ve iki şablon uygulanır. E-posta gönderilmez; signup ve diğer ayarlar açılmaz. Gizli alanlar dosyaya/loga yazılmaz.'
$form.Controls.Add($intro)
$patLabel=[Windows.Forms.Label]::new(); $patLabel.Text='Supabase management token (PROD Auth read/write)'; $patLabel.Location=[Drawing.Point]::new(20,90); $patLabel.Width=640; $form.Controls.Add($patLabel)
$patBox=[Windows.Forms.TextBox]::new(); $patBox.Location=[Drawing.Point]::new(20,115); $patBox.Width=650; $patBox.UseSystemPasswordChar=$true; $form.Controls.Add($patBox)
$keyLabel=[Windows.Forms.Label]::new(); $keyLabel.Text='Resend sending_access anahtarı (yalnız driveit.com.tr)'; $keyLabel.Location=[Drawing.Point]::new(20,155); $keyLabel.Width=640; $form.Controls.Add($keyLabel)
$keyBox=[Windows.Forms.TextBox]::new(); $keyBox.Location=[Drawing.Point]::new(20,180); $keyBox.Width=650; $keyBox.UseSystemPasswordChar=$true; $form.Controls.Add($keyBox)
$scope=[Windows.Forms.CheckBox]::new(); $scope.Location=[Drawing.Point]::new(20,220); $scope.Size=[Drawing.Size]::new(650,58)
$scope.Text='Dashboard adresinin resend.com/api-keys olduğunu ve doğru hesaptaki bu anahtarın Sending access / driveit.com.tr kapsamında olduğunu doğruladım. Bu, operatör doğrulamasıdır; otomatik API kanıtı değildir.'
$form.Controls.Add($scope)
$button=[Windows.Forms.Button]::new(); $button.Text='Onaylı ayarları uygula'; $button.Location=[Drawing.Point]::new(20,300); $button.Size=[Drawing.Size]::new(230,40); $button.DialogResult=[Windows.Forms.DialogResult]::OK; $form.Controls.Add($button)
$cancel=[Windows.Forms.Button]::new(); $cancel.Text='İptal'; $cancel.Location=[Drawing.Point]::new(270,300); $cancel.Size=[Drawing.Size]::new(110,40); $cancel.DialogResult=[Windows.Forms.DialogResult]::Cancel; $form.Controls.Add($cancel)
$form.AcceptButton=$button; $form.CancelButton=$cancel
}
$result=[ordered]@{status='BLOCKED';code='input_cancelled';emailSent=$false}
$trace=[ordered]@{stage='credential_input';service=$null;method=$null;endpoint=$null;httpStatus=$null;prodWriteAttempted=$false}
$trace['runId']=$runId;$trace['journalPath']=$journalPath
$limits=@{patchCount=0}
$checkpoint={
    param($State)
    $safeRecord=[ordered]@{status='IN_PROGRESS';diagnostics=$State;emailSent=$false}
    Write-P2SafeResult -Path $journalPath -Record $safeRecord
}.GetNewClosure()
$client=$null
try {
    if ($Console) {
        Write-Host 'Hedef: arwnbogcswisfesayosy / DriveIt-PROD. E-posta veya kullanıcı işlemi yok.'
        $attestation=Read-Host 'Resend Dashboard: doğru hesap, Sending access, yalnız driveit.com.tr kapsamını doğruladıysan DOGRULADIM yaz'
        $scopeAttested=$attestation -ceq 'DOGRULADIM'
        if (-not $scopeAttested) { throw 'scope_not_attested' }
        $patSecret=Read-Host 'Supabase MANAGEMENT access token (proje API key değil, gizli)' -AsSecureString
        $keySecret=Read-Host 'Resend domain-scoped sending anahtarı (gizli)' -AsSecureString
        $patValue=[Net.NetworkCredential]::new('',$patSecret).Password
        $keyValue=[Net.NetworkCredential]::new('',$keySecret).Password
    } else {
        if ($form.ShowDialog() -ne [Windows.Forms.DialogResult]::OK) { throw 'input_cancelled' }
        $scopeAttested=$scope.Checked
        $patValue=$patBox.Text.Trim(); $keyValue=$keyBox.Text.Trim()
        $patBox.Clear(); $keyBox.Clear()
    }
    if (-not $scopeAttested) { throw 'scope_not_attested' }
    if ([string]::IsNullOrWhiteSpace($patValue)) { throw 'management_credential_missing' }
    if ($patValue.Trim() -match '^(sb_publishable_|sb_secret_|re_|eyJ)') {throw 'wrong_management_credential_type'}
    $contract=Get-Content -LiteralPath (Join-Path $PSScriptRoot '../supabase/prod/p2_auth_contract_snapshot.json') -Raw|ConvertFrom-Json -AsHashtable
    if($contract.source -cne 'https://api.supabase.com/api/v1-json' -or $contract.endpoint -cne '/v1/projects/{ref}/config/auth'){throw 'offline_contract_invalid'}
    $handler=[Net.Http.HttpClientHandler]::new();$handler.AllowAutoRedirect=$false
    $client=[Net.Http.HttpClient]::new($handler); $client.Timeout=[TimeSpan]::FromSeconds(35)
    $client.DefaultRequestHeaders.Authorization=[Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer',$patValue.Trim())
    $patValue=$null
    $api = {
        param($method,$path,$body)
        if ($path -notin @('/v1/projects/arwnbogcswisfesayosy','/v1/projects/arwnbogcswisfesayosy/config/auth')) { throw 'endpoint_not_allowed' }
        if ($method -notin @('GET','PATCH')) {throw 'method_not_allowed'}
        $trace['service']='supabase-management'
        $trace['method']=$method; $trace['endpoint']=$path; $trace['httpStatus']=$null
        $trace['validationFields']=@()
        if ($method -eq 'PATCH') {
            if($path -cne '/v1/projects/arwnbogcswisfesayosy/config/auth' -or $limits.patchCount -ge 1){throw 'single_patch_limit'}
            Assert-P2ApprovedPayload $body
            foreach($key in $body.Keys){if(-not $contract.fields.ContainsKey($key) -or $contract.fields[$key].patch.type -cne 'string'){throw 'offline_contract_invalid'}}
            New-P2WriteIntent -Path $intentPath -RunId $runId
            $limits.patchCount++
            $trace['writeIntentRecorded']=$true
        }
        & $checkpoint $trace|Out-Null
        $request=[Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::new($method),('https://api.supabase.com'+$path))
        if ($method -eq 'PATCH') { $request.Content=[Net.Http.StringContent]::new(($body|ConvertTo-Json -Depth 50 -Compress),[Text.Encoding]::UTF8,'application/json') }
        try {
            if($method -eq 'PATCH'){$trace['prodWriteAttempted']=$true;& $checkpoint $trace|Out-Null}
            try {$response=$client.SendAsync($request).GetAwaiter().GetResult()}
            catch [Threading.Tasks.TaskCanceledException] {throw 'http_timeout'}
            catch [Net.Http.HttpRequestException] {throw 'http_transport_failed'}
            $trace['httpStatus']=[int]$response.StatusCode
            try {
                if (-not $response.IsSuccessStatusCode) {
                    $errorText=$response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
                    try {
                        # Report only recognized field names, never API error prose/body.
                        $trace['validationFields']=@($contract.fields.Keys|Where-Object{$errorText -match [regex]::Escape($_)})
                    } finally {$errorText=$null}
                    throw ('http_'+[int]$response.StatusCode)
                }
                & $checkpoint $trace|Out-Null
                return ($response.Content.ReadAsStringAsync().GetAwaiter().GetResult()|ConvertFrom-Json -AsHashtable)
            } finally { $response.Dispose() }
        } finally { $request.Dispose() }
    }.GetNewClosure()
    $backup = {
        param($config)
        $directory=Join-Path $env:LOCALAPPDATA ('DriveIt/ProdAuthBackup/'+[guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent().User
        $acl=[Security.AccessControl.DirectorySecurity]::new()
        $acl.SetOwner($identity); $acl.SetAccessRuleProtection($true,$false)
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($identity,'FullControl','ContainerInherit,ObjectInherit','None','Allow'))
        Set-Acl -LiteralPath $directory -AclObject $acl
        $file=Join-Path $directory 'before-auth.dpapi.clixml'
        $json=$config|ConvertTo-Json -Depth 100 -Compress
        $secure=ConvertTo-SecureString $json -AsPlainText -Force
        try { $secure|Export-Clixml -LiteralPath $file } finally { $secure.Dispose() }
        $saved=Import-Clixml -LiteralPath $file
        $pointer=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($saved)
        try { if ([Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer) -cne $json) { throw 'backup_verify_failed' } }
        finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer); $saved.Dispose(); $json=$null }
        return @{verified=$true;path=$file;sha256=(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash}
    }
    $smtp = {
        param($key)
        $start=[Diagnostics.ProcessStartInfo]::new((Get-Command node).Source)
        $start.ArgumentList.Add((Join-Path $PSScriptRoot 'p2_smtp_preflight.mjs')); $start.ArgumentList.Add('--authenticate-stdin')
        $start.UseShellExecute=$false; $start.CreateNoWindow=$true; $start.RedirectStandardInput=$true; $start.RedirectStandardOutput=$true; $start.RedirectStandardError=$true
        $child=[Diagnostics.Process]::Start($start)
        try {
            $child.StandardInput.WriteLine($key); $child.StandardInput.Close()
            if (-not $child.WaitForExit(35000)) { $child.Kill(); throw 'smtp_timeout' }
            if ($child.ExitCode -ne 0) { throw 'smtp_auth_failed' }
        } finally { $child.Dispose() }
    }
    $root=Split-Path $PSScriptRoot
    $result=Invoke-P2AuthTransaction -Api $api -Backup $backup -Smtp $smtp -SendingKey $keyValue.Trim() -ScopeAttested $scopeAttested -Confirmation ([IO.File]::ReadAllText((Join-Path $root 'supabase/prod/email-templates/confirmation.html'))) -Recovery ([IO.File]::ReadAllText((Join-Path $root 'supabase/prod/email-templates/recovery.html'))) -Trace $trace -Checkpoint $checkpoint
    $result['diagnostics']=$trace
} catch {
    $code=$_.Exception.Message
    if ($code -cnotmatch '^[a-z][a-z0-9_]{0,80}$') { $code='local_execution_failed' }
    $result=[ordered]@{status='BLOCKED';code=$code;emailSent=$false;diagnostics=$trace}
} finally {
    $patValue=$null; $keyValue=$null
    if ($keyBox) {$keyBox.Clear()}; if ($patBox) {$patBox.Clear()}; if ($form) {$form.Dispose()}
    if ($patSecret) {$patSecret.Dispose()}; if ($keySecret) {$keySecret.Dispose()}
    if ($client) { $client.Dispose() }
    try {
        Write-P2SafeResult -Path $journalPath -Record $result
        Write-P2SafeResult -Path $ResultPath -Record $result
    } catch {
        $result['status']='BLOCKED';$result['code']='result_persistence_failed_stop_no_retry'
        $trace['finalResultPersistenceFailed']=$true
    } finally {$mutex.ReleaseMutex();$mutex.Dispose()}
    if ($Console) { $result|ConvertTo-Json -Depth 12 }
    else { [Windows.Forms.MessageBox]::Show(('Sonuç: '+$result.status+'. Gizli bilgi içermeyen rapor: '+$ResultPath),'DriveIt P2 sonucu')|Out-Null }
}
if($result.status -eq 'BLOCKED'){exit 1}

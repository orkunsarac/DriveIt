param([switch]$RecoveryDelivery,[switch]$LocalTransportTest)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if($PSVersionTable.PSVersion.Major -lt 7){throw 'pwsh7_required_no_request_sent'}

function Invoke-P2RecoveryChild {
    param([Collections.IDictionary]$InputData,[switch]$MockTransport)
    $child=$null;$stage='process_start';$stopped=$true;$errorOutput=$null
    try {
        $start=[Diagnostics.ProcessStartInfo]::new((Get-Command node -ErrorAction Stop).Source)
        $start.ArgumentList.Add((Join-Path $PSScriptRoot 'p2_smtp_preflight.mjs'))
        $start.ArgumentList.Add($(if($MockTransport){'--recovery-local-test-stdin'}else{'--recovery-once-stdin'}))
        $start.UseShellExecute=$false;$start.CreateNoWindow=$true;$start.WorkingDirectory=$PSScriptRoot
        $start.RedirectStandardInput=$true;$start.RedirectStandardOutput=$true;$start.RedirectStandardError=$true
        $start.StandardInputEncoding=[Text.UTF8Encoding]::new($false)
        $start.StandardOutputEncoding=[Text.UTF8Encoding]::new($false)
        $start.StandardErrorEncoding=[Text.UTF8Encoding]::new($false)
        $child=[Diagnostics.Process]::Start($start);$stopped=$false
        $stdout=$child.StandardOutput.ReadToEndAsync();$stderr=$child.StandardError.ReadToEndAsync()
        $stage='stdin_write';$child.StandardInput.WriteLine(($InputData|ConvertTo-Json -Compress));$child.StandardInput.Close()
        $stage='wait_child'
        if(-not $child.WaitForExit(45000)){$child.Kill();$stopped=$child.WaitForExit(3000);throw 'child_timeout'}
        $stopped=$true;$stage='read_child_output'
        $output=$stdout.GetAwaiter().GetResult();$errorOutput=$stderr.GetAwaiter().GetResult()
        $stage='parse_child_json'
        $line=@($output -split '[\r\n]+'|ForEach-Object {$_.TrimStart([char]0xFEFF)}|Where-Object {$_ -match '^\{.*\}$'})|Select-Object -Last 1
        if(-not $line){throw 'child_no_structured_result'}
        $parsed=$line|ConvertFrom-Json -AsHashtable
        if(-not $parsed.ContainsKey('requestState') -or $parsed.requestState -notin @('NOT_ATTEMPTED','ATTEMPTED_OUTCOME_UNKNOWN','HTTP_RESPONSE_RECEIVED')){throw 'invalid_child_result'}
        $parsed['runnerStage']='sdk_result_received';$parsed['childExitCode']=$child.ExitCode
        $parsed['childStderrPresent']=![string]::IsNullOrWhiteSpace($errorOutput)
        return $parsed
    } catch {
        $type=$_.Exception.GetType().Name
        if($child -and -not $stopped){try{if(-not $child.HasExited){$child.Kill()};$stopped=$child.WaitForExit(3000)}catch{$stopped=$false}}
        $hasMarker=if($MockTransport){$false}else{Test-Path -LiteralPath (Join-Path $PSScriptRoot '../tmp/p2-recovery-single-attempt.json')}
        $state=if($stopped -and -not $hasMarker){'NOT_ATTEMPTED'}else{'ATTEMPTED_OUTCOME_UNKNOWN'}
        $code='child_'+$stage+'_failed'
        if($errorOutput -match 'ERR_MODULE_NOT_FOUND|MODULE_NOT_FOUND|Cannot find module'){$code='child_module_not_found'}
        elseif($errorOutput -match 'SyntaxError'){$code='child_script_syntax_error'}
        return [ordered]@{status='FAIL';recoveryAccepted=$false;recoveryHttp=$null;emailDeliveryPassed=$false;requestState=$state;localError=$code;runnerStage=$stage;runnerExceptionType=$type;childExitCode=$(if($child -and $stopped){$child.ExitCode}else{$null});childConfirmedStopped=$stopped;attemptMarkerPresent=$hasMarker;smtpAuthentication='UNVERIFIED';resendStatus='UNVERIFIED';recipientInbox='UNVERIFIED';startedUtc=[DateTimeOffset]::UtcNow.ToString('o');nextAction='STOP_NO_RESEND'}
    } finally {if($child){$child.Dispose()}}
}

if($LocalTransportTest){
    if($RecoveryDelivery){throw 'test_and_live_modes_are_exclusive'}
    foreach($case in @('valid','trimmed','wrong_key')){
        $input=@{email='synthetic@example.invalid';key='sb_publishable_synthetic'}
        if($case -eq 'trimmed'){$input.email=' synthetic@example.invalid ';$input.key=' sb_publishable_synthetic '}
        if($case -eq 'wrong_key'){$input.key='sbp_synthetic_not_a_publishable_key'}
        $packet=Invoke-P2RecoveryChild -InputData $input -MockTransport
        if($packet.mode -cne 'LOCAL_MOCK_TRANSPORT_ONLY'){throw 'mock_transport_not_confirmed'}
        if($case -eq 'wrong_key'){
            if($packet.localError -cne 'wrong_recovery_key_type' -or $packet.requestState -cne 'NOT_ATTEMPTED' -or $packet.childExitCode -ne 1){throw 'pre_send_failure_not_classified'}
        }elseif(-not $packet.recoveryAccepted -or -not $packet.pkce -or $packet.outboundRequests -ne 1 -or $packet.childExitCode -ne 0){throw 'local_transport_failed'}
        Write-Output ('PASS: PowerShell -> Node CLI -> installed PKCE SDK -> mock HTTP: '+$case)
    }
    exit 0
}
if($RecoveryDelivery){
    $root=Split-Path $PSScriptRoot
    $marker=Join-Path $root 'tmp/p2-recovery-single-attempt.json'
    if(Test-Path -LiteralPath $marker){throw 'Recovery attempt already exists. No resend permitted.'}
    $metadata=Get-Content -LiteralPath (Join-Path $root 'tmp/p2-template-metadata-reconciliation.json') -Raw|ConvertFrom-Json
    if($metadata.decision -cne 'ACCEPTABLE' -or -not $metadata.applyArtifactsPreserved){throw 'Metadata acceptance missing; no email sent'}
    $protected=@('tmp/p2-prod-auth-apply-result.json','tmp/p2-prod-auth-run-672c1eace676479e97973cf36c9c6b39.json','tmp/p2-prod-auth-single-write-intent.json')
    $hashes=@{};foreach($file in $protected){$path=Join-Path $root $file;$hashes[$path]=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash}
    $applyRecord=Get-Content -LiteralPath (Join-Path $root 'tmp/p2-prod-auth-apply-result.json') -Raw|ConvertFrom-Json
    $backupPath=$applyRecord.diagnostics.backupPath
    $hashes[$backupPath]=(Get-FileHash -LiteralPath $backupPath -Algorithm SHA256).Hash
    $emailSecret=$null;$keySecret=$null;$child=$null;$inputData=$null
    $result=[ordered]@{status='FAIL';recoveryAccepted=$false;emailDeliveryPassed=$false;code='local_input_not_completed';requestState='NOT_ATTEMPTED';nextAction='STOP_NO_RESEND'}
    $resultPath=Join-Path $root 'tmp/p2-recovery-delivery-result.json'
    $runnerStage='credential_input'
    try{
        Write-Host 'Yalnız mevcut ayrılmış PROD hesabı: bir PKCE recovery isteği. Bağlantıyı açma. Yeniden gönderim yok.'
        $emailSecret=Read-Host 'Ayrılmış mevcut PROD test hesabının e-posta adresi (gizli)' -AsSecureString
        $keySecret=Read-Host 'Mevcut PROD sb_publishable_ anahtarı (gizli; management token veya Resend key değil)' -AsSecureString
        $inputData=@{email=[Net.NetworkCredential]::new('',$emailSecret).Password;key=[Net.NetworkCredential]::new('',$keySecret).Password}
        $runnerStage='sdk_child'
        $result=Invoke-P2RecoveryChild -InputData $inputData;$inputData=$null
        $runnerStage='sdk_result_received'
        $result['evidenceSource']='SDK response + operator observations of matching logs/mailbox'
        $result|ConvertTo-Json -Depth 8|Set-Content -LiteralPath $resultPath -Encoding utf8
        if($result.requestState -eq 'NOT_ATTEMPTED'){throw 'recovery_not_submitted'}
        Write-Host ('Recovery HTTP: '+$result.recoveryHttp+'; accepted: '+$result.recoveryAccepted+'; UTC: '+$result.startedUtc)
        Write-Host 'Sırayla aynı alıcı ve zaman aralığındaki kayıtları incele. İçerik veya bağlantıyı terminale yapıştırma.'
        $runnerStage='auth_logs_observation'
        $authLog=(Read-Host '1. Supabase Auth Logs: RECOVERY_OK / SMTP535 / OTHER_ERROR / UNVERIFIED').Trim().ToUpperInvariant()
        if($authLog -notin @('RECOVERY_OK','SMTP535','OTHER_ERROR','UNVERIFIED')){$authLog='UNVERIFIED'}
        $result['authLogs']=$authLog
        if($authLog -eq 'OTHER_ERROR'){
            $observedCode=(Read-Host 'Auth Logs içindeki kısa hata kodu (yalnız kod; ileti, adres veya bağlantı yapıştırma)').Trim()
            if($observedCode -cmatch '^[a-zA-Z0-9_]{1,60}$'){$result['observedAuthLogCode']=$observedCode}
        }
        $result|ConvertTo-Json -Depth 8|Set-Content -LiteralPath $resultPath -Encoding utf8
        $runnerStage='resend_observation'
        $resend=(Read-Host '2. Resend aynı ileti kaydı: DELIVERED / SENT / FAILED / NOT_FOUND / UNVERIFIED').Trim().ToUpperInvariant()
        if($resend -notin @('DELIVERED','SENT','FAILED','NOT_FOUND','UNVERIFIED')){$resend='UNVERIFIED'}
        $result['resendStatus']=$resend
        $result|ConvertTo-Json -Depth 8|Set-Content -LiteralPath $resultPath -Encoding utf8
        $runnerStage='inbox_observation'
        $inbox=(Read-Host '3. Aynı yeni ileti alıcı kutusunda (bağlantıyı açma): RECEIVED / SPAM / NOT_FOUND / UNVERIFIED').Trim().ToUpperInvariant()
        if($inbox -notin @('RECEIVED','SPAM','NOT_FOUND','UNVERIFIED')){$inbox='UNVERIFIED'}
        $result['recipientInbox']=$inbox
        if($authLog -eq 'SMTP535'){$result.smtpAuthentication='FAIL_535'}
        if(-not $result.recoveryAccepted -or $authLog -in @('SMTP535','OTHER_ERROR') -or $resend -eq 'FAILED'){$result.status='FAIL'}
        elseif($authLog -eq 'RECOVERY_OK' -and $resend -eq 'DELIVERED' -and $inbox -eq 'RECEIVED'){
            $result.status='PASS';$result.emailDeliveryPassed=$true;$result.smtpAuthentication='PASS_CORRELATED_DELIVERY'
        }else{$result.status='PARTIAL'}
    }catch{
        $result['status']='FAIL'
        $result['runnerFailure']=[ordered]@{stage=$runnerStage;exceptionType=$_.Exception.GetType().Name}
        $result['code']=if($result.Contains('localError')){$result['localError']}else{'local_recovery_'+$runnerStage+'_failed'}
    }finally{
        $inputData=$null
        if($emailSecret){$emailSecret.Dispose()};if($keySecret){$keySecret.Dispose()};if($child){$child.Dispose()}
        $preserved=$true;foreach($path in $hashes.Keys){if((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -cne $hashes[$path]){$preserved=$false}}
        $result['prodApplyArtifactsPreserved']=$preserved
        if(-not $preserved){$result.status='FAIL'}
        $result|ConvertTo-Json -Depth 8|Set-Content -LiteralPath $resultPath -Encoding utf8
        $result|ConvertTo-Json -Depth 8
    }
    if($result.status -eq 'FAIL'){exit 1}
    exit 0
}
# AUTH only. No email is sent and no PROD configuration is written.
$secret = Read-Host 'Resend sending_access key scoped to driveit.com.tr (hidden)' -AsSecureString
$child = $null
$pointer = [IntPtr]::Zero
try {
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = (Get-Command node -ErrorAction Stop).Source
    $start.ArgumentList.Add((Join-Path $PSScriptRoot 'p2_smtp_preflight.mjs'))
    $start.ArgumentList.Add('--authenticate-stdin')
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardInput = $true
    $child = [Diagnostics.Process]::Start($start)
    $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secret)
    $child.StandardInput.WriteLine([Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer))
    $child.StandardInput.Close()
    $child.WaitForExit()
    if ($child.ExitCode -ne 0) { throw 'SMTP AUTH preflight failed; no email or settings change performed' }
} finally {
    if ($pointer -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer) }
    $secret.Dispose()
    if ($child) { $child.Dispose() }
}

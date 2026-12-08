Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'p2_prod_auth_transaction.ps1')
$root=Split-Path $PSScriptRoot
$confirmation=[IO.File]::ReadAllText((Join-Path $root 'supabase/prod/email-templates/confirmation.html'))
$recovery=[IO.File]::ReadAllText((Join-Path $root 'supabase/prod/email-templates/recovery.html'))
$cases=@('success','scope','target','signup','confirmation','redirect','smtp','backup','race','project403','auth403','precheck403','precheck_expired','masked_readback','null_password','empty_password','omitted_password','opaque_password','prior_masked_password','patch400','patch_expired','patch_timeout','readback503','missing_nonsecret','null_nonsecret','empty_nonsecret','wrong_type','protected_change','signup_changed','reconcile403','normalized','nested_order','checkpoint_before','checkpoint_after')
foreach($case in $cases){
    $trace=@{}
    $state=@{gets=0;patches=0;smtp=0;backups=0;checkpointCount=0;records=[Collections.Generic.List[object]]::new();config=@{
        smtp_host=$null;smtp_port=$null;smtp_user=$null;smtp_pass=$null;smtp_admin_email=$null;smtp_sender_name=$null
        site_url='http://localhost';uri_allow_list='https://driveit.com.tr/existing'
        mailer_templates_confirmation_content='old confirmation';mailer_templates_recovery_content='old recovery'
        disable_signup=$true;mailer_autoconfirm=$false;rate_limit_email_sent=2;security_captcha_enabled=$false
        mailer_templates_custom_contents=@{a='one';b='two'}
    }}
    if($case -eq 'signup'){$state.config.disable_signup=$false}
    if($case -eq 'confirmation'){$state.config.mailer_autoconfirm=$true}
    if($case -eq 'redirect'){$state.config.uri_allow_list='https://unknown.example/**'}
    if($case -eq 'prior_masked_password'){$state.config.smtp_host='old.example';$state.config.smtp_pass='********'}
    $api={
        param($method,$path,$body)
        $trace['service']='supabase-management';$trace['method']=$method;$trace['endpoint']=$path;$trace['httpStatus']=200
        if($path -ceq '/v1/projects/arwnbogcswisfesayosy'){
            if($case -eq 'project403'){$trace['httpStatus']=403;throw 'http_403'}
            return @{id=$(if($case -eq 'target'){'wrong'}else{'arwnbogcswisfesayosy'});name='DriveIt-PROD';status='ACTIVE_HEALTHY'}
        }
        if($method -eq 'PATCH'){
            $state.patches++
            if($state.patches -gt 1){throw 'unexpected_second_patch'}
            Assert-P2ApprovedPayload $body
            $trace['prodWriteAttempted']=$true
            if($case -in @('patch400','patch_expired')){$trace['httpStatus']=$(if($case -eq 'patch400'){400}else{401});throw ('http_'+$trace['httpStatus'])}
            foreach($key in $body.Keys){$state.config[$key]=$body[$key]}
            if($case -eq 'patch_timeout'){$trace['httpStatus']=$null;throw 'http_timeout'}
            return @{}
        }
        $state.gets++
        if($case -eq 'auth403' -and $state.gets -eq 1){$trace['httpStatus']=403;throw 'http_403'}
        if($case -in @('precheck403','precheck_expired') -and $state.gets -eq 2){$trace['httpStatus']=$(if($case -eq 'precheck403'){403}else{401});throw ('http_'+$trace['httpStatus'])}
        if($case -in @('readback503','reconcile403') -and $state.gets -eq 3){$trace['httpStatus']=503;throw 'http_503'}
        if($case -eq 'reconcile403' -and $state.gets -eq 4){$trace['httpStatus']=403;throw 'http_403'}
        $clone=$state.config|ConvertTo-Json -Depth 30|ConvertFrom-Json -AsHashtable
        if($case -eq 'race' -and $state.gets -eq 2){$clone.site_url='https://concurrent.example'}
        if($case -eq 'nested_order'){$clone.mailer_templates_custom_contents=[ordered]@{b='two';a='one'}}
        if($state.patches){
            switch($case){
                'masked_readback' {$clone.smtp_pass='********'}
                'null_password' {$clone.smtp_pass=$null}
                'empty_password' {$clone.smtp_pass=''}
                'omitted_password' {$clone.Remove('smtp_pass')}
                'opaque_password' {$clone.smtp_pass='synthetic-opaque-api-representation'}
                'missing_nonsecret' {$clone.Remove('smtp_host')}
                'null_nonsecret' {$clone.smtp_host=$null}
                'empty_nonsecret' {$clone.smtp_host=''}
                'wrong_type' {$clone.smtp_port=465}
                'protected_change' {$clone.rate_limit_email_sent=30}
                'signup_changed' {$clone.disable_signup=$false}
                'normalized' {
                    $clone.site_url='https://driveit.com.tr/'
                    $clone.uri_allow_list='com.osaracx.driveit://auth/callback, https://driveit.com.tr/existing'
                    $clone.mailer_templates_confirmation_content=$clone.mailer_templates_confirmation_content.Replace(([string][char]13+[char]10),[string][char]10)
                }
            }
        }
        return $clone
    }.GetNewClosure()
    $backup={param($config);$state.backups++;return @{verified=($case -ne 'backup');path='synthetic-backup';sha256='synthetic'}}.GetNewClosure()
    $smtp={param($key);$state.smtp++;if($case -eq 'smtp'){throw 'smtp_auth_failed'}}.GetNewClosure()
    $checkpoint={
        param($value)
        $state.checkpointCount++
        if($case -eq 'checkpoint_before' -and $state.checkpointCount -eq 2){throw 'journal_unavailable'}
        if($case -eq 'checkpoint_after' -and $state.checkpointCount -eq 3){throw 'journal_unavailable'}
        $state.records.Add(($value|ConvertTo-Json -Depth 20|ConvertFrom-Json -AsHashtable))
    }.GetNewClosure()
    $outcome=$null;$caught=$null
    try{$outcome=Invoke-P2AuthTransaction -Api $api -Backup $backup -Smtp $smtp -SendingKey 're_synthetic' -Confirmation $confirmation -Recovery $recovery -ScopeAttested ($case -ne 'scope') -Trace $trace -Checkpoint $checkpoint}
    catch{$caught=$_.Exception.Message}
    $successCases=@('success','masked_readback','null_password','empty_password','omitted_password','opaque_password','prior_masked_password','normalized','nested_order')
    $beforeCases=@('scope','target','signup','confirmation','redirect','smtp','backup','race','project403','auth403','precheck403','precheck_expired','checkpoint_before')
    if($case -in $successCases){
        if($caught -or $outcome.status -cne 'PARTIAL' -or $outcome.targetNonsecretFieldsVerified -ne 9 -or $outcome.smtpCredentialStorage -cne 'UNVERIFIED_API_OPAQUE' -or $state.patches -ne 1){throw ('success_failed_'+$case)}
        if($state.config.disable_signup -ne $true -or $state.config.rate_limit_email_sent -ne 2 -or $state.config.security_captcha_enabled -ne $false){throw 'scope_changed'}
    }elseif($case -in $beforeCases){
        if(-not $caught -or $state.patches -ne 0){throw ('precondition_failed_'+$case)}
    }else{
        if($caught -cne 'apply_stopped_no_automatic_retry_or_rollback' -or $state.patches -ne 1 -or $trace.automaticRollbackAttempted -ne $false){throw ('stop_policy_failed_'+$case)}
        $expected=switch($case){'patch400'{'http_400'};'patch_expired'{'http_401'};'patch_timeout'{'http_timeout'};'readback503'{'http_503'};'reconcile403'{'http_503'};'protected_change'{'protected_nonsecret_changed'};'signup_changed'{'protected_nonsecret_changed'};'checkpoint_after'{'journal_unavailable'};default{'readback_nonsecret_mismatch'}}
        if($trace.firstFailure.code -cne $expected){throw ('first_failure_lost_'+$case)}
        if($case -in @('patch400','patch_expired') -and ($trace.firstFailure.method -cne 'PATCH' -or $trace.firstFailure.httpStatus -notin @(400,401))){throw 'first_request_details_lost'}
        if($case -eq 'reconcile403' -and ($trace.firstFailure.httpStatus -ne 503 -or -not $trace.reconciliationFailed)){throw 'first_http_overwritten'}
        if($case -ne 'checkpoint_after' -and @($state.records|Where-Object {$_['firstFailure']}).Count -lt 1){throw 'first_failure_not_checkpointed'}
    }
    $safe=(@{trace=$trace;records=@($state.records);outcome=$outcome}|ConvertTo-Json -Depth 40)
    if($safe -match 're_synthetic|synthetic-opaque-api-representation|old confirmation|old recovery'){throw 'sensitive_value_in_report'}
    Write-Output ('PASS: '+$case)
}
$payload=[ordered]@{smtp_host='smtp.resend.com';smtp_port='465';smtp_user='resend';smtp_pass='re_synthetic';smtp_admin_email='noreply@driveit.com.tr';smtp_sender_name='DriveIt';site_url='https://driveit.com.tr';uri_allow_list='com.osaracx.driveit://auth/callback';mailer_templates_confirmation_content=$confirmation;mailer_templates_recovery_content=$recovery}
Assert-P2ApprovedPayload $payload
foreach($change in @('extra','null','number','empty','wrong_target')){
    $copy=[ordered]@{};foreach($key in $payload.Keys){$copy[$key]=$payload[$key]}
    switch($change){'extra'{$copy.disable_signup=$false};'null'{$copy.smtp_port=$null};'number'{$copy.smtp_port=465};'empty'{$copy.smtp_host=''};'wrong_target'{$copy.site_url='https://wrong.example'}}
    $caught=$null;try{Assert-P2ApprovedPayload $copy}catch{$caught=$_.Exception.Message}
    if(-not $caught){throw 'payload_contract_accepted_unsafe_value'}
}
'PASS: exact payload fields/types/null/empty/target contract'
$folder=Join-Path ([IO.Path]::GetTempPath()) ('driveit-p2-intent-test-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $folder|Out-Null
$path=Join-Path $folder 'synthetic-intent.json'
try{
    New-P2WriteIntent -Path $path -RunId 'synthetic-run'
    $caught=$null;try{New-P2WriteIntent -Path $path -RunId 'second-run'}catch{$caught=$_.Exception.Message}
    if($caught -cne 'prior_write_intent_requires_review'){throw 'write_guard_failed'}
}finally{Remove-Item -LiteralPath $path;Remove-Item -LiteralPath $folder}
'PASS: persistent single-write guard'
Write-Output ('PASS: '+$cases.Count+' transaction cases plus payload and write-guard checks; no network')

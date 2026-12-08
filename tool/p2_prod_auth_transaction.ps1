Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

function Write-P2SafeResult {
    param([string]$Path,[Collections.IDictionary]$Record)
    $temporary=$Path+'.tmp'
    [IO.File]::WriteAllText($temporary,($Record|ConvertTo-Json -Depth 20),[Text.UTF8Encoding]::new($false))
    [IO.File]::Move($temporary,$Path,$true)
}

function Assert-P2ApprovedPayload {
    param([Collections.IDictionary]$Payload)
    $names=@('smtp_host','smtp_port','smtp_user','smtp_pass','smtp_admin_email','smtp_sender_name','site_url','uri_allow_list','mailer_templates_confirmation_content','mailer_templates_recovery_content')
    if($Payload.Count -ne $names.Count){throw 'payload_field_count_invalid'}
    foreach($key in $Payload.Keys){
        if($key -cnotin $names -or $Payload[$key] -isnot [string] -or [string]::IsNullOrWhiteSpace($Payload[$key])){throw 'payload_contract_invalid'}
    }
    if($Payload['smtp_host'] -cne 'smtp.resend.com' -or $Payload['smtp_port'] -cne '465' -or $Payload['smtp_user'] -cne 'resend' -or $Payload['smtp_sender_name'] -cne 'DriveIt' -or $Payload['smtp_admin_email'] -cne 'noreply@driveit.com.tr' -or $Payload['site_url'] -cne 'https://driveit.com.tr'){throw 'payload_target_invalid'}
}

function New-P2WriteIntent {
    param([string]$Path,[string]$RunId)
    # CreateNew is the cross-process persistent guard. Never remove it automatically.
    try {$stream=[IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)}
    catch [IO.IOException] {throw 'prior_write_intent_requires_review'}
    try {
        $bytes=[Text.Encoding]::UTF8.GetBytes((@{project='arwnbogcswisfesayosy';runId=$RunId;state='WRITE_INTENT_NO_AUTOMATIC_RETRY'}|ConvertTo-Json -Compress))
        $stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)
    } finally {$stream.Dispose()}
}

function Test-P2DeepEqual {
    param($Left,$Right)
    if($null -eq $Left -or $null -eq $Right){return ($null -eq $Left -and $null -eq $Right)}
    if($Left -is [Collections.IDictionary] -or $Right -is [Collections.IDictionary]){
        if($Left -isnot [Collections.IDictionary] -or $Right -isnot [Collections.IDictionary] -or $Left.Count -ne $Right.Count){return $false}
        foreach($key in $Left.Keys){if(-not $Right.Contains($key) -or -not (Test-P2DeepEqual $Left[$key] $Right[$key])){return $false}}
        return $true
    }
    if(($Left -is [Collections.IEnumerable] -and $Left -isnot [string]) -or ($Right -is [Collections.IEnumerable] -and $Right -isnot [string])){
        if($Left -is [string] -or $Right -is [string]){return $false}
        $a=@($Left);$b=@($Right);if($a.Count -ne $b.Count){return $false}
        for($i=0;$i -lt $a.Count;$i++){if(-not (Test-P2DeepEqual $a[$i] $b[$i])){return $false}}
        return $true
    }
    return ($Left.GetType() -eq $Right.GetType() -and $Left -ceq $Right)
}

function Test-P2SecretField {
    param([string]$Name)
    return $Name -match '(^smtp_pass$|_secret(s)?$|_api_key$|_auth_token$|_access_key$|^sms_test_otp$)'
}

function Test-P2TargetFieldEqual {
    param([string]$Name,$Expected,$Actual)
    if($Expected -isnot [string] -or $Actual -isnot [string]){return $false}
    if($Name -eq 'uri_allow_list'){
        $a=@($Expected.Split(',')|ForEach-Object{$_.Trim()}|Sort-Object -Unique)
        $b=@($Actual.Split(',')|ForEach-Object{$_.Trim()}|Sort-Object -Unique)
        return Test-P2DeepEqual $a $b
    }
    if($Name -like 'mailer_templates_*_content'){
        $crlf=[string][char]13+[char]10;$lf=[string][char]10
        return $Expected.Replace($crlf,$lf) -ceq $Actual.Replace($crlf,$lf)
    }
    if($Name -eq 'site_url'){
        return ($Expected -ceq 'https://driveit.com.tr' -and $Actual -cmatch '^https://driveit\.com\.tr/?$')
    }
    return $Expected -ceq $Actual
}

function Get-P2ConfigComparison {
    param([Collections.IDictionary]$Before,[Collections.IDictionary]$Current,[Collections.IDictionary]$Expected)
    $targetMismatch=[Collections.Generic.List[string]]::new();$protectedMismatch=[Collections.Generic.List[string]]::new();$baselineMismatch=[Collections.Generic.List[string]]::new()
    foreach($key in $Expected.Keys){
        if(Test-P2SecretField $key){continue}
        if(-not $Current.Contains($key) -or -not (Test-P2TargetFieldEqual $key $Expected[$key] $Current[$key])){$targetMismatch.Add($key)}
    }
    foreach($key in @(@($Before.Keys)+@($Current.Keys)|Sort-Object -Unique)){
        if(Test-P2SecretField $key){continue}
        if(-not $Before.Contains($key) -or -not $Current.Contains($key) -or -not (Test-P2DeepEqual $Before[$key] $Current[$key])){
            $baselineMismatch.Add($key)
            if(-not $Expected.Contains($key)){$protectedMismatch.Add($key)}
        }
    }
    return [ordered]@{targetMismatchFields=@($targetMismatch);protectedMismatchFields=@($protectedMismatch);targetNonsecretMatch=($targetMismatch.Count -eq 0);protectedNonsecretMatch=($protectedMismatch.Count -eq 0);baselineNonsecretMatch=($baselineMismatch.Count -eq 0);baselineMismatchFields=@($baselineMismatch);signupClosed=($Current['disable_signup'] -eq $true);smtpCredentialStorage='UNVERIFIED_API_OPAQUE'}
}

function Invoke-P2AuthTransaction {
    param([scriptblock]$Api,[scriptblock]$Backup,[scriptblock]$Smtp,[string]$SendingKey,
          [string]$Confirmation,[string]$Recovery,[bool]$ScopeAttested,
          [Collections.IDictionary]$Trace=@{},[scriptblock]$Checkpoint={param($State)})
    $ref='arwnbogcswisfesayosy';$endpoint='/v1/projects/'+$ref+'/config/auth'
    $Trace['policy']='one-patch-no-automatic-rollback-or-retry'
    if(-not $ScopeAttested){throw 'scope_not_attested'}
    if($SendingKey -cnotmatch '^re_[A-Za-z0-9_-]+$'){throw 'invalid_key_format'}
    $Trace['stage']='project_identity';$project=& $Api 'GET' ('/v1/projects/'+$ref) $null
    if($project['id'] -cne $ref -or $project['name'] -cne 'DriveIt-PROD' -or $project['status'] -cne 'ACTIVE_HEALTHY'){throw 'live_target_mismatch'}
    $Trace['stage']='auth_config_read';$before=& $Api 'GET' $endpoint $null
    if($before['disable_signup'] -ne $true){throw 'signup_not_closed'}
    if($before['mailer_autoconfirm'] -ne $false){throw 'confirmation_not_required'}
    $redirects=@(([string]$before['uri_allow_list']).Split(',',[StringSplitOptions]::RemoveEmptyEntries)|ForEach-Object{$_.Trim()})
    $callback='com.osaracx.driveit://auth/callback'
    foreach($redirect in $redirects){
        if($redirect -ceq $callback){continue}
        $uri=$null
        if(-not [Uri]::TryCreate($redirect,[UriKind]::Absolute,[ref]$uri) -or $redirect -match '[*?]' -or $uri.Scheme -cne 'https' -or $uri.Host -cnotin @('driveit.com.tr','www.driveit.com.tr') -or $uri.UserInfo -or $uri.Fragment -or -not $uri.IsDefaultPort){throw 'existing_redirect_needs_review'}
    }
    $fields=[ordered]@{
        smtp_host='smtp.resend.com';smtp_port='465';smtp_user='resend';smtp_pass=$SendingKey
        smtp_admin_email='noreply@driveit.com.tr';smtp_sender_name='DriveIt';site_url='https://driveit.com.tr'
        uri_allow_list=((@($redirects)+@($callback)|Select-Object -Unique)-join ',')
        mailer_templates_confirmation_content=$Confirmation;mailer_templates_recovery_content=$Recovery
    }
    foreach($key in $fields.Keys){if($key -ne 'smtp_pass' -and -not $before.Contains($key)){throw 'baseline_field_missing'}}
    Assert-P2ApprovedPayload $fields
    $guard='{{ if eq .RedirectTo "'+$callback+'" }}'
    foreach($template in @($Confirmation,$Recovery)){
        $positions=@($guard,'<a href="{{ .ConfirmationURL }}">','{{ else }}','{{ end }}')|ForEach-Object{$template.IndexOf($_)}
        if(@($positions|Where-Object{$_ -lt 0}).Count -or $positions[0] -ge $positions[1] -or $positions[1] -ge $positions[2] -or $positions[2] -ge $positions[3] -or ([regex]::Matches($template,'href=').Count -ne 1) -or $template -match '\.SiteURL|\.TokenHash'){throw 'unsafe_template'}
    }
    $Trace['stage']='smtp_auth';$Trace['service']='resend-smtp';$Trace['method']='AUTH';$Trace['endpoint']='smtp.resend.com:465';$Trace['httpStatus']=$null
    & $Smtp $SendingKey|Out-Null
    $Trace['stage']='encrypted_backup';$Trace['service']='local-dpapi';$Trace['method']=$null;$Trace['endpoint']=$null
    $backupInfo=& $Backup $before
    if(-not $backupInfo.verified){throw 'backup_not_verified'}
    $Trace['backupPath']=$backupInfo.path;$Trace['backupSha256']=$backupInfo.sha256
    & $Checkpoint $Trace|Out-Null
    $Trace['stage']='auth_config_prewrite_recheck';$latest=& $Api 'GET' $endpoint $null
    foreach($key in @(@($before.Keys)+@($latest.Keys)|Sort-Object -Unique)){
        if(Test-P2SecretField $key){continue}
        if(-not $before.Contains($key) -or -not $latest.Contains($key) -or -not (Test-P2DeepEqual $before[$key] $latest[$key])){$Trace['mismatchField']=$key;throw 'config_changed_before_write'}
    }
    try {
        $Trace['stage']='auth_config_patch';$Trace['approvedFieldNames']=@($fields.Keys)
        & $Checkpoint $Trace|Out-Null
        & $Api 'PATCH' $endpoint $fields|Out-Null
        $Trace['patchAccepted']=$true
        & $Checkpoint $Trace|Out-Null
        $Trace['stage']='auth_config_readback';$after=& $Api 'GET' $endpoint $null
        $comparison=Get-P2ConfigComparison $before $after $fields
        $Trace['postApplyComparison']=$comparison
        if(-not $comparison.targetNonsecretMatch){throw 'readback_nonsecret_mismatch'}
        if(-not $comparison.protectedNonsecretMatch -or -not $comparison.signupClosed){throw 'protected_nonsecret_changed'}
        $Trace['stage']='complete'
        & $Checkpoint $Trace|Out-Null
        return [ordered]@{
            status='PARTIAL';code='applied_nonsecret_verified_secret_unverified';project=$ref
            patchAccepted=$true;targetNonsecretFieldsVerified=9;protectedNonsecretSettingsUnchanged=$true;signupClosed=$true
            smtpCredentialStorage='UNVERIFIED_API_OPAQUE';smtpAuthBeforePatchPassed=$true;secretRollbackAttempted=$false
            existingRedirectsPreserved=$true;scopeEvidence='operator-dashboard-attestation'
            backupVerified=$true;backupPath=$backupInfo.path;backupSha256=$backupInfo.sha256
            emailSent=$false;androidLiveAcceptance='NOT_RUN';groupDrive='UNCHANGED_NOT_RETESTED';nextAction='STOP_NO_RETRY'
        }
    } catch {
        $failure=$_.Exception.Message
        $first=[ordered]@{code=$(if($failure -cmatch '^[a-z][a-z0-9_]{0,80}$'){$failure}else{'local_transaction_error'})}
        foreach($key in @('stage','service','method','endpoint','httpStatus','mismatchField','validationFields')){if($Trace.Contains($key)){$first[$key]=$Trace[$key]}}
        $Trace['firstFailure']=$first;$Trace['automaticRollbackAttempted']=$false;$Trace['nextAction']='STOP_NO_RETRY'
        # First failure is persisted before optional GET reconciliation. No second PATCH.
        try {& $Checkpoint $Trace|Out-Null} catch {$Trace['failureCheckpointFailed']=$true}
        try {
            $Trace['stage']='failure_readonly_reconcile';$current=& $Api 'GET' $endpoint $null
            $Trace['failureReconciliation']=Get-P2ConfigComparison $before $current $fields
        } catch {$Trace['reconciliationFailed']=$true}
        try {& $Checkpoint $Trace|Out-Null} catch {$Trace['failureCheckpointFailed']=$true}
        throw 'apply_stopped_no_automatic_retry_or_rollback'
    } finally {$SendingKey=$null;$fields['smtp_pass']=$null}
}

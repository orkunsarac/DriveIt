Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'reconcile_p2_template_metadata.ps1') -LibraryOnly
$expected=[ordered]@{smtp_host='smtp.resend.com';smtp_port='465';smtp_user='resend';smtp_admin_email='noreply@driveit.com.tr';smtp_sender_name='DriveIt';site_url='https://driveit.com.tr';uri_allow_list='com.osaracx.driveit://auth/callback';mailer_templates_confirmation_content='synthetic-new-confirmation';mailer_templates_recovery_content='synthetic-new-recovery'}
$before=[ordered]@{};foreach($key in $expected.Keys){$before[$key]=$expected[$key]}
$before.mailer_templates_confirmation_content='synthetic-old-confirmation';$before.mailer_templates_recovery_content='synthetic-old-recovery'
$before['mailer_templates_invite_content']='synthetic-private-invite'
$before['mailer_templates_custom_contents']=@{MAILER_TEMPLATES_CONFIRMATION_CONTENT=$false;MAILER_TEMPLATES_RECOVERY_CONTENT=$false;MAILER_TEMPLATES_INVITE_CONTENT=$false}
$before['disable_signup']=$true;$before['rate_limit_email_sent']=30;$before['smtp_pass']='synthetic-secret-do-not-output'
$before=$before|ConvertTo-Json -Depth 10|ConvertFrom-Json -AsHashtable
$cases=@('derived_only','body_loss','metadata_key_loss','wrong_flag','wrong_type','protected_drift','target_drift','signup_open','empty_map')
foreach($case in $cases){
    $current=$before|ConvertTo-Json -Depth 10|ConvertFrom-Json -AsHashtable
    foreach($key in $expected.Keys){$current[$key]=$expected[$key]}
    $current.mailer_templates_custom_contents.MAILER_TEMPLATES_CONFIRMATION_CONTENT=$true
    $current.mailer_templates_custom_contents.MAILER_TEMPLATES_RECOVERY_CONTENT=$true
    switch($case){
        'body_loss'{$current.mailer_templates_invite_content=''}
        'metadata_key_loss'{$current.mailer_templates_custom_contents.Remove('MAILER_TEMPLATES_INVITE_CONTENT')}
        'wrong_flag'{$current.mailer_templates_custom_contents.MAILER_TEMPLATES_INVITE_CONTENT=$true}
        'wrong_type'{$current.mailer_templates_custom_contents='not-an-object'}
        'protected_drift'{$current.rate_limit_email_sent=31}
        'target_drift'{$current.smtp_host='wrong.example'}
        'signup_open'{$current.disable_signup=$false}
        'empty_map'{$current.mailer_templates_custom_contents=@{}}
    }
    $result=Compare-P2TemplateMetadata $before $current $expected
    $decision=if($case -eq 'derived_only'){'ACCEPTABLE'}elseif($case -eq 'body_loss'){'REPAIR_REQUIRED'}else{'UNKNOWN'}
    if($result.decision -cne $decision){throw ('wrong_decision_'+$case)}
    if($result.smtpCredentialStorage -cne 'UNVERIFIED_API_OPAQUE'){throw 'false_secret_acceptance'}
    if(($result|ConvertTo-Json -Depth 10) -match 'synthetic-private|synthetic-secret|synthetic-new|synthetic-old'){throw 'template_or_secret_disclosure'}
    'PASS: '+$case
}
'PASS: 9 reconciliation cases; no network, writes or template content disclosure'

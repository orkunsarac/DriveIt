Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'p2_rollback_comparison.ps1')
$before=@{smtp_host='synthetic-host';smtp_pass='synthetic-password-not-for-output';disable_signup=$true;site_url=$null;security_captcha_secret='synthetic-captcha-not-for-output'}
$current=$before.Clone()
$result=Compare-P2RollbackConfig $before $current
if(-not $result.nonsecretBaselineMatches -or $result.smtpPasswordRestoration -cne 'UNVERIFIED' -or $result.secretFieldsExcluded.Count -ne 2){throw 'secret_false_verification'}
if(($result|ConvertTo-Json -Depth 8) -match 'synthetic-password|synthetic-captcha'){throw 'secret_disclosure'}
'PASS: identical secret representations never prove restoration or disclose values'
$current.site_url=''
$result=Compare-P2RollbackConfig $before $current
if($result.nonsecretBaselineMatches -or $result.targetedNonsecretFields.site_url -cne 'DIFFERENT_OR_MISSING'){throw 'null_empty_false_match'}
'PASS: null and empty are distinct'
$current=$before.Clone();$current.disable_signup=$false
$result=Compare-P2RollbackConfig $before $current
if($result.signupClosed -or $result.nonsecretBaselineMatches -or $result.differingFieldNames -notcontains 'disable_signup'){throw 'signup_change_not_detected'}
'PASS: signup and nonsecret drift detected'
$current=$before.Clone();$current.Remove('smtp_host')
$result=Compare-P2RollbackConfig $before $current
if($result.nonsecretBaselineMatches){throw 'missing_field_not_detected'}
'PASS: missing field fails comparison'

function Compare-P2RollbackConfig {
    param([System.Collections.IDictionary]$Before,[System.Collections.IDictionary]$Current)
    $fields=@('smtp_host','smtp_port','smtp_user','smtp_admin_email','smtp_sender_name','site_url','uri_allow_list','mailer_templates_confirmation_content','mailer_templates_recovery_content')
    $comparison=[ordered]@{};$different=[Collections.Generic.List[string]]::new();$unverifiable=[Collections.Generic.List[string]]::new()
    foreach($key in @(@($Before.Keys)+@($Current.Keys)|Sort-Object -Unique)){
        if($key -match '(^smtp_pass$|_secret(s)?$|_api_key$|_auth_token$|_access_key$|^sms_test_otp$)'){$unverifiable.Add($key);continue}
        $same=$Before.Contains($key) -and $Current.Contains($key) -and (($Before[$key]|ConvertTo-Json -Depth 50 -Compress) -ceq ($Current[$key]|ConvertTo-Json -Depth 50 -Compress))
        if(-not $same){$different.Add($key)}
        if($key -in $fields){$comparison[$key]=if($same){'MATCH'}else{'DIFFERENT_OR_MISSING'}}
    }
    return [ordered]@{targetedNonsecretFields=$comparison;nonsecretBaselineMatches=($different.Count -eq 0);differingFieldNames=@($different);secretFieldsExcluded=@($unverifiable);smtpPasswordRestoration='UNVERIFIED';signupClosed=($Current['disable_signup'] -eq $true);groupDrive='AUTH_CONFIG_PATCH_DOES_NOT_CONTROL_THIS_GATE';playAuthSync='NOT_SERVER_AUTH_CONFIG_FIELDS'}
}

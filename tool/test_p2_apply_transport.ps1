Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'p2_prod_auth_transaction.ps1')
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'run_p2_prod_auth_apply.ps1'),[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'runner_parse_failed'}
# Exercise the actual runner's transport/checkpoint code, not a duplicate implementation.
$apiAssignment=$ast.Find({param($node) $node -is [Management.Automation.Language.AssignmentStatementAst] -and $node.Left.Extent.Text -ceq '$api'},$true)
$apiExpression=$apiAssignment.Right.Find({param($node) $node -is [Management.Automation.Language.ScriptBlockExpressionAst]},$true)
$api=$apiExpression.ScriptBlock.GetScriptBlock()
$checkpointAssignment=$ast.Find({param($node) $node -is [Management.Automation.Language.AssignmentStatementAst] -and $node.Left.Extent.Text -ceq '$checkpoint'},$true)
$checkpoint=$checkpointAssignment.Right.Find({param($node) $node -is [Management.Automation.Language.ScriptBlockExpressionAst]},$true).ScriptBlock.GetScriptBlock()
$contract=Get-Content -LiteralPath (Join-Path $PSScriptRoot '../supabase/prod/p2_auth_contract_snapshot.json') -Raw|ConvertFrom-Json -AsHashtable
$folder=Join-Path (Split-Path $PSScriptRoot) ('tmp/p2-transport-test-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $folder|Out-Null
try {
    foreach($case in @('success','http400','second_patch','prior_intent','unsafe_payload')){
        $journalPath=Join-Path $folder ($case+'-journal.json')
        $intentPath=Join-Path $folder ($case+'-intent.json')
        $runId='synthetic-run';$limits=@{patchCount=0}
        $trace=[ordered]@{stage='auth_config_patch';prodWriteAttempted=$false}
        $client=[pscustomobject]@{Calls=0;Status=$(if($case -eq 'http400'){400}else{200})}
        $client|Add-Member -MemberType ScriptMethod -Name SendAsync -Value {
            param($request)
            if($request.RequestUri.Host -cne 'api.supabase.com' -or $request.Method.Method -cne 'PATCH'){throw 'test_request_not_allowed'}
            $this.Calls++
            $response=[Net.Http.HttpResponseMessage]::new([Net.HttpStatusCode]$this.Status)
            $text=if($this.Status -eq 400){'{"message":"mailer_templates_confirmation_content invalid: re_never_log_this"}'}else{'{"smtp_pass":"re_never_log_this"}'}
            $response.Content=[Net.Http.StringContent]::new($text)
            return [Threading.Tasks.Task]::FromResult($response)
        }
        $payload=[ordered]@{smtp_host='smtp.resend.com';smtp_port='465';smtp_user='resend';smtp_pass='re_synthetic';smtp_admin_email='noreply@driveit.com.tr';smtp_sender_name='DriveIt';site_url='https://driveit.com.tr';uri_allow_list='com.osaracx.driveit://auth/callback';mailer_templates_confirmation_content='synthetic';mailer_templates_recovery_content='synthetic'}
        if($case -eq 'prior_intent'){New-P2WriteIntent $intentPath 'prior-run'}
        if($case -eq 'unsafe_payload'){$payload.disable_signup=$false}
        $caught=$null
        try {& $api 'PATCH' '/v1/projects/arwnbogcswisfesayosy/config/auth' $payload|Out-Null;if($case -eq 'second_patch'){& $api 'PATCH' '/v1/projects/arwnbogcswisfesayosy/config/auth' $payload|Out-Null}}
        catch {$caught=$_.Exception.Message}
        switch($case){
            'success' {if($caught -or $client.Calls -ne 1 -or $trace.httpStatus -ne 200){throw ('transport_success_failed: '+$caught)}}
            'http400' {if($caught -cne 'http_400' -or $trace.validationFields -notcontains 'mailer_templates_confirmation_content' -or $client.Calls -ne 1){throw 'validation_diagnostics_failed'}}
            'second_patch' {if($caught -cne 'single_patch_limit' -or $client.Calls -ne 1){throw 'single_patch_failed'}}
            'prior_intent' {if($caught -cne 'prior_write_intent_requires_review' -or $client.Calls -ne 0){throw 'persistent_guard_failed'}}
            'unsafe_payload' {if($caught -cne 'payload_field_count_invalid' -or $client.Calls -ne 0){throw 'payload_guard_failed'}}
        }
        if(Test-Path $journalPath){if((Get-Content $journalPath -Raw) -match 're_synthetic|re_never_log_this'){throw 'credential_in_journal'}}
        'PASS: actual runner transport '+$case
    }
} finally {
    Get-ChildItem -LiteralPath $folder -File|ForEach-Object {Remove-Item -LiteralPath $_.FullName}
    Remove-Item -LiteralPath $folder
}

param([ValidateSet('Invite','Recovery','Status')][string]$Action='Status')
throw 'P0 preparation-only lock: legacy PROD tooling is retired. No network, credentials or data operations permitted. P1 requires separate approval.'
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$recipientConfig = Join-Path $PSScriptRoot '../tmp/diagnostic_acceptance/r4-email-delivery.local.clixml'
if (!(Test-Path -LiteralPath $recipientConfig -PathType Leaf)) { throw 'Local R4 recipient configuration missing' }
$recipientSecret = Import-Clixml -LiteralPath $recipientConfig
if ($recipientSecret -isnot [Security.SecureString]) { throw 'Invalid local R4 recipient configuration' }
try { $deliveryRecipient = [Net.NetworkCredential]::new('', $recipientSecret).Password } finally { $recipientSecret.Dispose() }
if ([string]::IsNullOrWhiteSpace($deliveryRecipient)) { throw 'Local R4 recipient is empty' }
Set-Location (Join-Path $PSScriptRoot '..')
$ref='arwnbogcswisfesayosy'
$callback='com.osaracx.driveit://auth/callback'
$audit=(& ./tool/prod_readiness_audit.ps1)|ConvertFrom-Json
if($audit.projectRef -cne $ref -or $audit.status -cne 'ACTIVE_HEALTHY' -or !$audit.disableSignup -or $audit.evidence.gate -ne $false -or !$audit.playCallbackAllowlisted){throw 'Closed PROD target preconditions failed'}
$folder=Join-Path $env:USERPROFILE '.driveit-secrets'
$journal=Join-Path $folder 'r4-email-delivery.clixml'
function Save-Record($value){
 $secure=ConvertTo-SecureString ($value|ConvertTo-Json -Compress) -AsPlainText -Force
 try{$secure|Export-Clixml -LiteralPath $journal}finally{$secure.Dispose()}
}
function Read-Record {
 $secure=Import-Clixml -LiteralPath $journal
 $pointer=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
 try{[Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)|ConvertFrom-Json}finally{[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer);$secure.Dispose()}
}
$pat=Import-Clixml (Join-Path $folder 'supabase-prod-pat.clixml')
if($pat -is [Management.Automation.PSCredential]){$pat=$pat.Password}
$ptr=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($pat)
try {
 $token=[Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)
 $response=Invoke-WebRequest -Uri "https://api.supabase.com/v1/projects/$ref/api-keys" -Headers @{Authorization=('Bearer '+$token)} -SkipHttpErrorCheck -TimeoutSec 30
 if($response.StatusCode -ne 200){throw ('Key metadata access HTTP '+$response.StatusCode)}
 $keys=@($response.Content|ConvertFrom-Json)
 $service=@($keys|Where-Object name -ceq 'service_role');$public=@($keys|Where-Object name -ceq 'anon')
 if($service.Count -ne 1 -or $public.Count -ne 1){throw 'Expected server test keys missing'}
 if($Action -eq 'Invite'){
  if(Test-Path -LiteralPath $journal){throw 'Existing email run retained; do not resend or overwrite'}
  if($audit.evidence.authUsers -ne 0){throw 'Fresh invite requires zero accounts; unknown users must not be modified'}
  $record=[pscustomobject]@{project=$ref;run=[guid]::NewGuid().ToString();email=$deliveryRecipient;userId=$null;invite='attempting';recovery='not_sent'}
  Save-Record $record
  $headers=@{apikey=$service[0].api_key;Authorization=('Bearer '+$service[0].api_key)}
  $body=@{email=$record.email;data=@{r4_delivery_run=$record.run}}|ConvertTo-Json -Compress
  $response=Invoke-WebRequest -Uri ("https://$ref.supabase.co/auth/v1/invite?redirect_to="+[uri]::EscapeDataString($callback)) -Method Post -Headers $headers -ContentType 'application/json' -Body $body -SkipHttpErrorCheck -TimeoutSec 45
  if($response.StatusCode -notin @(200,201)){throw ('Invite HTTP '+$response.StatusCode+'; no automatic retry; encrypted attempt retained')}
  $user=$response.Content|ConvertFrom-Json
  if(!$user.id -or $user.email -cne $record.email){throw 'Invite identity response mismatch; stop and reconcile'}
  $record.userId=$user.id;$record.invite='accepted_by_auth';Save-Record $record
  'PASS: one invite accepted by Auth; delivery and Android callback pending. No token or link printed.'
 }else{
  if(!(Test-Path -LiteralPath $journal)){throw 'No approved invite journal exists'}
  $record=Read-Record
  if($record.project -cne $ref -or $record.email -cne $deliveryRecipient -or !$record.userId){throw 'Encrypted test scope mismatch'}
  $headers=@{apikey=$service[0].api_key;Authorization=('Bearer '+$service[0].api_key)}
  $response=Invoke-WebRequest -Uri "https://$ref.supabase.co/auth/v1/admin/users/$($record.userId)" -Headers $headers -SkipHttpErrorCheck -TimeoutSec 30
  if($response.StatusCode -ne 200){throw ('Scoped test status HTTP '+$response.StatusCode)}
  $user=$response.Content|ConvertFrom-Json
  if($user.email -cne $record.email -or $user.user_metadata.r4_delivery_run -cne $record.run){throw 'Test account ownership marker mismatch'}
  if($Action -eq 'Recovery'){
   if(!$user.email_confirmed_at){throw 'Invite confirmation not completed; preserve first link before recovery'}
   if($record.recovery -cne 'not_sent'){throw 'Recovery already attempted; no automatic resend'}
   $record.recovery='attempting';Save-Record $record
   $headers=@{apikey=$public[0].api_key}
   $response=Invoke-WebRequest -Uri ("https://$ref.supabase.co/auth/v1/recover?redirect_to="+[uri]::EscapeDataString($callback)) -Method Post -Headers $headers -ContentType 'application/json' -Body (@{email=$record.email}|ConvertTo-Json -Compress) -SkipHttpErrorCheck -TimeoutSec 45
   if($response.StatusCode -ne 200){throw ('Recovery HTTP '+$response.StatusCode+'; no automatic retry')}
   $record.recovery='accepted_by_auth';Save-Record $record
  }
  [pscustomobject]@{invite=$record.invite;recovery=$record.recovery;emailConfirmed=![string]::IsNullOrWhiteSpace([string]$user.email_confirmed_at);delivery='USER_OBSERVATION_REQUIRED'}|ConvertTo-Json
 }
}finally{
 [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)
 $token=$null;$keys=$null;$headers=$null;$response=$null;$user=$null;$service=$null;$public=$null;$pat=$null;$record=$null
}

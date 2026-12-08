$ErrorActionPreference='Stop'
Set-Location (Join-Path $PSScriptRoot '..')
$previous=@{}
try {
 foreach($field in @('KEY','EMAIL','PASSWORD')){
  $name='DRIVEIT_SESSION_'+$field;$previous[$name]=[Environment]::GetEnvironmentVariable($name)
  if($field -eq 'EMAIL'){$value=Read-Host 'DEV temporary test email'}else{$secure=Read-Host ('DEV '+$field+' (hidden)') -AsSecureString;$value=[System.Net.NetworkCredential]::new('',$secure).Password}
  [Environment]::SetEnvironmentVariable($name,$value);$value=$null
 }
 & flutter test --no-pub test/manual_session_dev_live_test.dart
 if($LASTEXITCODE -ne 0){throw 'DEV session acceptance failed; no credentials saved'}
}finally{foreach($name in $previous.Keys){[Environment]::SetEnvironmentVariable($name,$previous[$name])}}

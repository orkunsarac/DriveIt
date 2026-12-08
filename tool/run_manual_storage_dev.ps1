$ErrorActionPreference='Stop'
Set-Location (Join-Path $PSScriptRoot '..')
# User supplied test credentials only. Never query API keys or Android secrets.
$fields=@('KEY','A_EMAIL','A_PASSWORD','B_EMAIL','B_PASSWORD')
$start=[System.Diagnostics.ProcessStartInfo]::new('C:\Users\PC\.deno\bin\deno.exe')
$start.UseShellExecute=$false
$start.Arguments='run --allow-net=viqngnjfgknpxtoapzcg.supabase.co --allow-env=DRIVEIT_STORAGE_KEY,DRIVEIT_STORAGE_A_EMAIL,DRIVEIT_STORAGE_A_PASSWORD,DRIVEIT_STORAGE_B_EMAIL,DRIVEIT_STORAGE_B_PASSWORD --allow-write=tmp/dev_storage_acceptance_result.json tool/manual_storage_dev_http.ts'
try {
 foreach($field in $fields){
  if($field -match 'EMAIL'){$value=Read-Host $field}else{
   $secure=Read-Host ($field+' (DEV test only; hidden)') -AsSecureString
   $value=[System.Net.NetworkCredential]::new('', $secure).Password
  }
  $start.Environment['DRIVEIT_STORAGE_'+$field]=$value
  $value=$null
 }
 $process=[System.Diagnostics.Process]::Start($start);$process.WaitForExit()
 if($process.ExitCode -ne 0){throw 'DEV HTTP acceptance not passed; credentials not recorded'}
 & (Join-Path $PSScriptRoot 'verify_manual_storage_dev_result.ps1')
}finally{foreach($field in $fields){$start.Environment.Remove('DRIVEIT_STORAGE_'+$field)|Out-Null}}


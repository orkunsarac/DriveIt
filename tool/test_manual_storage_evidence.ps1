$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'manual_storage_evidence.ps1')
$script:passed=0
function Check($ok,[string]$label){if(!$ok){throw ('FAIL '+$label)};$script:passed++}
function Reject([scriptblock]$action,[string]$label){$rejected=$false;try{& $action|Out-Null}catch{$rejected=$true};Check $rejected $label}
$array='[{"evidence":{"existing":1,"missing":0,"manifest":1}}]'
$envelope='{"boundary":"test","rows":[{"evidence":{"existing":1,"missing":0,"manifest":1}}],"warning":"untrusted"}'
foreach($json in @($array,$envelope)){
 $lines=@('Initialising login role...')+@(($json|ConvertFrom-Json -NoEnumerate|ConvertTo-Json -Depth 10) -split "`n")+@('A new CLI version is available')
 $e=Read-ManualStorageCatalogEvidence $lines
 Check ($e.existing -eq 1 -and $e.missing -eq 0 -and $e.manifest -eq 1) 'normal/agent JSON with CLI decorations'
}
foreach($bad in @('[]','{"rows":[]}','{"evidence":{"existing":1,"missing":0,"manifest":1}}','{"rows":[{}]}','[{"evidence":{"existing":0,"missing":0,"manifest":1}}]','[{"evidence":{"existing":1,"missing":1,"manifest":1}}]','[{"evidence":{"existing":1,"missing":0,"manifest":0}}]','[{"evidence":{"existing":"1","missing":0,"manifest":1}}]','[{"evidence":{"existing":1,"missing":0}}]','[{"evidence":{"existing":1,"missing":0,"manifest":1}},{"evidence":{"existing":1,"missing":0,"manifest":1}}]','[{bad','no JSON')){
 Reject {Read-ManualStorageCatalogEvidence @($bad)} 'malformed/missing/ambiguous/failed count must reject'
}
$valid=[pscustomobject]@{project='viqngnjfgknpxtoapzcg';httpAB='PASS';officialA_before_after='PASS';canonicalHash='PASS';officialB='PASS';existingDenied='PASS';missingDenied='PASS';existingPathHash=('a'*64);missingPathHash=('b'*64);objectSha256=('c'*64);existingHttp=400;missingHttp=400;existingBodyStatus='404';device=$false}
Assert-ManualStorageHttpEvidence $valid
Check $true 'complete HTTP evidence accepted'
foreach($field in @('httpAB','officialA_before_after','canonicalHash','officialB','existingDenied','missingDenied')){
 $copy=$valid|ConvertTo-Json|ConvertFrom-Json
 $copy.$field='FAIL'
 Reject {Assert-ManualStorageHttpEvidence $copy} 'each HTTP failure must reject'
 $copy.PSObject.Properties.Remove($field)
 Reject {Assert-ManualStorageHttpEvidence $copy} 'each missing HTTP proof must reject'
}
foreach($change in @(@('project','prod'),@('existingPathHash','not-a-hash'),@('missingPathHash',('a'*64)),@('existingBodyStatus','400'),@('missingHttp',200),@('device',$true))){
 $copy=$valid|ConvertTo-Json|ConvertFrom-Json;$copy.($change[0])=$change[1]
 Reject {Assert-ManualStorageHttpEvidence $copy} 'wrong scope/status/control/device must reject'
}
Write-Output ('PASS: '+$script:passed+' verifier regression assertions')

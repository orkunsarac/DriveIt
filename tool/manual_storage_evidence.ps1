function Read-ManualStorageCatalogEvidence {
 param([Parameter(Mandatory)][string[]]$Lines)
 $text=$Lines -join "`n"
 if($text.Length -gt 524288){throw 'Catalog response too large'}
 $start=-1
 for($i=0;$i -lt $Lines.Count;$i++){if($Lines[$i] -match '^\s*[\[{]'){$start=$i;break}}
 if($start -lt 0){throw 'Missing catalog JSON'}
 $parsed=$null
 for($end=$start;$end -lt $Lines.Count;$end++){
  if($Lines[$end] -notmatch '[\]}]\s*$'){continue}
  $candidate=$Lines[$start..$end] -join "`n"
  try{$parsed=ConvertFrom-Json -InputObject $candidate -NoEnumerate -ErrorAction Stop;break}catch{continue}
 }
 if($null -eq $parsed){throw 'Malformed catalog JSON'}
 if($parsed -is [array]){$rows=$parsed}
 elseif($null -ne $parsed.PSObject.Properties['rows'] -and $parsed.rows -is [array]){$rows=$parsed.rows}
 else{throw 'Unsupported catalog JSON shape'}
 if(@($rows).Count -ne 1 -or $null -eq $rows[0].PSObject.Properties['evidence']){throw 'Expected one catalog evidence row'}
 $e=$rows[0].evidence
 foreach($field in @('existing','missing','manifest')){
  if($null -eq $e -or $null -eq $e.PSObject.Properties[$field] -or ($e.$field -isnot [long] -and $e.$field -isnot [int])){throw 'Missing or noninteger catalog count'}
 }
 if($e.existing -ne 1 -or $e.missing -ne 0 -or $e.manifest -ne 1){throw 'Physical existence or absence control failed'}
 return $e
}
function Assert-ManualStorageHttpEvidence {
 param([Parameter(Mandatory)]$Result)
 if($Result.project -cne 'viqngnjfgknpxtoapzcg'){throw 'Wrong project'}
 foreach($field in @('httpAB','officialA_before_after','canonicalHash','officialB','existingDenied','missingDenied')){
  if($null -eq $Result.PSObject.Properties[$field] -or $Result.$field -cne 'PASS'){throw 'Incomplete HTTP acceptance evidence'}
 }
 foreach($field in @('existingPathHash','missingPathHash','objectSha256')){
  if($Result.$field -cnotmatch '^[0-9a-f]{64}$'){throw 'Invalid evidence hash'}
 }
 if($Result.existingPathHash -ceq $Result.missingPathHash){throw 'Missing control is not distinct'}
 if($Result.existingHttp -notin @(400,404) -or $Result.missingHttp -notin @(400,404) -or [string]$Result.existingBodyStatus -cne '404'){throw 'Unexpected denial evidence'}
 if($Result.device -isnot [bool] -or $Result.device){throw 'HTTP runner cannot establish device acceptance'}
}

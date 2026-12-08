param([Parameter(Mandatory, ValueFromRemainingArguments)][string[]]$FlutterArguments)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'driveit_maps_keys.ps1')
Invoke-DriveItMapsBuild DEV {
    & flutter @FlutterArguments
    if ($LASTEXITCODE -ne 0) { throw 'Flutter DEV command failed.' }
}

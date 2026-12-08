function Read-DriveItMapsKey([ValidateSet('DEV','PROD')][string]$Environment) {
    $path = Join-Path $PSScriptRoot "../android/.maps-local/$Environment.clixml"
    if (!(Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Maps $Environment key is missing. Run tool/setup_maps_keys.ps1 -Environment $Environment."
    }
    try {
        $secureKey = Import-Clixml -LiteralPath $path -ErrorAction Stop
        if ($secureKey -isnot [Security.SecureString]) { throw 'Invalid key record' }
        try { $key = [Net.NetworkCredential]::new('', $secureKey).Password }
        finally { $secureKey.Dispose() }
    } catch {
        throw "Cannot read the Maps $Environment key under the current Windows account."
    }
    if ($key -cnotmatch '^AIza[A-Za-z0-9_-]{35}$') { throw "Invalid Maps $Environment key format." }
    return $key
}

function Invoke-DriveItMapsBuild(
    [ValidateSet('DEV','PROD')][string]$Environment,
    [scriptblock]$Build
) {
    $key = Read-DriveItMapsKey $Environment
    $names = @('DRIVEIT_MAPS_DEV_KEY', 'DRIVEIT_MAPS_PROD_KEY')
    $previous = @{}
    foreach ($name in $names) { $previous[$name] = [Environment]::GetEnvironmentVariable($name, 'Process') }
    try {
        foreach ($name in $names) { Remove-Item "Env:$name" -ErrorAction SilentlyContinue }
        [Environment]::SetEnvironmentVariable("DRIVEIT_MAPS_${Environment}_KEY", $key, 'Process')
        & $Build 2>&1 | ForEach-Object { $_.ToString().Replace($key, '[REDACTED]') }
    } finally {
        foreach ($name in $names) {
            if ($null -eq $previous[$name]) { Remove-Item "Env:$name" -ErrorAction SilentlyContinue }
            else { [Environment]::SetEnvironmentVariable($name, $previous[$name], 'Process') }
        }
    }
}

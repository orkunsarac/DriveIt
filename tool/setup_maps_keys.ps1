param([Parameter(Mandatory)][ValidateSet('DEV','PROD')][string]$Environment)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if (!$IsWindows) { throw 'Maps key setup requires PowerShell 7 on Windows.' }
. (Join-Path $PSScriptRoot 'driveit_maps_keys.ps1')

$repo = Split-Path $PSScriptRoot
$relativePath = "android/.maps-local/$Environment.clixml"
git -C $repo -c core.fsmonitor=false check-ignore --quiet -- $relativePath
if ($LASTEXITCODE -ne 0) { throw 'Maps key storage must be excluded from Git.' }
$path = Join-Path $repo $relativePath
$folder = Split-Path $path
if ((Test-Path -LiteralPath $folder) -and ((Get-Item -LiteralPath $folder -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    throw 'Maps key storage must be a local directory.'
}
$other = if ($Environment -eq 'DEV') { 'PROD' } else { 'DEV' }
$secureKey = Read-Host "Paste the DriveIt Maps $Environment key (masked)" -AsSecureString
try {
    $key = [Net.NetworkCredential]::new('', $secureKey).Password
    if ($key -cnotmatch '^AIza[A-Za-z0-9_-]{35}$') { throw "Invalid Maps $Environment key format." }
    if ((Test-Path -LiteralPath (Join-Path $folder "$other.clixml")) -and $key -ceq (Read-DriveItMapsKey $other)) {
        throw 'DEV and PROD must use distinct Maps keys.'
    }
    New-Item -ItemType Directory -Path $folder -Force | Out-Null
    if (Test-Path -LiteralPath $path) { throw "Maps $Environment is already configured." }
    $secureKey | Export-Clixml -LiteralPath $path -NoClobber
    if ((Read-DriveItMapsKey $Environment) -cne $key) { throw 'Encrypted Maps record failed verification.' }
    Write-Output "Maps $Environment key saved and verified for this Windows account."
} finally {
    $secureKey.Dispose()
}

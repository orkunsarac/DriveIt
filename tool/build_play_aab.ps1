param([string]$Profile,[string]$PublicConfigPath,[switch]$IsolatedDev)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'driveit_maps_keys.ps1')
if($Profile -cne 'PLAY_CLOSED_BETA'){throw 'Explicit -Profile PLAY_CLOSED_BETA is required.'}
if(-not $PublicConfigPath -or -not (Test-Path -LiteralPath $PublicConfigPath -PathType Leaf)){throw 'A public Supabase configuration file is required.'}
$PublicConfigPath=(Resolve-Path -LiteralPath $PublicConfigPath).Path
$clientConfig=Get-Content -LiteralPath $PublicConfigPath -Raw|ConvertFrom-Json -AsHashtable
if($clientConfig.Count -ne 2 -or @($clientConfig.Keys|Where-Object{$_ -cnotin @('SUPABASE_URL','SUPABASE_PUBLISHABLE_KEY')}).Count){throw 'Client config must contain only URL and publishable key.'}
$expectedUrl=if($IsolatedDev){'https://viqngnjfgknpxtoapzcg.supabase.co'}else{'https://arwnbogcswisfesayosy.supabase.co'}
if($clientConfig['SUPABASE_URL'] -cne $expectedUrl -or $clientConfig['SUPABASE_PUBLISHABLE_KEY'] -cnotmatch '^sb_publishable_[A-Za-z0-9_-]+$'){throw 'Release profile target or public key type mismatch.'}
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$processVariables = @(
    'DRIVEIT_PLAY_RELEASE', 'DRIVEIT_PLAY_KEYSTORE', 'DRIVEIT_PLAY_KEY_ALIAS',
    'DRIVEIT_PLAY_STORE_PASSWORD', 'DRIVEIT_PLAY_KEY_PASSWORD', 'DRIVEIT_BUNDLETOOL_JAR'
)
$previous = @{}
foreach ($name in $processVariables) {
    $previous[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}

function ConvertFrom-SecurePrompt([string]$Prompt) {
    $secure = Read-Host -Prompt $Prompt -AsSecureString
    $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try { [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer) }
}

Push-Location $repoRoot
try {
    $prodTarget = Get-Content -Raw (Join-Path $repoRoot 'supabase/prod/target.json') | ConvertFrom-Json
    if ($prodTarget.projectRef -cne 'arwnbogcswisfesayosy' -or
        $prodTarget.url -cne 'https://arwnbogcswisfesayosy.supabase.co' -or
        !$prodTarget.p0PreparationOnly -or $prodTarget.deploymentApproved -ne $false -or
        $prodTarget.applicationActivationApproved -ne $false -or
        $prodTarget.groupDriveRequiredDefault -ne $false -or
        $prodTarget.signupRequiredDisabled -ne $true -or
        $prodTarget.workerSchedulingEnabled -ne $false) {
        throw 'Play build target is unbound or a release security gate is not closed.'
    }
    $approvedProdRefDefine = "--dart-define=DRIVEIT_APPROVED_PROD_PROJECT_REF=$($prodTarget.projectRef)"
    if($IsolatedDev){
        $env:DRIVEIT_PLAY_RELEASE='false'
        Invoke-DriveItMapsBuild DEV {
            flutter build apk --release --no-pub --dart-define=DRIVEIT_RELEASE_PROFILE=PLAY_CLOSED_BETA $approvedProdRefDefine "--dart-define-from-file=$PublicConfigPath" --dart-define=DRIVEIT_ISOLATED_ANDROID_TEST=true
            if($LASTEXITCODE -ne 0){throw 'Isolated closed-beta release APK build failed.'}
        }
        $apk=Join-Path $repoRoot 'build/app/outputs/flutter-apk/app-release.apk'
        & (Join-Path $PSScriptRoot 'verify_isolated_android_apk.ps1') -ApkPath $apk
        & (Join-Path $PSScriptRoot 'check_aab_native_alignment.ps1') -Bundle $apk
        Write-Host "PASS isolated DEV release profile APK: $apk"
        return
    }
    if ([string]::IsNullOrWhiteSpace($env:DRIVEIT_PLAY_KEYSTORE)) {
        $env:DRIVEIT_PLAY_KEYSTORE = 'C:\Users\PC\DriveIt-Signing\driveit-upload.jks'
    }
    if ([string]::IsNullOrWhiteSpace($env:DRIVEIT_PLAY_KEY_ALIAS)) {
        $env:DRIVEIT_PLAY_KEY_ALIAS = 'driveit-upload'
    }
    if ([string]::IsNullOrWhiteSpace($env:DRIVEIT_BUNDLETOOL_JAR)) {
        $env:DRIVEIT_BUNDLETOOL_JAR = Read-Host 'Path to the trusted bundletool JAR'
    }
    $keyStorePath = [IO.Path]::GetFullPath($env:DRIVEIT_PLAY_KEYSTORE)
    $bundletoolPath = [IO.Path]::GetFullPath($env:DRIVEIT_BUNDLETOOL_JAR)
    $repoPrefix = $repoRoot.TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    if ($keyStorePath.StartsWith($repoPrefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'The Play upload keystore must be stored outside the repository.'
    }
    if (!(Test-Path -LiteralPath $keyStorePath -PathType Leaf)) {
        throw 'The configured Play upload keystore does not exist; no build was attempted.'
    }
    if (!(Test-Path -LiteralPath $bundletoolPath -PathType Leaf)) {
        throw 'The configured bundletool JAR does not exist; no build was attempted.'
    }
    foreach ($name in @('DRIVEIT_PLAY_STORE_PASSWORD', 'DRIVEIT_PLAY_KEY_PASSWORD')) {
        if ([string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable($name, 'Process'))) {
            $prompt = if ($name -eq 'DRIVEIT_PLAY_STORE_PASSWORD') { 'Keystore password' } else { 'Upload key password' }
            [Environment]::SetEnvironmentVariable($name, (ConvertFrom-SecurePrompt $prompt), 'Process')
        }
    }

    $env:DRIVEIT_PLAY_RELEASE = 'true'
    Write-Host 'Building the Play AAB with the fixed store applicationId and external upload key.'
    Write-Host 'PLAY_CLOSED_BETA: controlled Auth/owner/sync/deletion enabled in artifact; Group Drive disabled. No live installation or activation.'
    Invoke-DriveItMapsBuild PROD {
        flutter build appbundle --release --no-pub `
            $approvedProdRefDefine `
            --dart-define=DRIVEIT_RELEASE_PROFILE=PLAY_CLOSED_BETA `
            "--dart-define-from-file=$PublicConfigPath"
        if ($LASTEXITCODE -ne 0) {
            throw 'Play AAB build failed; inspect the non-secret Gradle error above.'
        }
    }

    $bundlePath = Join-Path $repoRoot 'build\app\outputs\bundle\release\app-release.aab'
    if (!(Test-Path -LiteralPath $bundlePath -PathType Leaf)) {
        throw 'Flutter reported success but the expected Play AAB is missing.'
    }

    $java = Get-Command java -ErrorAction Stop
    $jarsigner = Get-Command jarsigner -ErrorAction Stop
    $keytool = Get-Command keytool -ErrorAction Stop
    & $java.Source -jar $bundletoolPath validate "--bundle=$bundlePath" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'bundletool rejected the AAB.' }

    $manifestText = & $java.Source -jar $bundletoolPath dump manifest `
        "--bundle=$bundlePath" --module=base
    if ($LASTEXITCODE -ne 0) { throw 'Could not read the AAB base manifest.' }
    if (($manifestText -join "`n") -notmatch 'package="com\.osaracx\.driveit"') {
        throw 'The AAB applicationId does not match the approved Play package.'
    }
    if (($manifestText -join "`n") -notmatch 'android:targetSdkVersion="36"') {
        throw 'The AAB target SDK is not API 36.'
    }
    if (($manifestText -join "`n") -notmatch 'android:versionCode="[1-9][0-9]*"') {
        throw 'The AAB does not contain a positive versionCode.'
    }
    if (($manifestText -join "`n") -notmatch 'android:versionName="[^"]+"') {
        throw 'The AAB does not contain a versionName.'
    }

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::OpenRead($bundlePath)
    try {
        if (!$zip.Entries.FullName.Contains('base/lib/arm64-v8a/libapp.so')) {
            throw 'The AAB is missing the required 64-bit ARM Flutter native library.'
        }
    }
    finally {
        $zip.Dispose()
    }

    # Upload certificates are self-signed by design; avoid -strict, which
    # treats the expected non-CA certificate chain as an error.
    & $jarsigner.Source -verify -certs $bundlePath *> $null
    if ($LASTEXITCODE -ne 0) { throw 'The AAB is not signed by a valid upload certificate.' }
    $certificate = & $keytool.Source -printcert -jarfile $bundlePath 2>$null
    if ($LASTEXITCODE -ne 0) { throw 'Could not inspect the AAB signing certificate.' }
    $fingerprint = ($certificate | Select-String 'SHA256:' | Select-Object -First 1).Line
    if ([string]::IsNullOrWhiteSpace($fingerprint)) {
        throw 'The AAB signing certificate has no readable SHA-256 fingerprint.'
    }

    Write-Host 'Verified Play AAB package, target SDK, version metadata, 64-bit ARM library, and upload signature.'
    Write-Host $fingerprint
    & (Join-Path $PSScriptRoot 'check_aab_native_alignment.ps1') -Bundle $bundlePath
    Write-Host "AAB: $bundlePath"
}
finally {
    foreach ($name in $processVariables) {
        $value = $previous[$name]
        if ($null -eq $value) {
            Remove-Item "Env:$name" -ErrorAction SilentlyContinue
        }
        else {
            [Environment]::SetEnvironmentVariable($name, $value, 'Process')
        }
    }
    Pop-Location
}

param()
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$false
$repoRoot=Split-Path $PSScriptRoot
$names=@('DRIVEIT_PLAY_RELEASE','DRIVEIT_PLAY_KEYSTORE','DRIVEIT_PLAY_KEY_ALIAS','DRIVEIT_PLAY_STORE_PASSWORD','DRIVEIT_PLAY_KEY_PASSWORD','DRIVEIT_MAPS_DEV_KEY','DRIVEIT_MAPS_PROD_KEY')
$previous=@{};foreach($name in $names){$previous[$name]=[Environment]::GetEnvironmentVariable($name)}
function Encode-Defines([string[]]$Defines){
    return ($Defines|ForEach-Object{[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($_))}) -join ','
}
function Test-Guard([string]$Name,[string[]]$Defines,[string]$Task,[string]$Expected,[bool]$Play=$true,[bool]$Accept=$false){
    $env:DRIVEIT_PLAY_RELEASE=$Play.ToString().ToLowerInvariant()
    $prior=$ErrorActionPreference
    try{
        $ErrorActionPreference='Continue'
        $output=& .\gradlew.bat $Task --offline --console=plain ("-Pdart-defines="+(Encode-Defines $Defines)) '-Ptarget=lib/main.dart' 2>&1|Out-String
        $code=$LASTEXITCODE
    }finally{$ErrorActionPreference=$prior}
    if(($code -eq 0) -ne $Accept -or $output -notmatch [regex]::Escape($Expected)){throw ('Guard failed: '+$Name)}
    foreach ($key in @($env:DRIVEIT_MAPS_DEV_KEY,$env:DRIVEIT_MAPS_PROD_KEY)) {
        if ($key -and $output.Contains($key)) { throw ('Maps value leaked: '+$Name) }
    }
    Write-Output ('PASS: '+$Name)
}
Set-Alias Reject Test-Guard
Push-Location (Join-Path $repoRoot 'android')
try{
    foreach($name in $names){Remove-Item "Env:$name" -ErrorAction SilentlyContinue}
    $devMaps = 'AIza' + ('D' * 35)
    $prodMaps = 'AIza' + ('P' * 35)
    $env:DRIVEIT_MAPS_PROD_KEY = $prodMaps
    $valid=@('DRIVEIT_RELEASE_PROFILE=PLAY_CLOSED_BETA','DRIVEIT_APPROVED_PROD_PROJECT_REF=arwnbogcswisfesayosy','SUPABASE_URL=https://arwnbogcswisfesayosy.supabase.co','SUPABASE_PUBLISHABLE_KEY=sb_publishable_build_guard_synthetic')
    Reject 'missing profile' @() ':app:verifyAndroidApplicationId' 'Play release requires explicit PLAY_CLOSED_BETA profile'
    Reject 'unknown profile' @('DRIVEIT_RELEASE_PROFILE=UNKNOWN') ':app:verifyAndroidApplicationId' 'Unknown DriveIt release profile'
    Reject 'Play cannot use DEV' @($valid|ForEach-Object{$_ -replace 'SUPABASE_URL=https://arwnbogcswisfesayosy','SUPABASE_URL=https://viqngnjfgknpxtoapzcg'}) ':app:verifyAndroidApplicationId' 'Closed beta Supabase target mismatch'
    Reject 'wrong PROD binding' @($valid|ForEach-Object{$_ -replace 'DRIVEIT_APPROVED_PROD_PROJECT_REF=arwnbogcswisfesayosy','DRIVEIT_APPROVED_PROD_PROJECT_REF=aaaaaaaaaaaaaaaaaaaa'}) ':app:verifyAndroidApplicationId' 'Closed beta PROD binding mismatch'
    Reject 'Group Drive override' ($valid+@('DRIVEIT_GROUP_DRIVE_ENABLED=true')) ':app:verifyAndroidApplicationId' 'Closed beta profile refuses feature overrides'
    Reject 'owner disable override' ($valid+@('DRIVEIT_LOCAL_OWNER_ACTIVATION=false')) ':app:verifyAndroidApplicationId' 'Closed beta profile refuses feature overrides'
    Reject 'secret key' @($valid|ForEach-Object{$_ -replace 'sb_publishable_build_guard_synthetic','sb_secret_synthetic'}) ':app:verifyAndroidApplicationId' 'Secret or service-role values are forbidden'
    Reject 'missing upload signing' $valid ':app:verifyPlayReleaseSigning' 'DRIVEIT_PLAY_KEYSTORE'
    Reject 'isolated cannot use PROD' ($valid+@('DRIVEIT_ISOLATED_ANDROID_TEST=true')) ':app:verifyAndroidApplicationId' 'Closed beta Supabase target mismatch' $false
    $dev=@($valid|ForEach-Object{$_ -replace 'SUPABASE_URL=https://arwnbogcswisfesayosy','SUPABASE_URL=https://viqngnjfgknpxtoapzcg'})+@('DRIVEIT_ISOLATED_ANDROID_TEST=true')
    Reject 'profile cannot build debug' $dev ':app:assembleDebug' 'Closed beta profile is release-only' $false
    Reject 'Play cannot be isolated' $dev ':app:verifyAndroidApplicationId' 'Play release and isolated Android test configurations cannot be combined'
    Reject 'duplicate profile define' ($valid+@('DRIVEIT_RELEASE_PROFILE=PLAY_CLOSED_BETA')) ':app:verifyAndroidApplicationId' 'Duplicate release configuration field'
    Test-Guard 'Play selects PROD' $valid ':app:verifyAndroidApplicationId' 'Verified Maps environment: PROD' $true $true
    Reject 'normal rejects PROD input' @() ':app:verifyAndroidApplicationId' 'Unexpected Maps input for PROD' $false
    $env:DRIVEIT_MAPS_PROD_KEY = $null
    Reject 'Play rejects missing PROD' $valid ':app:verifyAndroidApplicationId' 'Missing or invalid Maps PROD'
    Reject 'normal rejects missing DEV' @() ':app:verifyAndroidApplicationId' 'Missing or invalid Maps DEV' $false
    $env:DRIVEIT_MAPS_DEV_KEY = 'malformed-maps-fixture'
    Reject 'normal rejects malformed DEV' @() ':app:verifyAndroidApplicationId' 'Missing or invalid Maps DEV' $false
    $env:DRIVEIT_MAPS_DEV_KEY = $devMaps
    Reject 'Play rejects DEV input' $valid ':app:verifyAndroidApplicationId' 'Unexpected Maps input for DEV'
    Test-Guard 'normal selects DEV' @() ':app:verifyAndroidApplicationId' 'Verified Maps environment: DEV' $false $true
    Test-Guard 'isolated selects DEV' $dev ':app:verifyAndroidApplicationId' 'Verified Maps environment: DEV' $false $true
    $isolatedDev=@('DRIVEIT_ISOLATED_ANDROID_TEST=true','DRIVEIT_ISOLATED_DEV_APP=true')
    Test-Guard 'isolated DEV app profile allowed' $isolatedDev ':app:preDebugBuild' 'Verified Android applicationId: com.example.driveit_project.isolated_test' $false $true
    Reject 'isolated DEV app requires isolated package' @('DRIVEIT_ISOLATED_DEV_APP=true') ':app:preDebugBuild' 'Isolated DEV app profile requires an offline isolated debug APK only.' $false
    Reject 'isolated DEV app refuses Supabase target' ($isolatedDev+@('SUPABASE_URL=https://viqngnjfgknpxtoapzcg.supabase.co')) ':app:preDebugBuild' 'Isolated DEV app profile requires an offline isolated debug APK only.' $false
    Reject 'isolated DEV app refuses cloud opt-in' ($isolatedDev+@('DRIVEIT_ACCOUNT_SYNC_ENABLED=true')) ':app:preDebugBuild' 'Isolated DEV app profile requires an offline isolated debug APK only.' $false
    Reject 'isolated DEV app refuses group opt-in' ($isolatedDev+@('DRIVEIT_GROUP_DRIVE_ENABLED=true')) ':app:preDebugBuild' 'Isolated DEV app profile requires an offline isolated debug APK only.' $false
    Reject 'isolated DEV app refuses release' $isolatedDev ':app:preReleaseBuild' 'Isolated DEV app profile requires an offline isolated debug APK only.' $false
    Reject 'Play refuses isolated DEV app' ($dev+@('DRIVEIT_ISOLATED_DEV_APP=true')) ':app:preReleaseBuild' 'Play release and isolated Android test configurations cannot be combined'
}finally{
    Pop-Location
    foreach($name in $names){
        if ($null -eq $previous[$name]) { Remove-Item "Env:$name" -ErrorAction SilentlyContinue }
        else { [Environment]::SetEnvironmentVariable($name,$previous[$name]) }
    }
}
exit 0

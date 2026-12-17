# Builds a release APK for one environment and names it with the environment
# and the app version from pubspec.yaml (version: <name>+<build>).
#
#   .\scripts\build_apk.ps1              -> Test -> build\app\outputs\flutter-apk\ourland_test_v1.3.9_build1.apk
#   .\scripts\build_apk.ps1 -Env live    -> Live -> build\app\outputs\flutter-apk\ourland_live_v1.3.9_build1.apk
#
# To release a new version, bump `version:` in pubspec.yaml; the APK name follows.
# The environment is compiled in via --dart-define=ENV=..., see lib/config.dart.
param(
    [ValidateSet('test', 'live')]
    [string]$Env = 'test'
)

$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')

# Read "version: 1.3.9+1" from pubspec.yaml (ignores trailing comments).
$versionLine = Select-String -Path 'pubspec.yaml' -Pattern '^version:\s*([0-9]+\.[0-9]+\.[0-9]+)(\+([0-9]+))?' |
    Select-Object -First 1
if (-not $versionLine) { throw "Could not read 'version:' from pubspec.yaml" }
$versionName = $versionLine.Matches[0].Groups[1].Value
$buildNumber = $versionLine.Matches[0].Groups[3].Value
if (-not $buildNumber) { $buildNumber = '1' }

Write-Host "Building Ourland APK: environment=$($Env.ToUpper()) version=$versionName build=$buildNumber"
flutter build apk --release "--dart-define=ENV=$Env" "--build-name=$versionName" "--build-number=$buildNumber"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$outDir = 'build\app\outputs\flutter-apk'
$target = Join-Path $outDir "ourland_${Env}_v${versionName}_build${buildNumber}.apk"
Copy-Item (Join-Path $outDir 'app-release.apk') $target -Force
Write-Host "APK ready: $((Resolve-Path $target).Path)"

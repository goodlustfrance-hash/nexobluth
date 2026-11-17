$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
$localFlutter = Join-Path $projectRoot '.tooling/flutter/bin/flutter.bat'
if (Test-Path -LiteralPath $localFlutter) {
    $flutterCommand = $localFlutter
    $env:PUB_CACHE = Join-Path $projectRoot '.tooling/pub-cache'
} else {
    $flutterCommand = (Get-Command flutter -ErrorAction Stop).Source
}
Push-Location $projectRoot
try {
    $androidSdk = Join-Path $projectRoot '.tooling/android-sdk'
    if (Test-Path -LiteralPath $androidSdk) {
        $env:ANDROID_HOME = $androidSdk
        $env:ANDROID_SDK_ROOT = $androidSdk
    }
    & $flutterCommand --suppress-analytics pub get
    if ($LASTEXITCODE -ne 0) { throw 'Échec de récupération des dépendances.' }
    & $flutterCommand --suppress-analytics analyze --no-pub
    if ($LASTEXITCODE -ne 0) { throw "Échec de l'analyse." }
    & $flutterCommand --suppress-analytics test --no-pub
    if ($LASTEXITCODE -ne 0) { throw 'Échec des tests.' }
    & $flutterCommand --suppress-analytics build bundle --no-pub --debug
    if ($LASTEXITCODE -ne 0) { throw 'Échec de compilation du bundle.' }
} finally {
    Pop-Location
}

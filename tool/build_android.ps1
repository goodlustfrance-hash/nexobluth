$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
$localFlutter = Join-Path $projectRoot '.tooling/flutter/bin/flutter.bat'
$flutterCommand = if (Test-Path -LiteralPath $localFlutter) { $localFlutter } else { (Get-Command flutter -ErrorAction Stop).Source }
if (Test-Path -LiteralPath (Join-Path $projectRoot '.tooling/pub-cache')) {
    $env:PUB_CACHE = Join-Path $projectRoot '.tooling/pub-cache'
}
$androidSdk = Join-Path $projectRoot '.tooling/android-sdk'
if (Test-Path -LiteralPath $androidSdk) {
    $env:ANDROID_HOME = $androidSdk
    $env:ANDROID_SDK_ROOT = $androidSdk
}
$env:GRADLE_USER_HOME = Join-Path $projectRoot '.tooling/gradle'
Push-Location $projectRoot
try {
    & $flutterCommand --suppress-analytics pub get
    if ($LASTEXITCODE -ne 0) { throw 'Dépendances indisponibles.' }
    & $flutterCommand --suppress-analytics build apk --release --no-pub
    if ($LASTEXITCODE -ne 0) { throw 'Compilation Android interrompue.' }
    New-Item -ItemType Directory -Path (Join-Path $projectRoot 'artifacts') -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $projectRoot 'build/app/outputs/flutter-apk/app-release.apk') -Destination (Join-Path $projectRoot 'artifacts/NexoBluth-v2.2-android.apk') -Force
    Write-Output 'APK de développement : artifacts/NexoBluth-v2.2-android.apk (signature de test).'
} finally {
    Pop-Location
}

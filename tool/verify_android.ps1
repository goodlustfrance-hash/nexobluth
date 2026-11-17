param(
    [string]$ApkName = 'NexoBluth-v2.2-android.apk',
    [string]$PreviousName = 'NexoBluth-v2.1-android.apk'
)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
$artifact = Join-Path $projectRoot "artifacts/$ApkName"
$previous = Join-Path $projectRoot "artifacts/$PreviousName"
$buildTools = Join-Path $projectRoot '.tooling/android-sdk/build-tools/36.0.0'
$aapt = Join-Path $buildTools 'aapt.exe'
$apksigner = Join-Path $buildTools 'apksigner.bat'
$zipalign = Join-Path $buildTools 'zipalign.exe'
if (-not (Test-Path -LiteralPath $artifact)) { throw 'APK absente.' }
$signature = & $apksigner verify --verbose --print-certs $artifact
if ($LASTEXITCODE -ne 0) { throw 'Signature APK invalide.' }
$digest = ($signature | Select-String '^Signer #1 certificate SHA-256 digest:').ToString().Split(':', 2)[1].Trim()
if (Test-Path -LiteralPath $previous) {
    $oldSignature = & $apksigner verify --print-certs $previous
    if ($LASTEXITCODE -ne 0) { throw 'Ancienne signature APK invalide.' }
    $oldDigest = ($oldSignature | Select-String '^Signer #1 certificate SHA-256 digest:').ToString().Split(':', 2)[1].Trim()
    if ($digest -ne $oldDigest) { throw 'Signature différente : ne pas livrer comme mise à jour.' }
}
& $zipalign -c -P 16 4 $artifact
if ($LASTEXITCODE -ne 0) { throw 'Alignement APK invalide.' }
$badging = & $aapt dump badging $artifact
if ($LASTEXITCODE -ne 0) { throw 'Lecture manifeste impossible.' }
if (-not ($badging -match "package: name='com.nexobluth.nexobluth' versionCode='4' versionName='2.2.0'")) {
    throw 'Identité ou version Android inattendue.'
}
if ($badging -match "uses-permission: name='android.permission.(INTERNET|READ_EXTERNAL_STORAGE|WRITE_EXTERNAL_STORAGE|READ_MEDIA_IMAGES|READ_MEDIA_VIDEO|READ_MEDIA_AUDIO|MANAGE_EXTERNAL_STORAGE|REQUEST_INSTALL_PACKAGES)'") {
    throw "Permission inattendue dans l’APK finale."
}
if (-not ($badging -match "uses-permission: name='android.permission.RECORD_AUDIO'")) {
    throw 'Permission Microphone manquante.'
}
$hash = (Get-FileHash -LiteralPath $artifact -Algorithm SHA256).Hash.ToLowerInvariant()
Set-Content -LiteralPath "$artifact.sha256" -Value "$hash  $ApkName" -Encoding ascii
$badging | Select-String '^(package:|sdkVersion:|targetSdkVersion:|native-code:)'
Write-Output "Certificat SHA-256 : $digest"
if (Test-Path -LiteralPath $previous) { Write-Output 'Signature identique à la v2.' }
Write-Output "Taille : $((Get-Item -LiteralPath $artifact).Length) octets"
Write-Output "SHA-256 : $hash"
Write-Output 'Signature, alignement 16 Kio et permissions : valides.'

#requires -Version 7.5
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$SourcePath,
    [Parameter(Mandatory)][ValidatePattern('^[A-Z0-9]{10}$')][string]$KeyId,
    [Parameter(Mandatory)][guid]$IssuerId,
    [switch]$RemoveDownloadedSource
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'apple_api_crypto.ps1')
$directory = Join-Path $env:LOCALAPPDATA 'NexoBluth/appstore/7G674CY6CW'
[void][IO.Directory]::CreateDirectory($directory)
$destination = Join-Path $directory "$KeyId.p8.dpapi"
$metadataPath = Join-Path $directory "$KeyId.json"
if (Test-Path -LiteralPath $metadataPath) { throw 'Key metadata exists; refusing to overwrite.' }
[NexoAppleApiKey]::Protect((Resolve-Path -LiteralPath $SourcePath).Path, $destination)
$metadata = @{ keyId=$KeyId; issuerId=$IssuerId.ToString(); teamId='7G674CY6CW'; name='NexoBluth TestFlight'; role='DEVELOPER'; appId='6835697762'; protection='Windows DPAPI CurrentUser'; createdUtc=[DateTimeOffset]::UtcNow.ToString('o') }
$metadata | ConvertTo-Json | Set-Content -LiteralPath $metadataPath -Encoding utf8NoBOM
if ($RemoveDownloadedSource) { Remove-Item -LiteralPath $SourcePath -Force }
Write-Output 'Apple API key protected with Windows DPAPI; private key not displayed.'
if ($RemoveDownloadedSource) { Write-Output 'Unencrypted download removed.' }

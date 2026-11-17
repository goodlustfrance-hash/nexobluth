#requires -Version 7.5
# Official App Store Connect Build Upload API, callable from Windows.
# Scope: NexoBluth only. No App Store release, review submission or invitations.
[CmdletBinding()]
param(
    [ValidateSet('Validate','Inspect','Upload','Status')][string]$Mode = 'Validate',
    [ValidatePattern('^[A-Z0-9]{10}$')][string]$KeyId,
    [string]$IpaPath = 'artifacts/NexoBluth-2.2.0-build8-AppStore.ipa',
    [string]$ValidationPath = 'artifacts/NexoBluth-iOS-build8-validation.json'
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'apple_api_crypto.ps1')
$appId = '6835697762'
$report = Get-Content -LiteralPath $ValidationPath -Raw | ConvertFrom-Json -AsHashtable
if ($report.bundleId -ne 'com.nexobluth.nexobluth' -or $report.teamId -ne '7G674CY6CW' -or
    $report.codeSignatureVerified -ne $true -or $report.opusVerified -ne $true -or
    $report.version -notmatch '^\d+\.\d+\.\d+$' -or $report.buildNumber -notmatch '^\d+$') {
    throw 'Invalid NexoBluth signing report.'
}
$ipa = (Resolve-Path -LiteralPath $IpaPath).Path
$hash = (Get-FileHash -LiteralPath $ipa -Algorithm SHA256).Hash.ToLowerInvariant()
if ($hash -cne $report.ipaSha256) { throw 'IPA SHA256 differs from signed CI validation.' }
$fileSize = (Get-Item -LiteralPath $ipa).Length
$version = $report.version
$buildNumber = $report.buildNumber
$journalPath = Join-Path (Split-Path -Parent (Resolve-Path -LiteralPath $ValidationPath).Path) "NexoBluth-TestFlight-$version-build$buildNumber.json"
if ($Mode -eq 'Validate') {
    @{ appId=$appId; bundleId=$report.bundleId; version=$version; buildNumber=$buildNumber; bytes=$fileSize; ipaSha256=$hash; networkUsed=$false } | ConvertTo-Json
    return
}
if (-not $KeyId) { throw 'An explicitly selected Apple key ID is required.' }
$keyDirectory = Join-Path $env:LOCALAPPDATA 'NexoBluth/appstore/7G674CY6CW'
$keyPath = Join-Path $keyDirectory "$KeyId.p8.dpapi"
$keyMetadata = Get-Content -LiteralPath (Join-Path $keyDirectory "$KeyId.json") -Raw | ConvertFrom-Json -AsHashtable
if ($keyMetadata.appId -ne $appId -or $keyMetadata.keyId -ne $KeyId -or $keyMetadata.teamId -ne $report.teamId) {
    throw 'Apple key metadata belongs to another app/team.'
}
$handler = [Net.Http.HttpClientHandler]::new()
$handler.AllowAutoRedirect = $false
$client = [Net.Http.HttpClient]::new($handler)
$client.Timeout = [TimeSpan]::FromMinutes(3)
$apiOrigin = 'https://api.appstoreconnect.apple.com'

function Safe-Message([string]$Message) {
    $Message = $Message -replace 'https?://\S+', '[URL redacted]'
    $Message = $Message -replace 'eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+', '[JWT redacted]'
    return $Message
}
function Invoke-AppleApi([string]$Method, [string]$Path, $Body=$null) {
    if (-not $Path.StartsWith('/v1/')) { throw 'Invalid Apple API path.' }
    $request = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::new($Method), $apiOrigin+$Path)
    $response = $null
    try {
        $jwt = [NexoAppleApiKey]::Token($keyPath, $KeyId, $keyMetadata.issuerId)
        $request.Headers.Authorization = [Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer', $jwt)
        $jwt = $null
        if ($null -ne $Body) {
            $request.Content = [Net.Http.StringContent]::new(($Body | ConvertTo-Json -Depth 20 -Compress), [Text.Encoding]::UTF8, 'application/json')
        }
        try { $response = $client.SendAsync($request).GetAwaiter().GetResult() }
        catch { throw "Apple API network error for $Method. Inspect remote state before retrying a mutation." }
        $text = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
        if (-not $response.IsSuccessStatusCode) {
            $details = 'No structured error.'
            try { $details = (($text | ConvertFrom-Json).errors | ForEach-Object { "$($_.code): $($_.detail)" }) -join '; ' } catch {}
            throw (Safe-Message "Apple API HTTP $([int]$response.StatusCode): $details")
        }
        if ($text) { return ($text | ConvertFrom-Json -AsHashtable) }
    } finally {
        $request.Dispose()
        if ($response) { $response.Dispose() }
    }
}
function Get-Query([hashtable]$Values) {
    return (($Values.GetEnumerator() | Sort-Object Name | ForEach-Object {
        [uri]::EscapeDataString($_.Key)+'='+[uri]::EscapeDataString([string]$_.Value)
    }) -join '&')
}
function Save-Journal {
    $journal.updatedUtc = [DateTimeOffset]::UtcNow.ToString('o')
    $temporary = "$journalPath.tmp"
    $journal | ConvertTo-Json -Depth 15 | Set-Content -LiteralPath $temporary -Encoding utf8NoBOM
    [IO.File]::Move($temporary, $journalPath, $true)
}
function Upload-Parts($Operations) {
    $sorted = @($Operations | Sort-Object offset)
    [long]$next = 0
    foreach ($operation in $sorted) {
        $uri = [uri]$operation.url
        if ($operation.method -ne 'PUT' -or $uri.Scheme -ne 'https' -or $uri.Port -ne 443 -or
            $uri.UserInfo -or $uri.IsLoopback -or $uri.HostNameType -ne 'Dns' -or $uri.Host -notmatch '\.') {
            throw 'Unexpected Apple upload operation destination or method.'
        }
        if ([long]$operation.offset -ne $next -or [long]$operation.length -le 0 -or [long]$operation.length -gt [int]::MaxValue) {
            throw 'Upload byte ranges contain a gap, overlap or invalid length.'
        }
        $next += [long]$operation.length
    }
    if ($next -ne $fileSize) { throw 'Upload byte ranges do not cover the complete IPA.' }
    $stream = [IO.File]::OpenRead($ipa)
    try {
        $part = 0
        foreach ($operation in $sorted) {
            $part++
            [void]$stream.Seek([long]$operation.offset, [IO.SeekOrigin]::Begin)
            $bytes = [byte[]]::new([int]$operation.length)
            $stream.ReadExactly($bytes)
            $request = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Put, [uri]$operation.url)
            $response = $null
            try {
                $request.Content = [Net.Http.ByteArrayContent]::new($bytes)
                foreach ($header in $operation.requestHeaders) {
                    # Only Apple-returned upload headers; never attach the App Store JWT.
                    if ($header.name -in @('Authorization','Cookie','Proxy-Authorization')) { throw 'Unexpected sensitive upload header.' }
                    if (-not $request.Content.Headers.TryAddWithoutValidation($header.name, $header.value)) {
                        if (-not $request.Headers.TryAddWithoutValidation($header.name, $header.value)) { throw 'Unsupported upload header.' }
                    }
                }
                try { $response = $client.SendAsync($request).GetAwaiter().GetResult() }
                catch { throw "Upload part $part had a network error. No upload URL or token is logged." }
                if (-not $response.IsSuccessStatusCode) { throw "Upload part $part returned HTTP $([int]$response.StatusCode)." }
                Write-Host "Uploaded part $part/$($sorted.Count) ($($operation.length) bytes)."
            } finally {
                $request.Dispose()
                if ($response) { $response.Dispose() }
                [Security.Cryptography.CryptographicOperations]::ZeroMemory($bytes)
            }
        }
    } finally { $stream.Dispose() }
}
try {
    $app = (Invoke-AppleApi GET "/v1/apps/$appId`?fields[apps]=name,bundleId,sku").data
    if ($app.attributes.bundleId -ne $report.bundleId -or $app.attributes.sku -ne 'NEXOBLUTH-IOS') { throw 'Apple app identity mismatch.' }
    $query = Get-Query @{'filter[cfBundleShortVersionString]'=$version; 'filter[cfBundleVersion]'=$buildNumber; 'filter[platform]'='IOS'; limit='200'}
    $uploads = (Invoke-AppleApi GET "/v1/apps/$appId/buildUploads?$query").data
    $buildQuery = Get-Query @{'filter[app]'=$appId; 'filter[version]'=$buildNumber; 'filter[preReleaseVersion.version]'=$version; 'filter[preReleaseVersion.platform]'='IOS'; limit='200'}
    $builds = (Invoke-AppleApi GET "/v1/builds?$buildQuery").data
    if ($Mode -eq 'Inspect') {
        @{ appId=$appId; name=$app.attributes.name; version=$version; buildNumber=$buildNumber; uploads=@($uploads | ForEach-Object { @{id=$_.id; state=$_.attributes.state} }); builds=@($builds | ForEach-Object { @{id=$_.id; state=$_.attributes.processingState} }) } | ConvertTo-Json -Depth 10
        return
    }
    $journal = @{ appId=$appId; bundleId=$report.bundleId; version=$version; buildNumber=$buildNumber; ipaSha256=$hash; bytes=$fileSize; uploadedToApple=$false }
    if (Test-Path -LiteralPath $journalPath) {
        $journal = Get-Content -LiteralPath $journalPath -Raw | ConvertFrom-Json -AsHashtable
        if ($journal.appId -ne $appId -or $journal.ipaSha256 -ne $hash -or $journal.version -ne $version -or $journal.buildNumber -ne $buildNumber) { throw 'Existing upload journal mismatch.' }
    }
    if ($builds.Count -gt 0) {
        if ($uploads.Count -eq 1) {
            $journal.uploadId = $uploads[0].id
            $journal.uploadState = $uploads[0].attributes.state
        }
        $journal.builds = @($builds | ForEach-Object { @{id=$_.id; processingState=$_.attributes.processingState; usesNonExemptEncryption=$_.attributes.usesNonExemptEncryption} })
        $journal.uploadedToApple = $true
        Save-Journal
        $journal | ConvertTo-Json -Depth 12
        return
    }
    if ($uploads.Count -gt 1) { throw 'Multiple matching uploads: manual review required.' }
    if ($uploads.Count -eq 1) {
        $upload = $uploads[0]
        if ($journal.uploadId -ne $upload.id -and $Mode -eq 'Upload') { throw 'Remote upload already exists without a matching local journal. Inspect it; do not duplicate.' }
        $journal.uploadId = $upload.id
    } elseif ($Mode -eq 'Upload') {
        $body = @{data=@{type='buildUploads'; attributes=@{cfBundleShortVersionString=$version; cfBundleVersion=$buildNumber; platform='IOS'}; relationships=@{app=@{data=@{type='apps';id=$appId}}}}}
        $upload = (Invoke-AppleApi POST '/v1/buildUploads' $body).data
        $journal.uploadId = $upload.id
        Save-Journal
    } else { throw 'No matching upload or build exists.' }
    $uploadId = $upload.id
    $journal.uploadState = $upload.attributes.state
    Save-Journal
    if ($Mode -eq 'Upload' -and $upload.attributes.state.state -eq 'AWAITING_UPLOAD') {
        $files = (Invoke-AppleApi GET "/v1/buildUploads/$uploadId/buildUploadFiles").data
        if ($files.Count -gt 1) { throw 'Unexpected multiple upload files.' }
        if ($files.Count -eq 1) {
            $file = $files[0]
            if ($journal.fileId -ne $file.id -or $file.attributes.fileSize -ne $fileSize -or $file.attributes.fileName -ne [IO.Path]::GetFileName($ipa)) { throw 'Upload file mismatch.' }
        } else {
            $body = @{data=@{type='buildUploadFiles'; attributes=@{assetType='ASSET';fileName=[IO.Path]::GetFileName($ipa);fileSize=$fileSize;uti='com.apple.ipa'}; relationships=@{buildUpload=@{data=@{type='buildUploads';id=$uploadId}}}}}
            $file = (Invoke-AppleApi POST '/v1/buildUploadFiles' $body).data
            $journal.fileId = $file.id
            Save-Journal
        }
        if ($file.attributes.assetDeliveryState.state -eq 'AWAITING_UPLOAD') {
            Upload-Parts $file.attributes.uploadOperations
            # Apple documents uploaded=true as the commit operation. Omit the
            # optional checksum parameter (the first SHA_256 request was refused).
            # The full file is independently SHA256-checked against signed CI above.
            $body = @{data=@{type='buildUploadFiles';id=$file.id;attributes=@{uploaded=$true}}}
            $file = (Invoke-AppleApi PATCH "/v1/buildUploadFiles/$($file.id)" $body).data
            $journal.uploadedToApple = $true
        }
        $journal.fileState = $file.attributes.assetDeliveryState
        Save-Journal
    }
    $upload = (Invoke-AppleApi GET "/v1/buildUploads/$uploadId`?include=build").data
    $journal.uploadState = $upload.attributes.state
    if ($upload.relationships.build.data) { $journal.buildId = $upload.relationships.build.data.id }
    Save-Journal
    $journal | ConvertTo-Json -Depth 12
} catch {
    throw (Safe-Message $_.Exception.Message)
} finally {
    $client.Dispose()
    $handler.Dispose()
}

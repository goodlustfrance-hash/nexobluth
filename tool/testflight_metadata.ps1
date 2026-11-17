#requires -Version 7.5
# NexoBluth metadata only. No invitations, public links, encryption declaration,
# build distribution, review submission, release, or permission changes.
[CmdletBinding()]
param(
    [ValidateSet('Inspect','Prepare')][string]$Mode = 'Inspect',
    [ValidatePattern('^[A-Z0-9]{10}$')][string]$KeyId = 'U5SJKQ52A6',
    [string]$PreparationPath = 'artifacts/NexoBluth-TestFlight-beta-preparation.json'
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'apple_api_crypto.ps1')
$appId = '6835697762'
$buildId = '141decb2-20c5-41ce-b87a-b29121438b6d'
$keyDirectory = Join-Path $env:LOCALAPPDATA 'NexoBluth/appstore/7G674CY6CW'
$keyPath = Join-Path $keyDirectory "$KeyId.p8.dpapi"
$keyMetadata = Get-Content -LiteralPath (Join-Path $keyDirectory "$KeyId.json") -Raw | ConvertFrom-Json -AsHashtable
if ($keyMetadata.appId -ne $appId -or $keyMetadata.teamId -ne '7G674CY6CW' -or $keyMetadata.keyId -ne $KeyId) { throw 'Wrong Apple key metadata.' }
$handler = [Net.Http.HttpClientHandler]::new()
$handler.AllowAutoRedirect = $false
$client = [Net.Http.HttpClient]::new($handler)
$client.Timeout = [TimeSpan]::FromSeconds(45)
function Invoke-NexoMetadataApi([string]$Method, [string]$Path, $Body=$null) {
    if ($Path -notmatch '^/v1/' -or $Path.Contains('..')) { throw 'Invalid API path.' }
    if ($Method -notin @('GET','POST','PATCH')) { throw 'Forbidden method.' }
    if ($Method -ne 'GET') {
        if ($Mode -ne 'Prepare' -or $Path -notmatch '^/v1/(betaAppLocalizations|betaBuildLocalizations|betaAppReviewDetails|betaGroups)(/[A-Za-z0-9-]+)?$') { throw 'Forbidden mutation.' }
        if ($Body.data.type -eq 'betaGroups' -and ($Method -ne 'POST' -or $Body.data.attributes.publicLinkEnabled -ne $false -or $Body.data.relationships.ContainsKey('betaTesters') -or $Body.data.relationships.ContainsKey('builds'))) { throw 'Group must be empty and private.' }
    }
    $request = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::new($Method), 'https://api.appstoreconnect.apple.com'+$Path)
    $response = $null
    try {
        $jwt = [NexoAppleApiKey]::Token($keyPath, $KeyId, $keyMetadata.issuerId)
        $request.Headers.Authorization = [Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer', $jwt)
        $jwt = $null
        if ($null -ne $Body) { $request.Content = [Net.Http.StringContent]::new(($Body | ConvertTo-Json -Depth 15 -Compress), [Text.Encoding]::UTF8, 'application/json') }
        try { $response = $client.SendAsync($request).GetAwaiter().GetResult() } catch { throw 'Apple network error. Inspect state before retrying a mutation.' }
        $raw = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
        if (-not $response.IsSuccessStatusCode) {
            $codes = 'No structured code'
            try { $codes = (($raw | ConvertFrom-Json).errors | ForEach-Object { $_.code }) -join ', ' } catch {}
            throw "Apple API HTTP $([int]$response.StatusCode), $codes ($Method $($Path.Split('?')[0]))."
        }
        if ($raw) { return ($raw | ConvertFrom-Json -AsHashtable) }
    } finally { $request.Dispose(); if ($response) { $response.Dispose() } }
}
function Get-NexoState {
    $app = (Invoke-NexoMetadataApi GET "/v1/apps/$appId").data
    if ($app.attributes.bundleId -ne 'com.nexobluth.nexobluth' -or $app.attributes.sku -ne 'NEXOBLUTH-IOS') { throw 'Wrong application.' }
    $buildApp = (Invoke-NexoMetadataApi GET "/v1/builds/$buildId/app").data
    if ($buildApp.id -ne $appId) { throw 'Build belongs to another app.' }
    $build = (Invoke-NexoMetadataApi GET "/v1/builds/$buildId").data
    if ($build.attributes.version -ne '8' -or $build.attributes.processingState -ne 'VALID') { throw 'Unexpected build.' }
    $appLocalizations = (Invoke-NexoMetadataApi GET "/v1/apps/$appId/betaAppLocalizations?limit=200").data
    $buildLocalizations = (Invoke-NexoMetadataApi GET "/v1/builds/$buildId/betaBuildLocalizations?limit=200").data
    $review = (Invoke-NexoMetadataApi GET "/v1/apps/$appId/betaAppReviewDetail").data
    $groups = (Invoke-NexoMetadataApi GET "/v1/apps/$appId/betaGroups?limit=200").data
    $betaDetail = (Invoke-NexoMetadataApi GET "/v1/builds/$buildId/buildBetaDetail").data
    return @{app=$app; build=$build; appLocalizations=@($appLocalizations); buildLocalizations=@($buildLocalizations); review=$review; groups=@($groups); betaDetail=$betaDetail}
}
function Set-NexoLocalization([string]$Type, [array]$Existing, [hashtable]$Attributes, [string]$ParentType, [string]$ParentId) {
    $matches = @($Existing | Where-Object { $_.attributes.locale -eq $Attributes.locale })
    if ($matches.Count -gt 1) { throw 'Duplicate localization.' }
    if ($matches.Count -eq 1) {
        $updates = $Attributes.Clone()
        $updates.Remove('locale')
        $changed = @($updates.Keys | Where-Object { $matches[0].attributes[$_] -cne $updates[$_] })
        if ($changed.Count -eq 0) { return }
        $id = $matches[0].id
        $null = Invoke-NexoMetadataApi PATCH "/v1/$Type/$id" @{data=@{type=$Type; id=$id; attributes=$updates}}
    } else {
        $relation = if ($ParentType -eq 'apps') {'app'} else {'build'}
        $null = Invoke-NexoMetadataApi POST "/v1/$Type" @{data=@{type=$Type; attributes=$Attributes; relationships=@{$relation=@{data=@{type=$ParentType; id=$ParentId}}}}}
    }
}
try {
    $state = Get-NexoState
    if ($Mode -eq 'Prepare') {
        $draft = Get-Content -LiteralPath $PreparationPath -Raw | ConvertFrom-Json -AsHashtable
        if ($draft.appId -ne $appId -or $draft.buildId -ne $buildId -or ($draft.countries -join ',') -ne 'MA,US') { throw 'Wrong draft scope.' }
        foreach ($localization in $draft.localizations) {
            Set-NexoLocalization 'betaAppLocalizations' $state.appLocalizations @{locale=$localization.locale; description=$localization.description; feedbackEmail='contact@software4u.cloud'} 'apps' $appId
            Set-NexoLocalization 'betaBuildLocalizations' $state.buildLocalizations @{locale=$localization.locale; whatsNew=$localization.whatsNew} 'builds' $buildId
        }
        if ($state.review) {
            $id = $state.review.id
            $null = Invoke-NexoMetadataApi PATCH "/v1/betaAppReviewDetails/$id" @{data=@{type='betaAppReviewDetails'; id=$id; attributes=@{contactFirstName='ABDELKRIM'; contactLastName='RTAIMATE'; contactEmail='contact@software4u.cloud'; demoAccountRequired=$false; notes=$draft.reviewNotes}}}
        }
        foreach ($group in $draft.groups) {
            if (@($state.groups | Where-Object { $_.attributes.name -ceq $group.name }).Count -eq 0) {
                $null = Invoke-NexoMetadataApi POST '/v1/betaGroups' @{data=@{type='betaGroups'; attributes=@{name=$group.name; isInternalGroup=$group.internal; publicLinkEnabled=$false}; relationships=@{app=@{data=@{type='apps'; id=$appId}}}}}
            }
        }
        $state = Get-NexoState
        foreach ($loc in $draft.localizations) {
            $savedApp = @($state.appLocalizations | Where-Object { $_.attributes.locale -eq $loc.locale })
            $savedBuild = @($state.buildLocalizations | Where-Object { $_.attributes.locale -eq $loc.locale })
            if ($savedApp.Count -ne 1 -or $savedApp[0].attributes.description -cne $loc.description -or $savedApp[0].attributes.feedbackEmail -cne 'contact@software4u.cloud' -or $savedBuild.Count -ne 1 -or $savedBuild[0].attributes.whatsNew -cne $loc.whatsNew) { throw 'Saved localization verification failed.' }
        }
    }
    # Do not log phone numbers, credentials, tester lists or API response bodies.
    $summary = @{appId=$appId; buildId=$buildId; mode=$Mode; checkedUtc=[DateTimeOffset]::UtcNow.ToString('o'); buildState=$state.build.attributes.processingState; encryptionDeclaration=$state.build.attributes.usesNonExemptEncryption; betaState=$state.betaDetail.attributes; appLocales=@($state.appLocalizations | ForEach-Object { @{locale=$_.attributes.locale; descriptionPresent=[bool]$_.attributes.description; feedbackEmailPresent=[bool]$_.attributes.feedbackEmail; privacyPolicyUrlPresent=[bool]$_.attributes.privacyPolicyUrl} }); buildLocales=@($state.buildLocalizations | ForEach-Object { @{locale=$_.attributes.locale; instructionsPresent=[bool]$_.attributes.whatsNew} }); reviewContactPresent=[bool]$state.review.attributes.contactEmail; reviewPhonePresent=[bool]$state.review.attributes.contactPhone; reviewNotesPresent=[bool]$state.review.attributes.notes; groups=@($state.groups | ForEach-Object { @{id=$_.id; name=$_.attributes.name; internal=$_.attributes.isInternalGroup; publicLinkEnabled=$_.attributes.publicLinkEnabled} }); reviewSubmittedByScript=$false; testersInvitedByScript=$false}
    $summary | ConvertTo-Json -Depth 12
    if ($Mode -eq 'Prepare') { $summary | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath 'artifacts/NexoBluth-TestFlight-metadata-status.json' -Encoding utf8NoBOM }
} finally { $client.Dispose(); $handler.Dispose() }

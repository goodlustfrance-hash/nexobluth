#requires -Version 7.5
# Negative preflight tests: must stop before credential access or network use.
$ErrorActionPreference = 'Stop'
$workspace = Split-Path -Parent $PSScriptRoot
$temporary = Join-Path ([IO.Path]::GetTempPath()) ('nexo-upload-tests-' + [guid]::NewGuid())
[void][IO.Directory]::CreateDirectory($temporary)
$ipa = Join-Path $temporary 'invalid.ipa'
$reportPath = Join-Path $temporary 'validation.json'
$scriptPath = Join-Path $workspace 'tool/upload_testflight.ps1'
[IO.File]::WriteAllBytes($ipa, [byte[]](1,2,3,4))
$base = @{bundleId='com.nexobluth.nexobluth';teamId='7G674CY6CW';version='2.2.0';buildNumber='8';codeSignatureVerified=$true;opusVerified=$true;ipaSha256=('0'*64)}
try {
    $cases = @(
        @{name='modified IPA'; change=@{}; expected='IPA SHA256 differs'},
        @{name='wrong app'; change=@{bundleId='com.example.other'}; expected='Invalid NexoBluth signing report'},
        @{name='unsigned archive'; change=@{codeSignatureVerified=$false}; expected='Invalid NexoBluth signing report'},
        @{name='wrong team'; change=@{teamId='OTHERTEAM1'}; expected='Invalid NexoBluth signing report'}
    )
    foreach ($case in $cases) {
        $report = $base.Clone()
        foreach ($pair in $case.change.GetEnumerator()) { $report[$pair.Key] = $pair.Value }
        $report | ConvertTo-Json | Set-Content -LiteralPath $reportPath -Encoding utf8NoBOM
        $result = & pwsh -NoProfile -File $scriptPath -Mode Upload -IpaPath $ipa -ValidationPath $reportPath 2>&1 | Out-String
        if ($LASTEXITCODE -eq 0 -or $result -notmatch [regex]::Escape($case.expected)) { throw "Preflight failed to reject: $($case.name)" }
        Write-Output "PASS: $($case.name) refused before credentials/network."
    }
} finally {
    Remove-Item -LiteralPath $ipa, $reportPath -Force -ErrorAction SilentlyContinue
    # Exact newly-created empty directory only; no recursive deletion.
    [IO.Directory]::Delete($temporary)
}

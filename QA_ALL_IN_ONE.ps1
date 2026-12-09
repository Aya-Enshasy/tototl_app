# TOTOTL INTGRX - Run a single local technical QA pass on Windows.
# PowerShell: Set-ExecutionPolicy -Scope Process Bypass; .\QA_ALL_IN_ONE.ps1
# Optional: .\QA_ALL_IN_ONE.ps1 -RunOnDevice
param([switch]$RunOnDevice)

$ErrorActionPreference = 'Continue'
Set-Location $PSScriptRoot
$reportFolder = Join-Path $PSScriptRoot ('qa_results_' + (Get-Date -Format 'yyyyMMdd_HHmmss'))
New-Item -ItemType Directory -Force -Path $reportFolder | Out-Null
$summary = New-Object 'System.Collections.Generic.List[object]'

function Stage($title, $command, $argsList) {
    Write-Host "`n=== $title ===" -ForegroundColor Cyan
    $log = Join-Path $reportFolder (($title -replace '[^A-Za-z0-9_-]', '_') + '.log')
    try {
        & $command @argsList 2>&1 | Tee-Object -FilePath $log
        $code = $LASTEXITCODE
        if ($null -eq $code) { $code = 1 }
    } catch {
        $_ | Out-String | Out-File $log -Append
        $code = 1
    }
    $summary.Add([PSCustomObject]@{stage=$title; exit_code=$code; log=$log})
    if ($code -eq 0) { Write-Host "$title PASSED" -ForegroundColor Green }
    else { Write-Host "$title FAILED (see $log)" -ForegroundColor Yellow }
    return $code
}

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    Write-Host 'Flutter is not installed or not on PATH. Install Flutter SDK first.' -ForegroundColor Red
    exit 2
}
$pub = Stage '00_flutter_version' 'flutter' @('--version')
$pub = Stage '01_pub_get' 'flutter' @('pub','get')
if ($pub -eq 0) {
    Stage '02_analyze' 'flutter' @('analyze','--no-pub') | Out-Null
    Stage '03_unit_widget_tests' 'flutter' @('test','--no-pub','--reporter','expanded') | Out-Null
    Stage '04_build_debug_apk' 'flutter' @('build','apk','--debug','--no-pub') | Out-Null
}
if ($RunOnDevice) {
    Write-Host 'The next step launches an interactive session; use your TEST accounts only.'
    Stage '05_interactive_device_run' 'flutter' @('run','--debug') | Out-Null
}
$summary | ConvertTo-Json -Depth 4 | Out-File (Join-Path $reportFolder 'summary.json') -Encoding UTF8
$summary | Export-Csv (Join-Path $reportFolder 'summary.csv') -NoTypeInformation -Encoding UTF8
Write-Host "`nQA reports saved in: $reportFolder" -ForegroundColor Cyan
Write-Host 'A successful build is NOT proof that real Stripe / FCM / Pusher integrations work.' -ForegroundColor Yellow
if (($summary | Where-Object { $_.exit_code -ne 0 }).Count -gt 0) { exit 1 }

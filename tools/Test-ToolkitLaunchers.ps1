# Component : tools/Test-ToolkitLaunchers.ps1
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Windows (runs cmd.exe)
# Purpose   : Windows-side PR check for toolkit repos. Never runs a tool's payload
#             unless toolkit.json lists it under "smokeRun".
#             1. Every launcher answers /? with exit code 0 and a usage line.
#             2. Every embedded payload (after #===PS1_START===) parses without
#                errors in the PowerShell that runs this script.
#             3. Every tracked .ps1 / .psm1 file parses without errors.
#             4. Optional smokeRun entries run with their args and must return
#                the expected exit code.
# Usage     : powershell -NoProfile -File tools\Test-ToolkitLaunchers.ps1 [-RepoRoot <path>]
#             pwsh       -NoProfile -File tools\Test-ToolkitLaunchers.ps1 [-RepoRoot <path>]
param(
    [string]$RepoRoot = (Split-Path -Parent $PSScriptRoot)
)
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$script:Failures = 0
function Write-Fail([string]$Message) { $script:Failures++; Write-Host ('[FAIL] ' + $Message) -ForegroundColor Red }
function Write-Pass([string]$Message) { Write-Host ('[ OK ] ' + $Message) -ForegroundColor Green }

function Test-ParseText([string]$Label, [string]$Text) {
    $tokens = $null
    $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($Text, [ref]$tokens, [ref]$errors)
    if ($errors -and $errors.Count -gt 0) {
        foreach ($e in $errors) {
            Write-Fail ($Label + ': parse error at line ' + $e.Extent.StartLineNumber + ': ' + $e.Message)
        }
        return $false
    }
    return $true
}

$cfgPath = Join-Path $RepoRoot 'toolkit.json'
if (-not (Test-Path -LiteralPath $cfgPath)) { Write-Fail 'toolkit.json not found'; exit 1 }
$cfg = Get-Content -LiteralPath $cfgPath -Raw | ConvertFrom-Json
$engine = 'PowerShell ' + $PSVersionTable.PSVersion.ToString()
Write-Host ('Running launcher checks with ' + $engine)

$cmdExe = Join-Path ([Environment]::SystemDirectory) 'cmd.exe'
$marker = '#===PS1_START==='

foreach ($rel in @($cfg.launcherFiles)) {
    $full = Join-Path $RepoRoot ($rel -replace '/', '\')
    if (-not (Test-Path -LiteralPath $full)) { Write-Fail ($rel + ': not found'); continue }

    # 1. /? help: must exit 0 without elevating, prompting or running the payload
    $out = & $cmdExe /d /c ('"' + $full + '" /?') 2>&1 | Out-String
    $code = $LASTEXITCODE
    if ($code -ne 0) { Write-Fail ($rel + ': /? exited with ' + $code) }
    elseif ($out -notmatch 'Usage:') { Write-Fail ($rel + ': /? printed no usage line') }
    else { Write-Pass ($rel + ': /? help') }

    # 2. Embedded payload parses
    $lines = [System.IO.File]::ReadAllLines($full, [System.Text.Encoding]::ASCII)
    $idx = [Array]::IndexOf($lines, $marker)
    if ($idx -lt 0) { Write-Fail ($rel + ': payload marker not found'); continue }
    $payload = ($lines[($idx + 1)..($lines.Length - 1)] -join [Environment]::NewLine)
    if (Test-ParseText ($rel + ' payload') $payload) { Write-Pass ($rel + ': payload parses') }
}

# 3. Standalone PowerShell files
$ps1 = @()
try {
    Push-Location -LiteralPath $RepoRoot
    $ps1 = @(& git ls-files '*.ps1' '*.psm1' 2>$null)
} finally { Pop-Location }
$ignore = @('node_modules/', 'dist/')
if ($cfg.PSObject.Properties['ignore']) { $ignore = @($cfg.ignore) }
$parsed = 0
foreach ($rel in $ps1) {
    if ([string]::IsNullOrWhiteSpace($rel)) { continue }
    $skip = $false
    foreach ($pre in $ignore) { if ($rel.StartsWith($pre)) { $skip = $true } }
    if ($skip) { continue }
    $text = [System.IO.File]::ReadAllText((Join-Path $RepoRoot ($rel -replace '/', '\')))
    if (Test-ParseText $rel $text) { $parsed++ }
}
Write-Pass ($parsed.ToString() + ' .ps1 files parse')

# 4. Optional smoke runs (only for payloads that are safe to execute on a CI runner)
if ($cfg.PSObject.Properties['smokeRun']) {
    foreach ($run in @($cfg.smokeRun)) {
        $full = Join-Path $RepoRoot ($run.file -replace '/', '\')
        $argLine = [string]$run.args
        $out = & $cmdExe /d /c ('"' + $full + '" ' + $argLine) 2>&1 | Out-String
        $code = $LASTEXITCODE
        $want = [int]$run.expectExit
        if ($code -ne $want) {
            Write-Fail ($run.file + ' ' + $argLine + ': exit ' + $code + ', expected ' + $want)
            Write-Host $out
        } elseif ($run.PSObject.Properties['expectOutput'] -and $out -notmatch [string]$run.expectOutput) {
            Write-Fail ($run.file + ' ' + $argLine + ': output did not match ' + $run.expectOutput)
            Write-Host $out
        } else {
            Write-Pass ($run.file + ' ' + $argLine + ': exit ' + $code)
        }
    }
}

Write-Host ''
if ($script:Failures -gt 0) {
    Write-Host ('Test-ToolkitLaunchers: ' + $script:Failures + ' problem(s) with ' + $engine) -ForegroundColor Red
    exit 1
}
Write-Host ('Test-ToolkitLaunchers: all checks passed with ' + $engine) -ForegroundColor Green
exit 0

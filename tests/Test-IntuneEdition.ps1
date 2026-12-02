# Test-IntuneEdition.ps1 - tests for the Intune edition (BETA) of the Event Viewer script.
# Loads the Intune edition payload up to the MAIN ENTRYPOINT marker (functions only, nothing runs),
# then checks the hosting glue (components/EventViewer-Intune.ps1) with made-up Intune results.
# Runs on Windows PowerShell 5.1, PowerShell 7 on Windows and PowerShell 7 on Linux.
param(
    [string]$ScriptPath = (Join-Path (Split-Path -Parent $PSScriptRoot) 'Invoke-EventViewerDiagnostics-Intune.cmd')
)
$ErrorActionPreference = 'Stop'
$script:Failures = 0
function Assert-True([bool]$Condition, [string]$Message) {
    if ($Condition) { Write-Host ('[ OK ] ' + $Message) -ForegroundColor Green }
    else { $script:Failures++; Write-Host ('[FAIL] ' + $Message) -ForegroundColor Red }
}

$lines = [System.IO.File]::ReadAllLines($ScriptPath, [System.Text.Encoding]::ASCII)
$idx = [Array]::IndexOf($lines, '#===PS1_START===')
$code = ($lines[($idx + 1)..($lines.Length - 1)] -join [Environment]::NewLine)
$cut = $code.IndexOf('# MAIN ENTRYPOINT')
Assert-True ($idx -ge 0 -and $cut -gt 0) 'payload marker and MAIN ENTRYPOINT found'
. ([ScriptBlock]::Create($code.Substring(0, $cut)))
Set-StrictMode -Version 2.0

# 1. The guest modules are embedded and the glue sees them
Assert-True (Test-EvdIntuneHosted) 'Intune edition: Invoke-ImdChecks is embedded (hosted)'
foreach ($fn in 'Invoke-ImdChecks', 'Write-ImdOutputs', 'Format-ImdSummaryText', 'Format-ImdAiReport', 'Get-ToolkitDsregStatus', 'Invoke-EvdEventTriagePipeline') {
    Assert-True ($null -ne (Get-Command -Name $fn -CommandType Function -ErrorAction SilentlyContinue)) ('function ' + $fn + ' exists in the Intune edition')
}
Assert-True ($null -eq (Get-Command -Name 'Invoke-ImdMain' -CommandType Function -ErrorAction SilentlyContinue)) 'the guest standalone session (Invoke-ImdMain) is NOT embedded'

# 2. Options and step count
$env:EVD_SKIP_INTUNE = '0'; $env:EVD_INTUNE_SKIP_NETWORK = '0'
$o = Get-EvdIntuneOptions
Assert-True ((-not $o.Skip) -and $o.Hosted -and -not $o.SkipNetwork) 'default: the Intune audit is on, network tests on'
Assert-True ((Get-EvdIntuneStepCount -Options $o) -eq 10) 'the audit adds 10 numbered steps'
$env:EVD_INTUNE_SKIP_NETWORK = '1'
Assert-True ((Get-EvdIntuneStepCount -Options (Get-EvdIntuneOptions)) -eq 9) '/SkipIntuneNetwork: 9 steps'
$env:EVD_SKIP_INTUNE = '1'
$oSkip = Get-EvdIntuneOptions
Assert-True ($oSkip.Skip -and (Get-EvdIntuneStepCount -Options $oSkip) -eq 0 -and $null -eq (Invoke-EvdIntuneCollection -Options $oSkip)) '/SkipIntune: no steps, nothing collected'
Remove-Item -LiteralPath 'Env:EVD_SKIP_INTUNE', 'Env:EVD_INTUNE_SKIP_NETWORK' -ErrorAction SilentlyContinue
$collection = [System.IO.File]::ReadAllText((Join-Path (Split-Path -Parent $PSScriptRoot) 'modules/intune/IntuneMdm-Collection.ps1'))
$stepCalls = ([regex]::Matches($collection, "(?m)^\s+Step-ImdActivity ")).Count
Assert-True ($stepCalls -eq $script:EvdIntuneStepCount) ('EvdIntuneStepCount (' + $script:EvdIntuneStepCount + ') equals the Step-ImdActivity calls in the module (' + $stepCalls + ')')

# 3. Join cross-check
$jiHybrid = [PSCustomObject]@{ Dsreg = [PSCustomObject]@{ Parsed = $true; AzureAdJoined = $true; DomainJoined = $true; EnterpriseJoined = $false } }
$jiWork = [PSCustomObject]@{ Dsreg = [PSCustomObject]@{ Parsed = $true; AzureAdJoined = $false; DomainJoined = $false; EnterpriseJoined = $false } }
$runHybrid = [PSCustomObject]@{ Entra = [PSCustomObject]@{ JoinType = 'HybridJoined' } }
$runUnknown = [PSCustomObject]@{ Entra = [PSCustomObject]@{ JoinType = 'Unknown' } }
Assert-True ((Get-EvdIntuneJoinCrossCheck -JoinInfo $jiHybrid -Run $runHybrid) -like '*both reads say HybridJoined (agree)*') 'cross-check: both say HybridJoined'
Assert-True ((Get-EvdIntuneJoinCrossCheck -JoinInfo $jiWork -Run $runHybrid) -like '*DIFFERENT*Event Viewer read Workgroup*Intune audit read HybridJoined*') 'cross-check: a difference is reported'
Assert-True ((Get-EvdIntuneJoinCrossCheck -JoinInfo $jiWork -Run $runUnknown) -like '*not possible*') 'cross-check: Unknown is "not possible", not a mismatch'
Assert-True ((Get-EvdIntuneJoinCrossCheck -JoinInfo $null -Run $runHybrid) -like '*not possible*') 'cross-check: no Event Viewer join info is "not possible"'

# 4. SECTION 19 lines
$script:EvdIntune = $null
Assert-True ((@(Get-EvdIntuneReportLines) -join "`n") -match 'not collected in this run') 'SECTION 19 says "not collected" when the audit did not run'
$script:EvdIntune = [PSCustomObject]@{ Ran = $false; Result = 'Failed'; ExitCode = 1; Run = $null; Files = @() }
Assert-True ((@(Get-EvdIntuneReportLines) -join "`n") -match 'did not run.*not checked') 'SECTION 19 says "not checked" when the dependency check failed'
$script:EvdIntune = $null

# 5. Instruction rule
$rule = Get-EvdIntuneInstructionText
Assert-True ($rule -match '13\. INTUNE / MDM ENROLLMENT \(SECTION 19' -and $rule -match 'Never\s+suggest enrolling' -and $rule -match 'not checked') 'rule 13 is present and keeps the "never suggest enrolling" and "not checked" guidance'
Assert-True (@($rule.ToCharArray() | Where-Object { [int]$_ -gt 127 }).Count -eq 0) 'rule 13 is plain ASCII'

Write-Host ''
if ($script:Failures -gt 0) { Write-Host ('Test-IntuneEdition: ' + $script:Failures + ' failure(s) on PowerShell ' + $PSVersionTable.PSVersion) -ForegroundColor Red; exit 1 }
Write-Host ('Test-IntuneEdition: all tests passed on PowerShell ' + $PSVersionTable.PSVersion) -ForegroundColor Green
exit 0

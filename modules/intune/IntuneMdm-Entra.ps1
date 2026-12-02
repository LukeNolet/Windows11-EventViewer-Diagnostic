# ============================================================================
# Component : IntuneMdm-Entra
# Version   : 1.2.1
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Phase B: Microsoft Entra status (dsregcmd), device type and mode menus.
#             Embedded unchanged into the launcher by tools/sync-components.mjs.
# ============================================================================
# ===========================================================================
# Phase B - Microsoft Entra authentication (dsregcmd /status)
# ===========================================================================

# Kept for callers that only know the dsregcmd join type.
function Resolve-ImdDetectedDeviceType {
    param([string]$JoinType)
    if ($JoinType -eq 'DomainJoined' -or $JoinType -eq 'HybridJoined' -or $JoinType -eq 'OnPremDrsJoined') { return 'Domain' }
    return 'Intune'
}

# Start menu. Option 1 is auto-detect; 2 to 5 force a device type.
function Select-ImdDeviceType {
    param([string]$Requested, [string]$JoinType, [bool]$Interactive, $Detection = $null)
    if ($null -eq $Detection) {
        $p0 = 'EntraJoined'; if ((Resolve-ImdDetectedDeviceType -JoinType $JoinType) -eq 'Domain') { $p0 = 'Domain'; if ($JoinType -eq 'HybridJoined') { $p0 = 'Hybrid' } }
        $Detection = [PSCustomObject]@{ Profile = $p0; Description = $script:ToolkitJoinProfiles[$p0]; Reasons = @('dsregcmd join type ' + $JoinType) }
    }
    $det = [string]$Detection.Profile
    $req = $Requested
    if ($req -eq 'Intune') { $req = 'EntraJoined' }
    $mk = { param($p, $src) [PSCustomObject]@{ Profile = $p; Chosen = (Get-ToolkitJoinProfileFamily $p); Detected = (Get-ToolkitJoinProfileFamily $det); DetectedProfile = $det; Source = $src; Detection = $Detection } }
    if ($script:ToolkitJoinProfiles.Contains($req)) { return (& $mk $req 'Parameter') }
    if (-not $Interactive -or $req -eq 'Auto') { return (& $mk $det 'AutoDetected') }
    Write-Host ''
    Write-Host ('  Detected: ' + $Detection.Description) -ForegroundColor Cyan
    foreach ($r in @($Detection.Reasons)) { Write-Host ('    - ' + $r) -ForegroundColor DarkGray }
    Write-Host ''
    Write-Host '  [1] Auto-detect: run every diagnostic that fits what was detected (recommended)' -ForegroundColor White
    $i = 2
    $keys = @($script:ToolkitJoinProfiles.Keys)
    foreach ($k in $keys) { Write-Host ('  [' + $i + '] ' + $script:ToolkitJoinProfiles[$k]); $i++ }
    $pick = Read-ToolkitTimedChoice -Prompt '  Device type? [1-5] (default 1 in 30 s): ' -Choices '12345' -DefaultChoice '1' -TimeoutSeconds 30
    if ($pick -eq '1' -or [string]::IsNullOrEmpty([string]$pick)) { return (& $mk $det 'AutoDetected (menu)') }
    return (& $mk $keys[[int][string]$pick - 2] 'Menu')
}

function Select-ImdMode {
    param([string]$Requested, [bool]$Interactive)
    if (-not [string]::IsNullOrEmpty($Requested)) { return $Requested }
    if (-not $Interactive) { return 'Audit' }
    Write-Host ''
    Write-Host '  Diagnostic mode:' -ForegroundColor Cyan
    Write-Host '  [1] Audit  - read-only diagnostics, HTML report and AI report (recommended)' -ForegroundColor White
    Write-Host '  [2] Plan   - Audit plus a proposed remediation plan (still read-only)'
    Write-Host '  [3] Verify - check enrollment health and the success criteria after a repair'
    Write-Host '  [4] Export - Audit plus the Microsoft MDM diagnostic CAB, Intune Management Extension logs and a ZIP'
    Write-Host '  Repair runs only with -Mode Repair (or /Repair) and an -Allow* switch. Graph runs only with -Mode Graph.' -ForegroundColor DarkGray
    $p = Read-ToolkitTimedChoice -Prompt '  Mode? [1-4] (default 1 in 30 s): ' -Choices '1234' -DefaultChoice '1' -TimeoutSeconds 30
    switch ([string]$p) { '2' { return 'Plan' } '3' { return 'Verify' } '4' { return 'Export' } default { return 'Audit' } }
}

# ============================================================================
# Component : Toolkit-PendingReboot
# Version   : 1.1.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: core/Toolkit-SafeHelpers.ps1 1.1.0 (Test-ToolkitRegistryKey, so a
#             32-bit host sees the 64-bit servicing keys)
# Purpose   : One shared answer to "does Windows need a restart before we do
#             more servicing?".
#               Get-ToolkitPendingReboot [-IncludeFirmware]
#             RebootPending is $true only for signals that really mean the
#             servicing stack or Windows Update is waiting for a restart:
#               - CBS RebootPending / RebootInProgress / PackagesPending keys
#               - Windows Update Auto Update\RebootRequired key
#               - %SystemRoot%\WinSxS\pending.xml
#               - a pending computer rename
#               - (-IncludeFirmware) a firmware device reporting
#                 ConfigManagerErrorCode 14 (CM_PROB_NEED_RESTART)
#             PendingFileRenameOperations is reported separately and does NOT
#             set RebootPending: many installers and antivirus products leave
#             entries there permanently, so on its own it causes false alarms.
#             ActiveServicing lists servicing processes that are running now
#             (TiWorker, TrustedInstaller, dism, DismHost).
# Source    : Merged from Get-PendingRebootAndServicingState (Audit Mode),
#             Test-PendingRebootAndFirmwareGate (Secure Boot) and
#             Test-DiskAndReboot (System Repair Toolkit).
# ============================================================================
Set-StrictMode -Version 2.0

function Get-ToolkitPendingReboot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $false)]
        [switch]$IncludeFirmware
    )
    $reasons = New-Object System.Collections.Generic.List[string]
    $cbs = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing'
    foreach ($k in @('RebootPending', 'RebootInProgress', 'PackagesPending')) {
        if (Test-ToolkitRegistryKey -Path ($cbs + '\' + $k)) { $reasons.Add('Component Based Servicing: ' + $k) }
    }
    if (Test-ToolkitRegistryKey -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') {
        $reasons.Add('Windows Update: RebootRequired')
    }
    try {
        if (Test-Path -LiteralPath (Join-Path $env:SystemRoot 'WinSxS\pending.xml')) { $reasons.Add('WinSxS\pending.xml present') }
    } catch {}

    try {
        $active = (Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ActiveComputerName' -Name ComputerName -ErrorAction Stop).ComputerName
        $next   = (Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ComputerName' -Name ComputerName -ErrorAction Stop).ComputerName
        if (-not [string]::IsNullOrEmpty($next) -and $active -ne $next) { $reasons.Add('Computer rename pending (' + $active + ' -> ' + $next + ')') }
    } catch {}

    $firmwarePending = $false
    if ($IncludeFirmware) {
        try {
            foreach ($d in @(Get-CimInstance -ClassName Win32_PnPEntity -Filter "PNPClass='Firmware'" -OperationTimeoutSec 30 -ErrorAction Stop)) {
                $p = $d.PSObject.Properties['ConfigManagerErrorCode']
                if ($null -ne $p -and $null -ne $p.Value -and [int]$p.Value -eq 14) { $firmwarePending = $true }
            }
        } catch {}
        if ($firmwarePending) { $reasons.Add('Firmware device needs a restart (ConfigManagerErrorCode 14)') }
    }

    $pfroCount = 0
    try {
        $sm = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -ErrorAction Stop
        foreach ($name in @('PendingFileRenameOperations', 'PendingFileRenameOperations2')) {
            $p = $sm.PSObject.Properties[$name]
            if ($null -ne $p -and $null -ne $p.Value) {
                $pfroCount += @($p.Value | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }).Count
            }
        }
    } catch {}

    $activeServicing = New-Object System.Collections.Generic.List[string]
    foreach ($n in @('TiWorker', 'TrustedInstaller', 'dism', 'DismHost')) {
        if (@(Get-Process -Name $n -ErrorAction SilentlyContinue).Count -gt 0) { $activeServicing.Add($n) }
    }

    return [PSCustomObject]@{
        RebootPending          = ($reasons.Count -gt 0)
        Reasons                = [string[]]$reasons.ToArray()
        FirmwarePending        = $firmwarePending
        PendingFileRenameCount = $pfroCount
        ActiveServicing        = [string[]]$activeServicing.ToArray()
    }
}

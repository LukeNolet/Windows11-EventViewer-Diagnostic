# ============================================================================
# Component : Toolkit-ServiceState
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: BoundedCommand
# Purpose   : Read-only state of one Windows service.
#               Get-ToolkitServiceState - Exists, DisplayName, StartMode, State, exit
#                   codes, PathName, DependsOn, TriggerStart (sc qtriggerinfo) and an
#                   Assessment: Disabled, Running, StoppedButExpectedRunning,
#                   StoppedNormal (manual or trigger-start), Stopped or Missing.
#             A stopped manual or trigger-start service is normal.
# Source    : Windows11-Intune-MDM-Diagnostic 1.0.0, renamed with the Toolkit-
#             prefix. Written there first, moved here so later tools reuse it.
# ============================================================================
Set-StrictMode -Version 2.0

function Get-ToolkitServiceState {
    param([Parameter(Mandatory = $true)][string]$Name, [bool]$ExpectedRunning = $false)
    $row = [ordered]@{ Name = $Name; Exists = $false; DisplayName = ''; StartMode = ''; State = ''; ExitCode = $null; ServiceSpecificExitCode = $null
        PathName = ''; DependsOn = ''; TriggerStart = $null; ExpectedRunning = $ExpectedRunning; Assessment = '' }
    try {
        $svc = Get-CimInstance -ClassName Win32_Service -Filter ("Name='" + $Name + "'") -ErrorAction Stop
        if ($null -ne $svc) {
            $row.Exists = $true; $row.DisplayName = [string]$svc.DisplayName; $row.StartMode = [string]$svc.StartMode
            $row.State = [string]$svc.State; $row.ExitCode = $svc.ExitCode; $row.ServiceSpecificExitCode = $svc.ServiceSpecificExitCode
            $row.PathName = [string]$svc.PathName
        }
    } catch {}
    if ($row.Exists) {
        try { $row.DependsOn = (@((Get-Service -Name $Name -ErrorAction Stop).ServicesDependedOn | ForEach-Object { $_.Name }) -join ', ') } catch {}
        $tr = Invoke-ToolkitBoundedCommand -FilePath 'sc.exe' -Arguments @('qtriggerinfo', $Name) -TimeoutSeconds 15
        if ($tr.ExitCode -eq 0) { $row.TriggerStart = ((@($tr.Output) -join ' ') -match '(?i)START SERVICE') }
        if ($row.StartMode -eq 'Disabled') { $row.Assessment = 'Disabled' }
        elseif ($row.State -eq 'Running') { $row.Assessment = 'Running' }
        elseif ($row.ExpectedRunning) { $row.Assessment = 'StoppedButExpectedRunning' }
        elseif ($row.TriggerStart -eq $true -or $row.StartMode -eq 'Manual') { $row.Assessment = 'StoppedNormal (manual or trigger-start)' }
        else { $row.Assessment = 'Stopped' }
    } else { $row.Assessment = 'Missing' }
    return [PSCustomObject]$row
}

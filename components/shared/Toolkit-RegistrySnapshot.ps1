# ============================================================================
# Component : Toolkit-RegistrySnapshot
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: RegistryTree
# Purpose   : Flatten a registry tree into rows (KeyPath, ValueName, ValueData).
#               Get-ToolkitRegistrySnapshot - Present, Rows, DeniedKeys (keys the
#                   session could not open are counted, not hidden). Depth and key
#                   limits keep large trees bounded.
# Source    : Windows11-Intune-MDM-Diagnostic 1.1.0, renamed with the Toolkit-
#             prefix so the Event Viewer tool or an all-in-one script can
#             include it unchanged.
# ============================================================================
Set-StrictMode -Version 2.0

# Collect the values of a registry tree as flat rows. Denied keys are counted.
function Get-ToolkitRegistrySnapshot {
    param([Parameter(Mandatory = $true)][string]$Path, [int]$MaxDepth = 3, [int]$MaxKeys = 400)
    $rows = New-Object System.Collections.Generic.List[object]
    $denied = 0
    $present = $false
    foreach ($k in @(Get-ToolkitRegistryTree -Path $Path -MaxDepth $MaxDepth -MaxKeys $MaxKeys)) {
        if ($k.Status -eq 'AccessDenied') { $denied++; continue }
        if ($k.Status -eq 'Present' -or $k.Status -eq 'Empty') { $present = $true }
        foreach ($n in @($k.Values.Keys)) { $rows.Add([PSCustomObject]@{ KeyPath = $k.Path; ValueName = $n; ValueData = [string]$k.Values[$n] }) }
    }
    return [PSCustomObject]@{ Path = $Path; Present = $present; Rows = @($rows.ToArray()); DeniedKeys = $denied }
}

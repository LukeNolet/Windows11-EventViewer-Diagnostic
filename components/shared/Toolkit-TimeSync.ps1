# ============================================================================
# Component : Toolkit-TimeSync
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: BoundedCommand
# Purpose   : Clock and time source (read-only w32tm /query /status).
#               Get-ToolkitTimeSync - LocalTime, UtcTime, Source, LastSync, Status, Raw
#             Never runs w32tm /resync or changes the time configuration.
# Source    : Windows11-Intune-MDM-Diagnostic 1.0.0, renamed with the Toolkit-
#             prefix. Written there first, moved here so later tools reuse it.
# ============================================================================
Set-StrictMode -Version 2.0

# ===========================================================================
# Phase A - System inventory
# ===========================================================================
function Get-ToolkitTimeSync {
    $t = [ordered]@{ LocalTime = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss zzz'); UtcTime = [DateTime]::UtcNow.ToString('yyyy-MM-dd HH:mm:ss'); Source = ''; LastSync = ''; Status = 'Unknown'; Raw = @() }
    $r = Invoke-ToolkitBoundedCommand -FilePath 'w32tm.exe' -Arguments @('/query', '/status') -TimeoutSeconds 20
    $t.Raw = @($r.Output)
    if ($r.ExitCode -eq 0) {
        foreach ($l in $r.Output) {
            if ($l -match '^\s*Source\s*:\s*(.+)$') { $t.Source = $Matches[1].Trim() }
            if ($l -match '^\s*Last Successful Sync Time\s*:\s*(.+)$') { $t.LastSync = $Matches[1].Trim() }
        }
        $t.Status = 'Queried'
    } else {
        $t.Status = 'QueryFailed'
        if ($r.ErrorText) { $t.Raw = @($t.Raw) + @($r.ErrorText) }
    }
    return [PSCustomObject]$t
}

# ============================================================================
# Component : Toolkit-EventRecency
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: nothing
# Purpose   : Current or historical? Recency labels for log findings.
#               Get-ToolkitRecencyStatus  - ONGOING / RECENT (last 2 days), QUIET
#                                           (2-7 days), HISTORICAL (older)
#               Test-ToolkitCurrentStatus - ONGOING, RECENT or NEW
#               Get-ToolkitEventSignatures - group event rows by provider + ID (an ID
#                   is only unique per provider) with count, first / last seen, active
#                   days, status (NEW when written during this run), error codes and
#                   faulting modules
#               Get-ToolkitEventChannelList - which of the wanted channels exist
#             Same thresholds as the Event Viewer tool, so every report reads alike.
# Source    : Windows11-Intune-MDM-Diagnostic 1.0.0, renamed with the Toolkit-
#             prefix. Written there first, moved here so later tools reuse it.
# ============================================================================
Set-StrictMode -Version 2.0

# --- Recency (same thresholds as the Event Viewer tool) ------------------------
function Get-ToolkitRecencyStatus {
    param(
        [Parameter(Mandatory = $false)]$LastSeen,
        [Parameter(Mandatory = $false)][int]$Count = 1,
        [Parameter(Mandatory = $false)][int]$ActiveDays = 1,
        [Parameter(Mandatory = $false)][datetime]$Now = (Get-Date)
    )
    if ($null -eq $LastSeen) { return 'UNKNOWN' }
    $age = ($Now - [datetime]$LastSeen).TotalDays
    if ($age -le 2) {
        if ($ActiveDays -ge 2 -or $Count -ge 3) { return 'ONGOING' }
        return 'RECENT'
    }
    if ($age -le 7) { return 'QUIET' }
    return 'HISTORICAL'
}

function Test-ToolkitCurrentStatus {
    param([string]$Status)
    return ($Status -eq 'ONGOING' -or $Status -eq 'RECENT' -or $Status -eq 'NEW')
}

# Groups events by provider + ID (an event ID is only unique per provider) and
# labels each group ONGOING / RECENT / QUIET / HISTORICAL, plus NEW when the
# newest entry was written during this run.
function Get-ToolkitEventSignatures {
    param([AllowEmptyCollection()]$Rows, [datetime]$Now = (Get-Date))
    $groups = @{}
    foreach ($r in @($Rows)) {
        $k = $r.Provider + '|' + $r.Id
        if (-not $groups.ContainsKey($k)) { $groups[$k] = New-Object System.Collections.Generic.List[object] }
        $groups[$k].Add($r)
    }
    $sigs = New-Object System.Collections.Generic.List[object]
    foreach ($k in $groups.Keys) {
        $g = @($groups[$k].ToArray() | Sort-Object TimeValue -Descending)
        $last = $g[0].TimeValue; $first = $g[-1].TimeValue
        $days = @($g | ForEach-Object { ([datetime]$_.TimeValue).Date } | Select-Object -Unique).Count
        $status = Get-ToolkitRecencyStatus -LastSeen $last -Count $g.Count -ActiveDays $days -Now $Now
        $newCount = @($g | Where-Object { $_.NewThisRun }).Count
        if ($newCount -gt 0) { $status = 'NEW' }
        $hrs = New-Object System.Collections.Generic.List[string]
        foreach ($x in $g) { foreach ($h in ([string]$x.HResults).Split(' ')) { if ($h -and -not $hrs.Contains($h)) { $hrs.Add($h) } } }
        $modules = @($g | Where-Object { $_.FaultingModule } | ForEach-Object { $_.FaultingModule } | Select-Object -Unique)
        $sigs.Add([PSCustomObject]@{
            Provider = $g[0].Provider; Id = $g[0].Id; LogName = $g[0].LogName; Meaning = $g[0].Meaning; Count = $g.Count; NewThisRun = $newCount
            FirstSeen = $(if ($null -ne $first) { ([datetime]$first).ToString('yyyy-MM-dd HH:mm:ss') } else { '' }); LastSeen = $(if ($null -ne $last) { ([datetime]$last).ToString('yyyy-MM-dd HH:mm:ss') } else { '' }); LastSeenValue = $last; ActiveDays = $days; Status = $status
            HResults = @($hrs.ToArray()); FaultingModules = $modules; Sample = $g[0].Message
        })
    }
    return @($sigs.ToArray() | Sort-Object LastSeenValue -Descending)
}

function Get-ToolkitEventChannelList {
    param([string[]]$Patterns = @(), [string[]]$Wanted = @())
    $present = New-Object System.Collections.Generic.List[object]
    $names = @{}
    foreach ($pat in @($Patterns)) {
        try {
            foreach ($l in @(Get-WinEvent -ListLog $pat -ErrorAction Stop)) {
                if (-not $names.ContainsKey($l.LogName)) { $names[$l.LogName] = $true; $present.Add([PSCustomObject]@{ LogName = $l.LogName; Enabled = [bool]$l.IsEnabled; RecordCount = $l.RecordCount }) }
            }
        } catch {}
    }
    $missing = @($Wanted | Where-Object { -not $names.ContainsKey($_) })
    return [PSCustomObject]@{ Present = @($present.ToArray()); Missing = $missing }
}

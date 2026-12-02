# ============================================================================
# Component : EventViewer-Changes
# Version   : 2.14.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Update, driver and program change list and the changed-since-it-stopped correlation.
#             Embedded unchanged into both launchers by tools/sync-components.mjs.
# ============================================================================
# ============================================================================
# MODULE 5: UPDATE & CHANGE TIMELINE (FEATURE, QUALITY AND DRIVER UPDATES)
# ============================================================================
# Many "it broke after an update" problems (for example Task Manager showing the base
# CPU clock after a feature update) leave no error in the event log at all. The timeline
# below gives the technician and the AI report one dated list of everything Windows
# changed, so a symptom's start date can be matched to the update installed just before.
# The timeline itself is the shared component Toolkit-UpdateHistory (Get-ToolkitUpdateTimeline,
# embedded above; it started here and moved to Powershell-sub-components- in 1.3.0). Its header
# lists every read-only source it uses. This module only correlates it with the event triage.

# ============================================================================
# MODULE 5A: CHANGE LIST (UPDATES, DRIVERS, PROGRAMS) AND "CHANGED SINCE IT STOPPED"
# ============================================================================
# Get-EvdChangeList : one dated list of the changes this PC recorded: Windows
#                     versions, successful updates (not MSRT / Edge / Other),
#                     successful driver installs and, with -Programs, programs
#                     whose Uninstall-key InstallDate is known (install or last
#                     update, when the installer records it; date only).
#                     -SkipDefender leaves out the daily Defender definitions.
function Get-EvdChangeList {
    param(
        [Parameter(Mandatory = $false)]
        $Timeline = $null,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [object[]]$Programs = @(),
        [switch]$SkipDefender
    )
    $changes = [System.Collections.Generic.List[object]]::new()
    if ($null -ne $Timeline) {
        foreach ($f in @(Get-ToolkitSafeProperty -InputObject $Timeline -PropertyName 'FeatureHistory' -DefaultValue @())) {
            if ($null -eq $f -or $null -eq $f.Date -or $f.Kind -eq 'OriginalInstall') { continue }
            $changes.Add([PSCustomObject]@{ Date = [datetime]$f.Date; DateOnly = $false; Kind = $f.Kind; Name = ''; Label = ('Windows ' + $f.ToVersion + ' (build ' + $f.ToBuild + ')' + $(if ($f.FromVersion) { ' from ' + $f.FromVersion } else { '' })) })
        }
        foreach ($u in @(Get-ToolkitSafeProperty -InputObject $Timeline -PropertyName 'Updates' -DefaultValue @())) {
            if ($null -eq $u -or $null -eq $u.Date) { continue }
            if ($u.Kind -in @('MSRT', 'Edge', 'Other') -or $u.Result -in @('Failed', 'Aborted', 'NotStarted', 'InProgress')) { continue }
            if ($SkipDefender -and $u.Kind -eq 'Defender') { continue }
            $lbl = $(if ($u.KB) { $u.KB + ' ' } else { '' }) + $u.Kind + $(if ($u.Operation -eq 'Uninstall') { ' (uninstalled)' } else { '' })
            if ($u.Source -eq 'WindowsUpdate') { $lbl = $u.Title }
            $changes.Add([PSCustomObject]@{ Date = [datetime]$u.Date; DateOnly = $false; Kind = $u.Kind; Name = ''; Label = $lbl })
        }
        foreach ($d in @(Get-ToolkitSafeProperty -InputObject $Timeline -PropertyName 'Drivers' -DefaultValue @())) {
            if ($null -eq $d -or $null -eq $d.Date -or -not $d.Succeeded) { continue }
            $changes.Add([PSCustomObject]@{ Date = [datetime]$d.Date; DateOnly = $false; Kind = 'DriverInstall'; Name = [string]$d.Device; Label = ('Driver ' + $d.Driver + $(if ($d.Version) { ' ' + $d.Version } else { '' }) + $(if ($d.Provider) { ' (' + $d.Provider + ')' } else { '' })) })
        }
    }
    foreach ($pr in @($Programs)) {
        if ($null -eq $pr) { continue }
        $pd = [datetime]::MinValue
        if (-not [datetime]::TryParseExact(([string]$pr.InstallDate).Trim(), 'yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$pd)) { continue }
        $changes.Add([PSCustomObject]@{ Date = $pd; DateOnly = $true; Kind = 'Program'; Name = [string]$pr.Name; Label = ('Program ' + $pr.Name + $(if ($pr.Version) { ' ' + $pr.Version } else { '' }) + ' installed or updated') })
    }
    return @($changes.ToArray() | Sort-Object -Property Date)
}

# Get-EvdChangesAfter: the changes recorded after a signature was last seen (a
# date-only program change counts from the same day). A program whose name word
# (4+ letters, not a vendor or generic word) appears in the event text is marked
# NamedInEvent, the strongest hint that the change fixed it. Time order is still
# only a lead, not proof.
function Get-EvdChangesAfter {
    param(
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [object[]]$Changes = @(),
        [Parameter(Mandatory = $true)]
        [datetime]$LastSeen,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [string[]]$EventText = @(),
        [Parameter(Mandatory = $false)]
        [int]$MaxShown = 4
    )
    $stop = @('microsoft', 'windows', 'update', 'updates', 'driver', 'drivers', 'runtime', 'redistributable', 'service', 'services', 'system', 'software', 'corporation', 'tools', 'tool', 'package', 'edition', 'version', 'intel', 'nvidia', 'realtek', 'program', 'application', 'components', 'framework', 'library', 'support', 'client', 'helper')
    $text = (@($EventText) -join ' ').ToLowerInvariant()
    $after = [System.Collections.Generic.List[object]]::new()
    foreach ($c in @($Changes)) {
        if ($null -eq $c) { continue }
        $isAfter = $(if ($c.DateOnly) { ([datetime]$c.Date).Date -ge $LastSeen.Date } else { [datetime]$c.Date -gt $LastSeen })
        if (-not $isAfter) { continue }
        $named = $false
        if ($c.Kind -eq 'Program' -and $text.Length -gt 0) {
            foreach ($w in @(([string]$c.Name).ToLowerInvariant() -split '[^a-z0-9]+')) {
                if ($w.Length -ge 4 -and $w -notmatch '^\d+$' -and $stop -notcontains $w -and $text -match ('\b' + [regex]::Escape($w))) { $named = $true; break }
            }
        }
        $after.Add([PSCustomObject]@{ Change = $c; NamedInEvent = $named; DaysAfter = [math]::Round([math]::Max([double]0, [double]([datetime]$c.Date - $LastSeen).TotalDays), 1) })
    }
    # Named matches first, then the changes closest to when it stopped
    [object[]]$shown = @($after | Sort-Object -Property @{ Expression = 'NamedInEvent'; Descending = $true }, @{ Expression = 'DaysAfter'; Descending = $false } | Select-Object -First $MaxShown)
    $parts = @($shown | ForEach-Object {
        ([datetime]$_.Change.Date).ToString('yyyy-MM-dd') + ' ' + $_.Change.Label + ' (+' + $_.DaysAfter + 'd)' + $(if ($_.NamedInEvent) { ' [named in event text]' } else { '' })
    })
    $total = Get-ToolkitItemCount $after
    $label = $(if ($total -eq 0) { 'AfterLastSeen  : no update, driver or program change recorded since it stopped' }
               else { 'AfterLastSeen  : ' + $total + ' change(s) since it stopped: ' + ($parts -join '; ') + $(if ($total -gt $MaxShown) { '; +' + ($total - $MaxShown) + ' more in SECTION 11 / 15' } else { '' }) })
    return [PSCustomObject]@{
        Count      = $total
        NamedCount = Get-ToolkitItemCount @($after | Where-Object { $_.NamedInEvent })
        Items      = @($after.ToArray())
        Label      = $label
    }
}

function Get-EvdChangeCorrelation {
    # Pairs each problem signature that STARTED inside the lookback window with the
    # updates / driver installs made in the 72 hours before its first occurrence, and
    # compares the daily error rate before and after each recent update. This is a
    # time-proximity hint for the technician, not proof of cause.
    param(
        [Parameter(Mandatory = $false)]
        [object[]]$Events = @(),
        [Parameter(Mandatory = $true)]
        $Timeline,
        [Parameter(Mandatory = $true)]
        [datetime]$Since
    )
    [object[]]$changes = @(Get-EvdChangeList -Timeline $Timeline)

    # Parse event times once
    $parsed = [System.Collections.Generic.List[object]]::new()
    foreach ($ev in @($Events)) {
        if ($null -eq $ev) { continue }
        $dt = [datetime]::MinValue
        if (-not [datetime]::TryParseExact([string]$ev.TimeCreated, 'yyyy-MM-dd HH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$dt)) { continue }
        $parsed.Add([PSCustomObject]@{ Time = $dt; Ev = $ev })
    }
    $windowStart = $Since
    if ($script:CurrentAllTime -or $windowStart -eq [datetime]::MinValue) {
        $windowStart = $(if ((Get-ToolkitItemCount $parsed) -gt 0) { [datetime](@($parsed | Sort-Object -Property Time)[0].Time) } else { (Get-Date) })
    }

    $onsets = [System.Collections.Generic.List[object]]::new()
    foreach ($grp in @($parsed | Group-Object -Property { [string]$_.Ev.LogName + '|' + [string]$_.Ev.ProviderName + '|' + [string]$_.Ev.EventId })) {
        [object[]]$items = @($grp.Group | Sort-Object -Property Time)
        $first = $items[0]
        $score = [int](($items | ForEach-Object { [int]$_.Ev.ImportanceScore } | Measure-Object -Maximum).Maximum)
        if ($score -lt 3) { continue }
        $startedInWindow = (($first.Time - $windowStart).TotalHours -ge 24)
        # Start from an empty array: @($null) would count as one "nearby change"
        [object[]]$nearest = @()
        if ($startedInWindow) {
            $nearest = @($changes | Where-Object { $_.Date -le $first.Time -and ($first.Time - $_.Date).TotalHours -le 72 } | Sort-Object -Property Date -Descending | Select-Object -First 3)
        }
        $onsets.Add([PSCustomObject]@{
            Signature       = ([string]$first.Ev.LogName + ' | ' + [string]$first.Ev.ProviderName + ' | ID ' + [string]$first.Ev.EventId)
            Rating          = [string]$first.Ev.ImportanceRating
            Score           = $score
            Count           = (Get-ToolkitItemCount $items)
            FirstSeen       = $first.Time
            StartedInWindow = $startedInWindow
            NearbyChanges   = $nearest
        })
    }
    [object[]]$linked = @($onsets | Where-Object { (Get-ToolkitItemCount $_.NearbyChanges) -gt 0 } | Sort-Object -Property @{ Expression = 'Score'; Descending = $true }, @{ Expression = 'Count'; Descending = $true })

    # Before / after daily Critical+Error rates around each change inside the window (at least 1 day each side)
    $now = Get-Date
    $rates = [System.Collections.Generic.List[object]]::new()
    [object[]]$errTimes = @($parsed | Where-Object { [string]$_.Ev.Level -in @('Critical', 'Error') } | ForEach-Object { $_.Time })
    foreach ($c in @($changes | Where-Object { $_.Kind -in @('FeatureUpdate', 'Quality', 'QualityPreview', 'InPlaceRepairOrReinstall') } | Sort-Object -Property Date -Descending | Select-Object -First 6)) {
        $beforeDays = ($c.Date - $windowStart).TotalDays
        $afterDays = ($now - $c.Date).TotalDays
        if ($beforeDays -lt 1 -or $afterDays -lt 1) { continue }
        $nb = @($errTimes | Where-Object { $_ -ge $windowStart -and $_ -lt $c.Date }).Count
        $na = @($errTimes | Where-Object { $_ -ge $c.Date }).Count
        $rates.Add([PSCustomObject]@{
            Change       = $c.Label
            Date         = $c.Date
            BeforePerDay = [math]::Round($nb / $beforeDays, 1)
            AfterPerDay  = [math]::Round($na / $afterDays, 1)
            BeforeDays   = [math]::Round($beforeDays, 1)
            AfterDays    = [math]::Round($afterDays, 1)
        })
    }

    return [PSCustomObject]@{
        Linked      = $linked
        Onsets      = @($onsets.ToArray())
        Rates       = @($rates.ToArray())
        WindowStart = $windowStart
    }
}

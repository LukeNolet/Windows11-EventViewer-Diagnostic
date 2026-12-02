# ============================================================================
# Component : EventViewer-Recency
# Version   : 2.13.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Recency labels for the AI report (current versus historical evidence).
#             Embedded unchanged into both launchers by tools/sync-components.mjs.
# ============================================================================
# ============================================================================
# MODULE 7B: RECENCY LABELS FOR THE AI REPORT (CURRENT VS HISTORICAL EVIDENCE)
# ============================================================================
# Get-EvdRecency    : turns the timestamps of one event signature (or of the dated
#                     lines of a log tail) into a status the analysing AI can act on.
#                     Old or one-off entries are labelled as history, so the AI does
#                     not recommend repairs (SFC, DISM, CHKDSK, resets) for problems
#                     that have already stopped.
# Status values     : ONGOING    seen in the last 2 days and on 2+ days or 3+ times
#                     RECENT     seen in the last 2 days, a single burst so far
#                     QUIET      last seen 2-7 days ago
#                     HISTORICAL last seen more than 7 days ago
#                     UNKNOWN    no parsable timestamp
# Pattern values    : one-off (1 event) | single day (N events on 1 day) |
#                     recurring on N days
# SinceLastBoot     : events after the last boot (-1 when the boot time is unknown).
#                     With Fast Startup on, only Restart resets the boot time.
function Get-EvdRecency {
    param(
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [object[]]$Times = @(),
        [Parameter(Mandatory = $false)]
        [datetime]$Now = (Get-Date),
        [Parameter(Mandatory = $false)]
        $LastBoot = $null
    )
    [object[]]$dts = @()
    foreach ($t in @($Times)) {
        if ($null -eq $t) { continue }
        if ($t -is [datetime]) { $dts += $t; continue }
        $p = [datetime]::MinValue
        if ([datetime]::TryParseExact(([string]$t).Trim(), 'yyyy-MM-dd HH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$p)) { $dts += $p }
    }
    $count = Get-ToolkitItemCount $dts
    if ($count -eq 0) {
        return [PSCustomObject]@{ Status = 'UNKNOWN'; Pattern = 'unknown'; Count = 0; ActiveDays = 0; DaysSinceLast = -1; LastSeen = $null; FirstSeen = $null; SinceLastBoot = -1; Label = 'Recency: Status=UNKNOWN (no parsable timestamps)' }
    }
    [object[]]$sorted = @($dts | Sort-Object)
    $first = [datetime]$sorted[0]
    $last = [datetime]$sorted[$count - 1]
    $activeDays = Get-ToolkitItemCount @($sorted | ForEach-Object { ([datetime]$_).ToString('yyyy-MM-dd') } | Select-Object -Unique)
    $daysSince = [math]::Round([math]::Max([double]0, [double]($Now - $last).TotalDays), 1)
    $bootDt = $null
    if ($null -ne $LastBoot) {
        if ($LastBoot -is [datetime]) { $bootDt = $LastBoot }
        else {
            $bp = [datetime]::MinValue
            if ([datetime]::TryParse([string]$LastBoot, [ref]$bp)) { $bootDt = $bp }
        }
    }
    $sinceBoot = $(if ($null -ne $bootDt) { Get-ToolkitItemCount @($sorted | Where-Object { [datetime]$_ -ge $bootDt }) } else { -1 })
    $status = $(if ($daysSince -le 2) { if ($activeDays -ge 2 -or $count -ge 3) { 'ONGOING' } else { 'RECENT' } }
                elseif ($daysSince -le 7) { 'QUIET' } else { 'HISTORICAL' })
    $pattern = $(if ($count -eq 1) { 'one-off' } elseif ($activeDays -eq 1) { 'single day' } else { 'recurring on ' + $activeDays + ' days' })
    $label = 'Recency: Status=' + $status + ' | LastSeen=' + $last.ToString('yyyy-MM-dd HH:mm') + ' (' + $daysSince + 'd ago) | Pattern=' + $pattern +
             ' | ActiveDays=' + $activeDays + ' | SinceLastBoot=' + $(if ($sinceBoot -ge 0) { [string]$sinceBoot } else { 'unknown' })
    return [PSCustomObject]@{
        Status        = $status
        Pattern       = $pattern
        Count         = $count
        ActiveDays    = $activeDays
        DaysSinceLast = $daysSince
        LastSeen      = $last
        FirstSeen     = $first
        SinceLastBoot = $sinceBoot
        Label         = $label
    }
}

# Get-EvdLogLineTimes: the leading "yyyy-MM-dd HH:mm:ss" of CBS.log / dism.log lines
# (both logs start every line with that stamp). Lines without one are skipped.
function Get-EvdLogLineTimes {
    param(
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [string[]]$Lines = @()
    )
    $out = [System.Collections.Generic.List[object]]::new()
    foreach ($ln in @($Lines)) {
        if ([string]::IsNullOrEmpty($ln)) { continue }
        $m = [regex]::Match($ln, '^\s*(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})')
        if (-not $m.Success) { continue }
        $p = [datetime]::MinValue
        if ([datetime]::TryParseExact($m.Groups[1].Value, 'yyyy-MM-dd HH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$p)) { $out.Add($p) }
    }
    return @($out.ToArray())
}

# Get-EvdAreaRecency: recency of one scorecard area (for example every Crash/Power row)
# from the triaged events of the given categories (and event IDs), plus extra times such
# as crash dump dates. The scorecard uses it so an area whose newest evidence is more
# than 7 days old is shown as history ([INFO] + [PAST] suspect), not as a current fault.
function Get-EvdAreaRecency {
    param(
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [object[]]$Events = @(),
        [Parameter(Mandatory = $true)]
        [string[]]$Categories,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [int[]]$EventIds = @(),
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [object[]]$ExtraTimes = @(),
        [Parameter(Mandatory = $false)]
        [datetime]$Now = (Get-Date),
        [Parameter(Mandatory = $false)]
        $LastBoot = $null
    )
    $times = [System.Collections.Generic.List[object]]::new()
    foreach ($ev in @($Events)) {
        if ($null -eq $ev) { continue }
        if ([string](Get-ToolkitSafeProperty -InputObject $ev -PropertyName 'Category' -DefaultValue '') -notin $Categories) { continue }
        if ((Get-ToolkitItemCount $EventIds) -gt 0) {
            $eid = 0
            [void][int]::TryParse([string](Get-ToolkitSafeProperty -InputObject $ev -PropertyName 'EventId' -DefaultValue ''), [ref]$eid)
            if ($eid -notin $EventIds) { continue }
        }
        $times.Add([string](Get-ToolkitSafeProperty -InputObject $ev -PropertyName 'TimeCreated' -DefaultValue ''))
    }
    foreach ($x in @($ExtraTimes)) { if ($null -ne $x) { $times.Add($x) } }
    return (Get-EvdRecency -Times @($times.ToArray()) -Now $Now -LastBoot $LastBoot)
}

# Format-EvdAreaRecency: " | newest 2026-11-30 14:10 (1.2d ago, ONGOING)" for a scorecard line
function Format-EvdAreaRecency {
    param($Recency)
    if ($null -eq $Recency -or [string]$Recency.Status -eq 'UNKNOWN' -or $null -eq $Recency.LastSeen) { return '' }
    return (' | newest ' + ([datetime]$Recency.LastSeen).ToString('yyyy-MM-dd HH:mm') + ' (' + $Recency.DaysSinceLast + 'd ago, ' + $Recency.Status + ')')
}

# Get-EvdSfcRuns: splits the CBS.log [SR] lines into System File Checker runs and reads
# the outcome of each, so the report states plainly whether SFC is needed instead of
# leaving the AI to guess from mixed old and new lines. A new run starts after a gap of
# more than 20 minutes (one run verifies groups of 100 components back to back).
#   UNREPAIRED : "Cannot repair member file" / "Could not reproject corrupted file"
#   REPAIRED   : "Repaired file" / "Repairing corrupted file" and nothing left unrepaired
#                (sfc /verifyonly logs the same "Repairing" text without changing files)
#   CLEAN      : only routine lines (Verifying, Verify complete, Repairing 0 components)
# The newest run decides the verdict: NOT NEEDED (CLEAN, REPAIRED or no run in the log)
# or CHECK (UNREPAIRED: an unprotected file can log this while SFC reports success).
function Get-EvdSfcRuns {
    param(
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [string[]]$Lines = @(),
        [Parameter(Mandatory = $false)]
        [datetime]$Now = (Get-Date),
        [Parameter(Mandatory = $false)]
        [int]$GapMinutes = 20
    )
    $raw = [System.Collections.Generic.List[object]]::new()
    $cur = $null
    $prev = [datetime]::MinValue
    foreach ($ln in @($Lines)) {
        if ([string]::IsNullOrEmpty($ln)) { continue }
        $srAt = $ln.IndexOf('[SR]')
        if ($srAt -lt 0) { continue }
        $m = [regex]::Match($ln, '^\s*(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})')
        if (-not $m.Success) { continue }
        $t = [datetime]::MinValue
        if (-not [datetime]::TryParseExact($m.Groups[1].Value, 'yyyy-MM-dd HH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$t)) { continue }
        if ($null -eq $cur -or ($t - $prev).TotalMinutes -gt $GapMinutes) {
            $cur = [PSCustomObject]@{
                Start    = $t
                End      = $t
                Lines    = 0
                Cannot   = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
                Repaired = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            }
            $raw.Add($cur)
        }
        $cur.End = $t
        $cur.Lines++
        $prev = $t
        $txt = $ln.Substring($srAt + 4).Trim()
        $key = $(if ($txt -match '"([^"]+)"') { $Matches[1] } else { $txt })
        if ($txt -match '(?i)^(Cannot repair member file|Could not reproject corrupted file)') { [void]$cur.Cannot.Add($key) }
        elseif ($txt -match '(?i)^(Repaired file|Repairing corrupted file)') { [void]$cur.Repaired.Add($key) }
    }
    $runs = [System.Collections.Generic.List[object]]::new()
    foreach ($r in $raw) {
        [string[]]$cannot = @($r.Cannot)
        [string[]]$fixed = @($r.Repaired | Where-Object { -not $r.Cannot.Contains($_) })
        $outcome = $(if ((Get-ToolkitItemCount $cannot) -gt 0) { 'UNREPAIRED' } elseif ((Get-ToolkitItemCount $fixed) -gt 0) { 'REPAIRED' } else { 'CLEAN' })
        $runs.Add([PSCustomObject]@{
            Start         = $r.Start
            End           = $r.End
            Lines         = $r.Lines
            Outcome       = $outcome
            CannotFiles   = $cannot
            RepairedFiles = $fixed
            Label         = ('SFC run ' + $r.Start.ToString('yyyy-MM-dd HH:mm') + ' to ' + $r.End.ToString('HH:mm') + ' | ' + $outcome + ' | Repaired=' + (Get-ToolkitItemCount $fixed) + ' | CannotRepair=' + (Get-ToolkitItemCount $cannot) + ' | ' + $r.Lines + ' [SR] line(s)')
        })
    }
    $newest = $(if ($runs.Count -gt 0) { $runs[$runs.Count - 1] } else { $null })
    $verdict = 'NONE'
    $label = 'SFC verdict    : NOT NEEDED - no System File Checker run in the CBS.log lines read; nothing here points to SFC.'
    if ($null -ne $newest) {
        $ago = [math]::Round([math]::Max([double]0, [double]($Now - $newest.End).TotalDays), 1)
        $when = 'newest run ' + $newest.Start.ToString('yyyy-MM-dd HH:mm') + ' (' + $ago + 'd ago)'
        $shortList = {
            param([string[]]$Names)
            ((@($Names) | Select-Object -First 5) -join ', ') + $(if ((Get-ToolkitItemCount $Names) -gt 5) { ', +' + ((Get-ToolkitItemCount $Names) - 5) + ' more' } else { '' })
        }
        $verdict = $newest.Outcome
        if ($newest.Outcome -eq 'UNREPAIRED') {
            $label = 'SFC verdict    : CHECK - ' + $when + ' could not repair ' + (Get-ToolkitItemCount $newest.CannotFiles) + ' file(s): ' + (& $shortList $newest.CannotFiles) + '. Confirm they are protected Windows files and the problem is current before any repair (rule 2).'
        } elseif ($newest.Outcome -eq 'REPAIRED') {
            $label = 'SFC verdict    : NOT NEEDED - ' + $when + ' repaired ' + (Get-ToolkitItemCount $newest.RepairedFiles) + ' file(s) (' + (& $shortList $newest.RepairedFiles) + ') and left none unrepaired. At most confirm with sfc /verifyonly.'
        } else {
            $label = 'SFC verdict    : NOT NEEDED - ' + $when + ' found no integrity violations.'
        }
    }
    return [PSCustomObject]@{
        Runs           = @($runs.ToArray())
        Newest         = $newest
        Verdict        = $verdict
        NeedsAttention = ($verdict -eq 'UNREPAIRED')
        Label          = $label
    }
}

# Get-EvdFailedUpdateStatus: a failed or aborted install is often retried and installed a
# few hours or days later. Each failed entry in the window is paired with a later
# successful install of the same KB (or the same title when there is no KB number), so
# only updates that are STILL not installed raise a warning.
function Get-EvdFailedUpdateStatus {
    param($Timeline = $null)
    $out = [System.Collections.Generic.List[object]]::new()
    if ($null -eq $Timeline) { return @() }
    [object[]]$ok = @(@(Get-ToolkitSafeProperty -InputObject $Timeline -PropertyName 'Updates' -DefaultValue @()) | Where-Object {
        $null -ne $_ -and $null -ne $_.Date -and [string]$_.Operation -ne 'Uninstall' -and [string]$_.Result -in @('Succeeded', 'SucceededWithErrors', 'Installed')
    })
    foreach ($f in @(Get-ToolkitSafeProperty -InputObject $Timeline -PropertyName 'FailedInWindow' -DefaultValue @())) {
        if ($null -eq $f) { continue }
        $later = $null
        if ($null -ne $f.Date) {
            $fKb = [string]$f.KB
            $fTitle = [string]$f.Title
            $later = @($ok | Where-Object {
                [datetime]$_.Date -gt [datetime]$f.Date -and $(if (-not [string]::IsNullOrEmpty($fKb)) { [string]$_.KB -eq $fKb } else { [string]$_.Title -eq $fTitle -and -not [string]::IsNullOrEmpty($fTitle) })
            } | Sort-Object -Property Date | Select-Object -First 1)
            $later = $(if ((Get-ToolkitItemCount $later) -gt 0) { $later[0] } else { $null })
        }
        $out.Add([PSCustomObject]@{
            Update         = $f
            LaterInstalled = $later
            StillFailing   = ($null -eq $later)
        })
    }
    return @($out.ToArray())
}

# Format-EvdMaskIdentifiers: the AI report is pasted into a third-party chat, so tenant / device /
# enrollment GUIDs and the local part of e-mail addresses (UPN of the Intune enrollment, domain
# accounts) are shortened. Diagnosis never needs the full value (an AI cannot look one up); the
# complete values stay in companion\device_join_status.txt and mdm_enrollments.csv.
#   0123abcd-1111-2222-3333-444455556666 -> 0123abcd-xxxx-xxxx-xxxx-xxxxxxxxxxxx
#   jane.doe@contoso.com                 -> j***@contoso.com
function Format-EvdMaskIdentifiers {
    param([Parameter(Mandatory = $false)][AllowEmptyString()][string]$Text = '')
    if ([string]::IsNullOrEmpty($Text)) { return $Text }
    $t = [regex]::Replace($Text, '(?i)\b([0-9a-f]{8})-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b', '$1-xxxx-xxxx-xxxx-xxxxxxxxxxxx')
    $t = [regex]::Replace($t, '(?i)\b([A-Za-z0-9])[A-Za-z0-9._%+\-]*@([A-Za-z0-9.\-]+\.[A-Za-z]{2,})\b', '$1***@$2')
    return $t
}

# Get-EvdAiAreaList: high-level areas whose scorecard line is [CRITICAL] or [WARN] (the "where to look"
# list for the AI; an empty list means nothing current).
function Get-EvdAiAreaList {
    param([string[]]$Names, [string[]]$Lines)
    $out = [System.Collections.Generic.List[string]]::new()
    for ($i = 0; $i -lt @($Names).Count; $i++) {
        if ([string]$Lines[$i] -match '^\[(CRITICAL|WARN)\]') { $out.Add($Names[$i]) }
    }
    return @($out.ToArray())
}

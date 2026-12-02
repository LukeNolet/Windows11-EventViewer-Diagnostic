# Component : tools/Watch-DiagnosticRun.ps1
# Version   : 1.1.0
# Requires  : Windows PowerShell 5.1 or later (also parses on 5.0). No Administrator rights needed.
# Purpose   : Watches the logs folder of a diagnostic run in the debugger VM and writes a
#             status summary when the run ends, so nobody has to say "done" after each run.
#             Read-only: it never starts the script, never elevates, never changes settings.
#             Status files stay in the same git-ignored logs folder as the run output.
# Usage     : powershell -NoProfile -ExecutionPolicy Bypass -File tools\Watch-DiagnosticRun.ps1
#             Optional: -LogDir <folder>  -PollSeconds 5  -StallMinutes 20  -ExitAfterRun
#                       -TimeoutMinutes 0  -IncludeExisting  -AllowHost
# Output    : <logs>\Watcher_Status_Latest.txt   (first line: STATE=<state> ...)
#             <logs>\Watcher_Status_<date_time>.txt (last 20 kept)
#             <logs>\Watcher_Heartbeat.txt         (rewritten every poll; shows the watcher is alive)
#             <logs>\Watcher_Debug.log             (verbose log of the watcher itself)
# States    : WATCHING, RUNNING, COMPLETE, COMPLETE_WITH_ERRORS, ABORTED, STALLED, SUPERSEDED, WATCHER_STOPPED
# Exit code : 0 watcher ended normally, 1 refused (host machine) or logs folder not usable.
param(
    [string]$LogDir = '',
    [int]$PollSeconds = 5,
    [int]$StallMinutes = 20,
    [int]$TimeoutMinutes = 0,
    [switch]$ExitAfterRun,
    [switch]$IncludeExisting,
    [switch]$AllowHost
)
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$script:WatcherStart = Get-Date
$script:Utf8 = New-Object System.Text.UTF8Encoding($false)
$script:WatcherLog = ''

function Write-WatcherLog {
    param([string]$Message)
    if ([string]::IsNullOrEmpty($script:WatcherLog)) { return }
    try {
        $line = '[' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss.fff') + '] ' + $Message + [Environment]::NewLine
        [System.IO.File]::AppendAllText($script:WatcherLog, $line, $script:Utf8)
    } catch { }
}

# Host-vs-debugger check (same rule as Toolkit-TestEnvironment): Hyper-V guest = VM, anything else = HOST.
function Get-WatcherEnvironment {
    try {
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
        if (([string]$cs.Manufacturer -eq 'Microsoft Corporation') -and ([string]$cs.Model -eq 'Virtual Machine')) { return 'VM' }
    } catch { }
    return 'HOST'
}

# Reads a file that another process may still be writing.
function Read-SharedText {
    param([string]$Path, [int]$TailBytes = 0)
    $fs = $null
    try {
        $fs = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        if ($TailBytes -gt 0 -and $fs.Length -gt $TailBytes) { [void]$fs.Seek(-$TailBytes, [System.IO.SeekOrigin]::End) }
        $sr = New-Object System.IO.StreamReader($fs, $script:Utf8, $true)
        return $sr.ReadToEnd()
    } catch {
        Write-WatcherLog ('Read failed: ' + $_.Exception.Message)
        return ''
    } finally {
        if ($null -ne $fs) { $fs.Dispose() }
    }
}

function Write-WatcherFile {
    param([string]$Path, [string]$Text)
    try { [System.IO.File]::WriteAllText($Path, $Text, $script:Utf8); return $true }
    catch { Write-WatcherLog ('Write failed for ' + (Split-Path -Leaf $Path) + ': ' + $_.Exception.Message); return $false }
}

# The run ends with "Session End | ExitCode=N | S s" in the debug log (Stop-ToolkitLog).
function Get-RunEnd {
    param([string]$DebugPath)
    $tail = Read-SharedText -Path $DebugPath -TailBytes 65536
    $m = [regex]::Match($tail, 'Session End \| ExitCode=(-?\d+) \| (\d+) s')
    if ($m.Success) { return @{ Ended = $true; ExitCode = [int]$m.Groups[1].Value; Seconds = [int]$m.Groups[2].Value } }
    return @{ Ended = $false; ExitCode = $null; Seconds = $null }
}

function Test-ZipSummary {
    param([string]$ZipPath)
    $r = @{ Opens = $false; Entries = 0; Backslash = 0; Empty = 0; Error = '' }
    try {
        Add-Type -AssemblyName System.IO.Compression -ErrorAction SilentlyContinue
        Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
        $zip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
        try {
            foreach ($e in $zip.Entries) {
                $r.Entries++
                if ($e.FullName.Contains('\')) { $r.Backslash++ }
                if ($e.Length -eq 0 -and -not $e.FullName.EndsWith('/')) { $r.Empty++ }
            }
            $r.Opens = $true
        } finally { $zip.Dispose() }
    } catch { $r.Error = $_.Exception.Message }
    return $r
}

function Wait-FileStable {
    param([string]$Path, [int]$Seconds = 6, [int]$MaxWaitSeconds = 120)
    $deadline = (Get-Date).AddSeconds($MaxWaitSeconds)
    $last = -1
    while ((Get-Date) -lt $deadline) {
        $len = (Get-Item -LiteralPath $Path -ErrorAction Stop).Length
        if ($len -eq $last) { return $true }
        $last = $len
        Start-Sleep -Seconds $Seconds
    }
    return $false
}

function New-RunStatus {
    param([string]$LogsFolder, [System.IO.FileInfo]$Debug, [hashtable]$End, [string]$StateOverride, [string]$Reason, [DateTime]$Until = [DateTime]::MaxValue)
    $tag = [regex]::Match($Debug.Name, '_(\d{8}_\d{6}|\d{4}-\d{2}-\d{2}_\d{6}|[0-9_-]+)\.log$').Groups[1].Value
    $transcript = Get-ChildItem -LiteralPath $LogsFolder -Filter 'EventViewerDiagnostics_Transcript_*.log' -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -ge $Debug.CreationTime.AddMinutes(-1) -and $_.LastWriteTime -lt $Until } | Sort-Object LastWriteTime | Select-Object -Last 1
    $zipFile = Get-ChildItem -LiteralPath $LogsFolder -Filter 'EventViewer_Diagnostics_*.zip' -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -ge $Debug.CreationTime.AddMinutes(-1) -and $_.LastWriteTime -lt $Until } | Sort-Object LastWriteTime | Select-Object -Last 1
    $report = Get-ChildItem -LiteralPath $LogsFolder -Filter 'AI_Noteworthy_Events_Report_*.txt' -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -ge $Debug.CreationTime.AddMinutes(-1) -and $_.LastWriteTime -lt $Until } | Sort-Object LastWriteTime | Select-Object -Last 1

    $debugText = Read-SharedText -Path $Debug.FullName
    $errLines = @(); $warnLines = @()
    foreach ($ln in ($debugText -split "`r?`n")) {
        if ($ln -match '^\[[^\]]+\] \[ERROR\] ') { $errLines += $ln }
        elseif ($ln -match '^\[[^\]]+\] \[WARN\] ') { $warnLines += $ln }
    }
    $transcriptDone = $false; $transcriptErr = 0
    if ($null -ne $transcript) {
        $tt = Read-SharedText -Path $transcript.FullName
        $transcriptDone = ($tt -match 'Diagnostic run complete\.')
        $transcriptErr = ([regex]::Matches($tt, '(?m)^\[ERROR\]')).Count
    }
    $zipInfo = $null
    if ($null -ne $zipFile) {
        [void](Wait-FileStable -Path $zipFile.FullName)
        $zipInfo = Test-ZipSummary -ZipPath $zipFile.FullName
    }

    $state = $StateOverride
    if ([string]::IsNullOrEmpty($state)) {
        if ($End.ExitCode -eq 0 -and $transcriptDone -and $errLines.Count -eq 0 -and $transcriptErr -eq 0) { $state = 'COMPLETE' }
        else { $state = 'COMPLETE_WITH_ERRORS' }
    }
    $nl = "`r`n"
    $sb = New-Object System.Text.StringBuilder
    $exitText = 'n/a'; if ($null -ne $End.ExitCode) { $exitText = [string]$End.ExitCode }
    [void]$sb.Append('STATE=' + $state + ' ExitCode=' + $exitText + ' Written=' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + $nl)
    if ($Reason) { [void]$sb.Append('Reason: ' + $Reason + $nl) }
    if ($null -ne $End.Seconds) { [void]$sb.Append('Run duration (s): ' + $End.Seconds + $nl) }
    [void]$sb.Append('Debug log: ' + $Debug.Name + $nl)
    $tn = '(none found)'; if ($null -ne $transcript) { $tn = $transcript.Name }
    [void]$sb.Append('Transcript: ' + $tn + ' | shows "Diagnostic run complete.": ' + $transcriptDone + ' | [ERROR] lines: ' + $transcriptErr + $nl)
    $rn = '(none found)'; if ($null -ne $report) { $rn = $report.Name + ' (' + $report.Length + ' bytes)' }
    [void]$sb.Append('Report: ' + $rn + $nl)
    if ($null -ne $zipFile) {
        [void]$sb.Append('ZIP: ' + $zipFile.Name + ' (' + $zipFile.Length + ' bytes) | opens: ' + $zipInfo.Opens + ' | entries: ' + $zipInfo.Entries + ' | backslash names: ' + $zipInfo.Backslash + ' | empty files: ' + $zipInfo.Empty)
        if ($zipInfo.Error) { [void]$sb.Append(' | error: ' + $zipInfo.Error) }
        [void]$sb.Append($nl)
    } else { [void]$sb.Append('ZIP: (none found; expected only for Mode 1)' + $nl) }
    [void]$sb.Append('Debug log [ERROR] lines: ' + $errLines.Count + ' | [WARN] lines: ' + $warnLines.Count + $nl)
    foreach ($l in ($errLines | Select-Object -First 25)) { if ($l.Length -gt 300) { $l = $l.Substring(0, 300) }; [void]$sb.Append('  ' + $l + $nl) }
    foreach ($l in ($warnLines | Select-Object -First 15)) { if ($l.Length -gt 300) { $l = $l.Substring(0, 300) }; [void]$sb.Append('  ' + $l + $nl) }
    [void]$sb.Append('Checked by the watcher only; the report itself still needs reading.' + $nl)
    return @{ State = $state; Text = $sb.ToString(); Tag = $tag }
}

function Publish-Status {
    param([string]$LogsFolder, [hashtable]$Status)
    $stamp = (Get-Date).ToString('yyyyMMdd_HHmmss')
    [void](Write-WatcherFile -Path (Join-Path $LogsFolder ('Watcher_Status_' + $stamp + '.txt')) -Text $Status.Text)
    [void](Write-WatcherFile -Path (Join-Path $LogsFolder 'Watcher_Status_Latest.txt') -Text $Status.Text)
    $old = Get-ChildItem -LiteralPath $LogsFolder -Filter 'Watcher_Status_2*.txt' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -Skip 20
    foreach ($o in $old) { Remove-Item -LiteralPath $o.FullName -Force -ErrorAction SilentlyContinue }
    Write-WatcherLog ('Status published: ' + $Status.State)
}

function Set-Heartbeat {
    param([string]$LogsFolder, [string]$State, [string]$Detail)
    [void](Write-WatcherFile -Path (Join-Path $LogsFolder 'Watcher_Heartbeat.txt') -Text ('STATE=' + $State + ' Time=' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + ' ' + $Detail + "`r`n"))
}

# --- main ---
$envName = Get-WatcherEnvironment
if ($envName -ne 'VM' -and -not $AllowHost) {
    Write-Host '[ABORTED] This is not the debugger VM. Testing runs only in the VM. Pass -AllowHost only with Luke''s yes for this run.'
    exit 1
}

$candidates = @()
if ($LogDir) { $candidates += $LogDir } else {
    $candidates += (Join-Path (Split-Path -Parent $PSScriptRoot) 'logs')
    $candidates += (Join-Path $PSScriptRoot 'logs')
}
$logs = ''
foreach ($c in $candidates) { if (Test-Path -LiteralPath $c -PathType Container) { $logs = (Resolve-Path -LiteralPath $c).Path; break } }
if (-not $logs) {
    # The run creates logs\ itself; create it here so the watcher can start first.
    try { New-Item -ItemType Directory -Path $candidates[0] -Force | Out-Null; $logs = (Resolve-Path -LiteralPath $candidates[0]).Path } catch { }
}
if (-not $logs) { Write-Host '[ERROR] Logs folder not usable. Pass -LogDir <folder>.'; exit 1 }
$script:WatcherLog = Join-Path $logs 'Watcher_Debug.log'
Write-WatcherLog ('Watcher 1.1.0 started. PS ' + $PSVersionTable.PSVersion.ToString() + ' | env ' + $envName + ' | poll ' + $PollSeconds + ' s | stall ' + $StallMinutes + ' min | existing=' + $IncludeExisting.IsPresent)
Write-Host ('Watching for diagnostic runs. Status file: ' + (Join-Path $logs 'Watcher_Status_Latest.txt'))

$seen = @{}
if (-not $IncludeExisting) {
    foreach ($f in (Get-ChildItem -LiteralPath $logs -Filter 'EventViewerDiagnostics_Debug_*.log' -ErrorAction SilentlyContinue)) { $seen[$f.FullName] = 'old' }
}
$launcherPath = Join-Path $logs 'Launcher_Debug.log'
$launcherLast = [DateTime]::MinValue
if (Test-Path -LiteralPath $launcherPath) { $launcherLast = (Get-Item -LiteralPath $launcherPath).LastWriteTime }
$active = $null
$finished = 0
$stopReason = 'Watcher ended.'
try {
    while ($true) {
        if ($TimeoutMinutes -gt 0 -and ((Get-Date) - $script:WatcherStart).TotalMinutes -ge $TimeoutMinutes) { $stopReason = 'Timeout reached.'; break }
        try {
            if ($null -eq $active) {
                Set-Heartbeat -LogsFolder $logs -State 'WATCHING' -Detail ''
                $new = Get-ChildItem -LiteralPath $logs -Filter 'EventViewerDiagnostics_Debug_*.log' -ErrorAction SilentlyContinue |
                    Where-Object { -not $seen.ContainsKey($_.FullName) } | Sort-Object CreationTime | Select-Object -First 1
                if ($null -ne $new) {
                    $seen[$new.FullName] = 'active'; $active = $new
                    Write-WatcherLog ('Run detected: ' + $new.Name)
                    Write-Host 'Run detected; waiting for it to finish.'
                }
                elseif (Test-Path -LiteralPath $launcherPath) {
                    # Launcher_Debug.log is written only when the launcher aborts (not elevated, UAC declined).
                    $li = Get-Item -LiteralPath $launcherPath
                    if ($li.LastWriteTime -gt $launcherLast -and $li.LastWriteTime -ge $script:WatcherStart) {
                        $launcherLast = $li.LastWriteTime
                        $lt = Read-SharedText -Path $launcherPath -TailBytes 8192
                        if ($lt -match 'ABORTED') {
                            $st = @{ State = 'ABORTED'; Text = ('STATE=ABORTED ExitCode=1 Written=' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + "`r`nReason: the launcher aborted (not elevated, or the UAC question was declined or timed out). See Launcher_Debug.log in the logs folder.`r`n") }
                            Publish-Status -LogsFolder $logs -Status $st
                            Write-Host 'Run aborted by the launcher.'
                            $finished++
                            if ($ExitAfterRun) { $stopReason = 'Run finished.'; break }
                        }
                    }
                }
            }
            else {
                $active.Refresh()
                $end = Get-RunEnd -DebugPath $active.FullName
                # A newer debug log means the tracked run was closed or replaced without a Session End line.
                $newer = Get-ChildItem -LiteralPath $logs -Filter 'EventViewerDiagnostics_Debug_*.log' -ErrorAction SilentlyContinue |
                    Where-Object { -not $seen.ContainsKey($_.FullName) } | Sort-Object CreationTime | Select-Object -First 1
                if (-not $end.Ended -and $null -ne $newer) {
                    $old = New-RunStatus -LogsFolder $logs -Debug $active -End $end -StateOverride 'SUPERSEDED' -Reason 'a newer run started before this one wrote its Session End line (closed or cancelled)' -Until $newer.CreationTime
                    Publish-Status -LogsFolder $logs -Status $old
                    Write-WatcherLog ('Run superseded: ' + $active.Name + ' by ' + $newer.Name)
                    $seen[$newer.FullName] = 'active'; $active = $newer
                    Write-Host 'Earlier run was replaced by a newer one; watching the newer run.'
                    $finished++
                    continue
                }
                Set-Heartbeat -LogsFolder $logs -State 'RUNNING' -Detail ('Log=' + $active.Name + ' LastWrite=' + $active.LastWriteTime.ToString('HH:mm:ss'))
                $status = $null
                if ($end.Ended) {
                    Start-Sleep -Seconds 3
                    $status = New-RunStatus -LogsFolder $logs -Debug $active -End $end -StateOverride '' -Reason ''
                }
                elseif (((Get-Date) - $active.LastWriteTime).TotalMinutes -ge $StallMinutes) {
                    $status = New-RunStatus -LogsFolder $logs -Debug $active -End $end -StateOverride 'STALLED' -Reason ('no new debug log line for ' + $StallMinutes + ' minutes and no Session End line; the run may have been closed or is hung')
                }
                if ($null -ne $status) {
                    Publish-Status -LogsFolder $logs -Status $status
                    Write-Host ('Run ended: ' + $status.State + '. See Watcher_Status_Latest.txt.')
                    $active = $null; $finished++
                    if ($ExitAfterRun) { $stopReason = 'Run finished.'; break }
                }
            }
        } catch {
            Write-WatcherLog ('Poll error: ' + $_.Exception.Message)
        }
        Start-Sleep -Seconds ([Math]::Max(1, $PollSeconds))
    }
} finally {
    Set-Heartbeat -LogsFolder $logs -State 'WATCHER_STOPPED' -Detail $stopReason
    Write-WatcherLog ('Watcher stopped. Runs seen: ' + $finished + '. ' + $stopReason)
}
exit 0

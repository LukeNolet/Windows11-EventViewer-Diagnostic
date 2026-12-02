# ============================================================================
# Component : EventViewer-Entry
# Version   : 2.15.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Main entrypoint: Test-EvdDependencies, the host entry Invoke-EvdChecks
#             (read-only collection, returns the result) and Invoke-EvdTool (the
#             standalone run; sets $script:EvdExitCode). Embedded unchanged into both
#             launchers by tools/sync-components.mjs.
# ============================================================================
# ============================================================================
# MAIN ENTRYPOINT
# ============================================================================
function Test-EvdDependencies {
    # Shared dependency check (Toolkit-DependencyCheck), Administrator required. Prints one line per
    # problem with an Action line; returns $false when this PC cannot run the tool.
    $dep = Test-ToolkitDependencies -ToolName 'Event Viewer Diagnostic' -MinimumBuild 10240 -Admin 'Required' `
        -Commands @('Get-WinEvent', 'Get-CimInstance') `
        -OptionalCommands @('Get-BitLockerVolume', 'Get-PhysicalDisk', 'Get-StorageReliabilityCounter', 'Get-WindowsDriver', 'Get-PnpDevice', 'Get-HotFix') `
        -Programs @('wevtutil.exe')
    Write-ToolkitDependencyReport -Result $dep
    return [bool]$dep.Ok
}

function Invoke-EvdChecks {
    # Host entry: the read-only collection (dependency check, triage of the event logs and the
    # device join state) without prompts, exports or the AI report. Never ends the process.
    param(
        [int]$LookbackHours = 336,
        [switch]$AllTime
    )
    $notes = [System.Collections.Generic.List[string]]::new()
    $code = 0
    $result = 'Passed'
    $triage = $null
    $joinInfo = $null
    try {
        if (-not (Test-EvdDependencies)) {
            $code = 1
            $result = 'Failed'
        } else {
            $hostInfo = Get-EvdHostEnvironmentInfo
            $since = $(if ($AllTime) { [datetime]::MinValue } else { (Get-Date).AddHours(-$LookbackHours) })
            $triage = Invoke-EvdEventTriagePipeline -Since $since -LookbackHours $LookbackHours -HostInfo $hostInfo -Notes $notes
            if ($triage.Blocked) {
                $code = [int]$triage.ExitCode
                $result = 'Failed'
            } else {
                try { $joinInfo = Get-EvdJoinDiagnostics -Since $since -Notes $notes } catch { $notes.Add('Join diagnostics failed: ' + $_.Exception.Message) }
            }
        }
    } catch {
        $code = 1
        $result = 'Failed'
        Write-ToolkitError $_ 'Invoke-EvdChecks'
    }
    return [pscustomobject]@{ Tool = 'EventViewer'; ExitCode = $code; Result = $result; Triage = $triage; Join = $joinInfo; Notes = $notes }
}

function Invoke-EvdTool {
    # The standalone run. Sets $script:EvdExitCode; the launcher payload ends with
    # "exit $script:EvdExitCode" (a function cannot end the process cleanly from a module).
$exitCode = 0
$runCompleted = $false
# Bundle folder and ZIP of a run in progress; removed if Ctrl+C stops it before packaging ends
$script:EvdCancelCleanup = @()
$notes = [System.Collections.Generic.List[string]]::new()
$script:TranscriptActive = $false
$script:TranscriptPath = ''

try {
    # Shared session guards: QuickEdit off, idle sleep blocked, no-scroll buffer (replayed at exit)
    $guards = Enter-ToolkitSessionGuards -AllowScroll ($env:EVD_ALLOW_SCROLL -eq '1') -NonInteractive ($env:EVD_NONINTERACTIVE -eq '1')
    Write-Host ('[SHIELD] Host=' + $guards.Host + ' | QuickEdit=' + $(if ($guards.QuickEditOff) { 'OFF' } else { 'Default' }) + ' | SleepGuard=' + $(if ($guards.SleepGuard) { 'ON' } else { 'OFF' }) + ' | NoScroll=' + $(if ($guards.NoScroll) { 'ON (output replayed at exit; /AllowScroll to disable)' } else { 'OFF' })) -ForegroundColor DarkCyan

    if ($env:EVD_NO_LOG -ne '1') {
        # Shared Toolkit-Log: logs\ next to the script only, very detailed, not shown in the terminal.
        try {
            $script:TranscriptPath = [string](Initialize-ToolkitLog -PreferredDir $env:SCRIPT_DIR -Prefix 'EventViewerDiagnostics')
            $script:TranscriptActive = [bool]$script:TranscriptPath
        } catch {
            $notes.Add('Logging could not start: ' + $_.Exception.Message)
            $script:TranscriptActive = $false
        }
    }

    Write-Host '============================================================================' -ForegroundColor Cyan
    $isCompatEdition = ($env:EVD_EDITION -like 'Compat*')
    $isIntuneEdition = ($env:EVD_EDITION -like 'Intune*')
    if ($isIntuneEdition) {
        Write-Host (' Windows Event Viewer & System Diagnostics Toolkit [Intune edition, BETA] (v' + $env:EVD_VERSION + ')') -ForegroundColor White
        Write-Host ' Event Viewer triage plus a read-only Intune / MDM enrollment audit | Windows 10 / 11 / Server | Runtime: PowerShell 7.x / 5.1' -ForegroundColor Gray
    } elseif ($isCompatEdition) {
        Write-Host (' Windows Event Viewer & System Diagnostics Toolkit [Compat, 24H2 and older] (v' + $env:EVD_VERSION + ')') -ForegroundColor White
        Write-Host ' Target: Windows 10 / Windows 11 24H2 and older / Server 2016-2025 | Runtime: PowerShell 7.x / 5.1' -ForegroundColor Gray
    } else {
        Write-Host (' Windows Event Viewer & System Diagnostics Toolkit [Main, 25H2 and newer] (v' + $env:EVD_VERSION + ')') -ForegroundColor White
        Write-Host ' Target: Windows 11 25H2 and newer (build 26200+) | Runtime: PowerShell 7.x / 5.1' -ForegroundColor Gray
    }
    Write-Host '============================================================================' -ForegroundColor Cyan
    if ($script:TranscriptActive) { Write-Host ('[LOG] Debug log: ' + $script:TranscriptPath) -ForegroundColor DarkGray }
    Write-Host ''

    # Dependency check first (Windows build, PowerShell 5.1+, language mode, commands, Administrator).
    if (-not (Test-EvdDependencies)) {
        Set-ToolkitTaskbarProgress -State 2 -Percent 100
        $exitCode = 1
        $script:EvdExitCode = $exitCode
        return
    }

    $hostInfo = Get-EvdHostEnvironmentInfo
    $systemProfile = Get-EvdDetailedSystemProfile

    # Free-RAM check (warns only). Large All Time / Level 3 runs hold every event in memory.
    $memCheck = Test-ToolkitFreeMemory -MinimumMB 512 -RecommendedMB 1024 -Purpose 'Event Viewer Diagnostic'
    if ($null -ne $memCheck -and [string]$memCheck.Level -in @('Low', 'BelowMinimum')) {
        $notes.Add('Free memory at start: ' + [string]$memCheck.Message)
        if ([string]$memCheck.Level -eq 'BelowMinimum') {
            Write-Host '       Tip: close other programs, or pick a shorter lookback window and detail Level 1 or 2 below.' -ForegroundColor Yellow
        }
    }

    # Edition advisory: both editions run the same payload and every fallback is runtime-detected,
    # so running the "other" edition is safe; this only points the technician at the matching file.
    $isNewClient = (($hostInfo.BuildInt -ge 26200) -and (-not $hostInfo.IsServer))
    if ($isIntuneEdition) {
        # The Intune edition runs on every supported build: no edition advisory.
    } elseif ($isCompatEdition -and $isNewClient) {
        $warnMsg = 'Detected ' + $hostInfo.Caption + ' (Build ' + $hostInfo.FullBuild + '). This Compat edition targets Windows 11 24H2 and older, Windows 10 and Windows Server 2016-2025. Invoke-EventViewerDiagnostics.cmd is the matching edition for Windows 11 25H2 and newer.'
        Write-Host ('[INFO] ' + $warnMsg) -ForegroundColor Cyan
        Write-Host '       Continuing: results are identical, only the edition label differs.' -ForegroundColor Gray
        Write-Host ''
        $notes.Add($warnMsg)
    } elseif ((-not $isCompatEdition) -and ($hostInfo.BuildInt -gt 0) -and (-not $isNewClient)) {
        $warnMsg = 'Detected ' + $hostInfo.Caption + ' (Build ' + $hostInfo.FullBuild + '). This Main edition targets Windows 11 25H2 and newer (build 26200+). Invoke-EventViewerDiagnostics-Compat.cmd is the matching edition for Windows 11 24H2 and older, Windows 10 and Windows Server 2016-2025.'
        Write-Host ('[INFO] ' + $warnMsg) -ForegroundColor Cyan
        Write-Host '       Continuing: every compatibility fallback is detected at runtime, so results are identical.' -ForegroundColor Gray
        Write-Host ''
        $notes.Add($warnMsg)
    }

    # Prompt 1: Lookback window (30s timeout, default 14 days / 336 hours, includes [6] All Time)
    Write-Host 'Select Event Log triage lookback window:' -ForegroundColor White
    Write-Host '  [1] Last 24 Hours  (1 Day)'
    Write-Host '  [2] Last 72 Hours  (3 Days)'
    Write-Host '  [3] Last 168 Hours (7 Days)'
    Write-Host '  [4] Last 336 Hours (14 Days - Default)'
    Write-Host '  [5] Last 720 Hours (30 Days)'
    Write-Host '  [6] All Time       (Entire retained log history)'
    $defaultWin = $(if ($env:EVD_ALL_TIME -eq '1') { '6' } else { '4' })
    $winChoice = Read-EvdTimedChoice -Prompt ('Choose lookback window [1-6] (Defaults to ' + $defaultWin + ' in 30s): ') -Choices '123456' -DefaultChoice $defaultWin -TimeoutSeconds 30
    $lookbackHours = 336
    $script:CurrentAllTime = $false
    switch ($winChoice) {
        '1' { $lookbackHours = 24 }
        '2' { $lookbackHours = 72 }
        '3' { $lookbackHours = 168 }
        '4' { $lookbackHours = 336 }
        '5' { $lookbackHours = 720 }
        '6' { $lookbackHours = 0; $script:CurrentAllTime = $true }
    }

    # Prompt 2: Output detail level (30s timeout; CLI /Level1 -> '3', /Level2 -> '2', /Level3 -> '1')
    Write-Host ''
    Write-Host 'Select diagnostic output detail level:' -ForegroundColor White
    Write-Host '  [1] Level 3 - Verbose Triage (maximum AI report detail, untruncated event messages)'
    Write-Host '  [2] Level 2 - Medium Triage  (expanded AI report, top events & full CSV export) [Default]'
    Write-Host '  [3] Level 1 - Summary Only   (compact console output, full AI report on export)'
    $defaultLvlChoice = switch ($env:EVD_DETAIL_LEVEL) { '3' { '1' } '2' { '2' } '1' { '3' } default { '2' } }
    $lvlChoice = Read-EvdTimedChoice -Prompt ('Choose output detail level [1-3] (Defaults to ' + $defaultLvlChoice + ' in 30s): ') -Choices '123' -DefaultChoice $defaultLvlChoice -TimeoutSeconds 30
    $script:DetailLevel = switch ($lvlChoice) { '1' { 3 } '2' { 2 } '3' { 1 } default { 2 } }

    # Prompt 3: Export mode (30s timeout, default Full Portable ZIP Bundle)
    Write-Host ''
    Write-Host 'Select diagnostic export mode:' -ForegroundColor White
    Write-Host '  [1] Most Detailed Export (Full Portable Bundle: .evtx + Full AI Report + Triage CSV + Companion Diagnostics -> .zip) [Default]'
    Write-Host '  [2] Medium Export        (Triage CSV + Full AI Report sidecar, no .evtx bundle)'
    Write-Host '  [3] Light Output         (Console Triage Only, read-only / minimal footprint)'
    $modeChoice = Read-EvdTimedChoice -Prompt 'Choose export mode [1-3] (Defaults to 1 in 30s): ' -Choices '123' -DefaultChoice '1' -TimeoutSeconds 30

    Write-Host ''
    $since = $(if ($script:CurrentAllTime) { [datetime]::MinValue } else { (Get-Date).AddHours(-$lookbackHours) })
    $winDesc = $(if ($script:CurrentAllTime) { 'All Time (entire retained log)' } else { ($since.ToString('yyyy-MM-dd HH:mm:ss') + ' to now (' + $lookbackHours + 'h window)') })
    Write-Host ('[INFO] Starting audit across: ' + $winDesc + ' | Detail Level: ' + $script:DetailLevel) -ForegroundColor Cyan
    Write-Host ''

    # Mode 1 writes .evtx copies plus a ZIP: check free space on the output drive first. Filling the
    # system drive can stop Windows working properly, so a tight fit needs a typed confirmation.
    if ($modeChoice -eq '1') {
        $modeChoice = Confirm-EvdExportSpace -PreferredDir $env:SCRIPT_DIR -Notes $notes
    }

    # Optional local AI stack evidence (read-only; /SkipLocalAi turns it off; not run in console-only mode 3)
    $laOpts = Get-EvdLocalAiOptions -Notes $notes
    $laOn = (-not $laOpts.Skip) -and ($modeChoice -ne '3')
    $totalSteps = $(if ($modeChoice -eq '1') { 11 } elseif ($modeChoice -eq '2') { 9 } else { 7 })
    if ($laOn) { $totalSteps++ }
    # Optional Intune / MDM audit (Intune edition only; /SkipIntune turns it off; not run in console-only mode 3)
    $imdOpts = Get-EvdIntuneOptions -Notes $notes
    $imdOn = (-not $imdOpts.Skip) -and ($modeChoice -ne '3')
    if ($imdOn) { $totalSteps += (Get-EvdIntuneStepCount -Options $imdOpts) }
    Start-ToolkitActivity -Name 'Event Viewer Diagnostic' -TotalSteps $totalSteps

    $triage = Invoke-EvdEventTriagePipeline -Since $since -LookbackHours $lookbackHours -HostInfo $hostInfo -Notes $notes
    if ($triage.Blocked) {
        $exitCode = $triage.ExitCode
        $script:EvdExitCode = $exitCode
        return
    }

    # Device join, Entra ID, domain and MDM state: every mode, read-only commands only
    $joinInfo = $null
    try { $joinInfo = Get-EvdJoinDiagnostics -Since $since -Notes $notes } catch { $notes.Add('Device join checks failed: ' + $_.Exception.Message) }

    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $triagedEventCount = Get-ToolkitItemCount $triage.Events
    $topProvCount = Get-ToolkitItemCount $triage.TopProviders

    if ($modeChoice -eq '2') {
        $outDir = Resolve-ToolkitWritableDir -PreferredDir $env:SCRIPT_DIR -Notes $notes
        $outCsv = Join-Path $outDir ('EventViewer_Triage_' + $stamp + '.csv')
        Save-EvdTriageCsv -Events $triage.Events -Path $outCsv
        Write-Host ('[EXPORT] Saved ' + $triagedEventCount + ' triaged event(s) to: ' + $outCsv) -ForegroundColor Green

        $compData = Export-EvdCompanionDiagnostics -CompDir '' -Since $since -HostInfo $hostInfo -UpdateTimeline $triage.UpdateTimeline -ExportFiles $false -Notes $notes
        if ($laOn) { [void](Invoke-EvdLocalAiCollection -Options $laOpts -OutDir '' -Notes $notes) }
        if ($imdOn) { [void](Invoke-EvdIntuneCollection -Options $imdOpts -OutDir '' -LookbackHours $lookbackHours -AllTime:$script:CurrentAllTime -Notes $notes) }
        $aiSidecarPath = Join-Path $outDir ('AI_Noteworthy_Events_Report_' + $env:COMPUTERNAME + '_' + $stamp + '.txt')
        $aiResult = Write-EvdUnifiedAiDiagnosticReport -Triage $triage -HostInfo $hostInfo -SystemProfile $systemProfile -CompanionData $compData -EvtxManifest @() -Since $since -LookbackHours $lookbackHours -Notes $notes -PrimaryOutputPath $aiSidecarPath -JoinInfo $joinInfo

        Show-EvdRunSummary -AiResult $aiResult -TriagedCount $triagedEventCount
        Write-Host ('[EXPORT] AI diagnostic report saved (' + [math]::Round($aiResult.ReportBytes / 1KB, 1) + ' KB): ' + $aiSidecarPath) -ForegroundColor Green

        if ((Test-ToolkitInteractiveSession) -and (-not $hostInfo.IsServerCore) -and (Test-Path -LiteralPath $aiSidecarPath)) {
            try { Start-Process -FilePath 'notepad.exe' -ArgumentList ('"' + $aiSidecarPath + '"') -ErrorAction SilentlyContinue | Out-Null } catch {}
        }
    } elseif ($modeChoice -eq '1') {
        $outDir = Resolve-ToolkitWritableDir -PreferredDir $env:SCRIPT_DIR -Notes $notes
        $bundleName = 'EventViewer_Diagnostics_' + $stamp
        $stagingDir = Join-Path $outDir $bundleName
        $zipPath = Join-Path $outDir ($bundleName + '.zip')
        $script:EvdCancelCleanup = @($stagingDir, $zipPath)
        [void](New-Item -ItemType Directory -Path $stagingDir -Force)

        $triageCsvPath = Join-Path $stagingDir 'priority_event_triage.csv'
        Save-EvdTriageCsv -Events $triage.Events -Path $triageCsvPath

        $topProvPath = Join-Path $stagingDir 'top_error_providers.csv'
        if ($topProvCount -gt 0) {
            $triage.TopProviders | Export-Csv -LiteralPath $topProvPath -NoTypeInformation -Encoding $script:EvdCsvEncoding
        } else {
            [System.IO.File]::WriteAllText($topProvPath, ('"LogName","ProviderName","CriticalErrorCount"' + [Environment]::NewLine), [System.Text.Encoding]::UTF8)
        }

        $evtxDir = Join-Path $stagingDir 'evtx'
        [string[]]$laChannels = @()
        if ($laOn) { $laChannels = @(Get-EvdLocalAiEvtxChannels -Options $laOpts) }
        [object[]]$evtxManifest = @(Export-EvdPortableEvtxLogs -EvtxDir $evtxDir -Notes $notes -ExtraChannels $laChannels)

        $compDir = Join-Path $stagingDir 'companion'
        $compData = Export-EvdCompanionDiagnostics -CompDir $compDir -Since $since -HostInfo $hostInfo -UpdateTimeline $triage.UpdateTimeline -ExportFiles $true -Notes $notes
        Save-EvdJoinFiles -JoinInfo $joinInfo -CompDir $compDir
        if ($laOn) { [void](Invoke-EvdLocalAiCollection -Options $laOpts -OutDir (Join-Path $compDir 'local_ai') -Notes $notes) }
        if ($imdOn) { [void](Invoke-EvdIntuneCollection -Options $imdOpts -OutDir (Join-Path $compDir 'intune') -LookbackHours $lookbackHours -AllTime:$script:CurrentAllTime -Notes $notes) }

        $aiStagingPath = Join-Path $stagingDir 'AI_Noteworthy_Events_Report.txt'
        $zipParentDir = [System.IO.Path]::GetDirectoryName($zipPath)
        $aiSidecarPath = Join-Path $zipParentDir ('AI_Noteworthy_Events_Report_' + $env:COMPUTERNAME + '_' + $stamp + '.txt')
        $aiResult = Write-EvdUnifiedAiDiagnosticReport -Triage $triage -HostInfo $hostInfo -SystemProfile $systemProfile -CompanionData $compData -EvtxManifest $evtxManifest -Since $since -LookbackHours $lookbackHours -Notes $notes -PrimaryOutputPath $aiStagingPath -SecondaryOutputPath $aiSidecarPath -JoinInfo $joinInfo

        Show-EvdRunSummary -AiResult $aiResult -TriagedCount $triagedEventCount
        $aiShownPath = $(if ($aiResult.SecondaryWritten) { $aiSidecarPath } else { $aiStagingPath })
        Write-Host ('[EXPORT] AI diagnostic report saved (' + [math]::Round($aiResult.ReportBytes / 1KB, 1) + ' KB): ' + $aiShownPath) -ForegroundColor Green

        [void](Compress-EvdDiagnosticBundle -StagingDir $stagingDir -ZipPath $zipPath -Notes $notes)
        $script:EvdCancelCleanup = @()
        if ((Test-ToolkitInteractiveSession) -and (-not $hostInfo.IsServerCore) -and (Test-Path -LiteralPath $aiSidecarPath)) {
            try { Start-Process -FilePath 'notepad.exe' -ArgumentList ('"' + $aiSidecarPath + '"') -ErrorAction SilentlyContinue | Out-Null } catch {}
        }
    }

    Write-Host ''
    Write-Host '============================================================================' -ForegroundColor Cyan
    Write-Host ' Diagnostic run complete.' -ForegroundColor Green
    Write-Host '============================================================================' -ForegroundColor Cyan
    $exitCode = 0
    $runCompleted = $true
    Stop-ToolkitActivity -Result Completed
} catch {
    Set-ToolkitTaskbarProgress -State 2 -Percent 100
    Write-Host ''
    Write-Host ('[ERROR] Unhandled diagnostic error: ' + $_.Exception.Message) -ForegroundColor Red
    if ($null -ne $_.InvocationInfo) {
        Write-Host ('        At line ' + $_.InvocationInfo.ScriptLineNumber + ': ' + $_.InvocationInfo.Line.Trim()) -ForegroundColor DarkYellow
    }
    $exitCode = 1
} finally {
    # Runs on success, on error and on Ctrl+C. Order: stop the running indicator (restores the
    # window title), stop the transcript, then the shared guards restore QuickEdit, leave the
    # no-scroll buffer and replay the session into normal scrollback, THEN wait for ENTER/ESC in
    # the normal buffer so the operator can scroll up and copy text before the window closes.
    # Reaching finally with exit code 0 but without finishing means Ctrl+C stopped the run
    if ($exitCode -eq 0 -and -not $runCompleted) {
        $exitCode = 1
        Stop-ToolkitActivity -Result Cancelled
        # Ctrl+C during the bundle: its folder and any half-written ZIP are incomplete and
        # are deleted. Only paths this run created (time-stamped names) are in the list.
        $removedPartial = $false
        foreach ($partial in @($script:EvdCancelCleanup)) {
            try {
                if (-not [string]::IsNullOrWhiteSpace($partial) -and (Test-Path -LiteralPath $partial)) {
                    Remove-Item -LiteralPath $partial -Recurse -Force -ErrorAction Stop
                    $removedPartial = $true
                }
            } catch {
                Write-Host ('[WARN] Could not delete the incomplete ' + $partial + ': ' + $_.Exception.Message) -ForegroundColor Yellow
            }
        }
        $script:EvdCancelCleanup = @()
        if ($removedPartial) {
            Write-Host '[CANCELLED] The run was stopped before it finished. The incomplete EventViewer_Diagnostics_* folder and ZIP were deleted; reports saved before the stop (a CSV or AI report next to the script) may be incomplete.' -ForegroundColor Yellow
        } else {
            Write-Host '[CANCELLED] The run was stopped before it finished. Files saved so far (a CSV or AI report) may be incomplete.' -ForegroundColor Yellow
        }
    } else {
        Stop-ToolkitActivity -Result $(if ($exitCode -eq 0) { 'Silent' } else { 'Failed' })
    }
    $script:EvdExitCode = $exitCode
    if ($script:TranscriptActive) {
        try { Stop-ToolkitLog -ExitCode $exitCode } catch {}
        $script:TranscriptActive = $false
    }
    Exit-ToolkitSessionGuards
    if (Test-ToolkitInteractiveSession) {
        Wait-ToolkitExitKey -PausedFlagPath $env:TOOLKIT_PAUSED_FLAG
    }
}

}

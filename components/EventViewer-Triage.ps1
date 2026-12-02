# ============================================================================
# Component : EventViewer-Triage
# Version   : 2.15.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Six-stage event triage engine (Invoke-EvdEventTriagePipeline).
#             Embedded unchanged into both launchers by tools/sync-components.mjs.
# ============================================================================
# ============================================================================
# MODULE 4: SIX-STAGE EVENT VIEWER TRIAGE ENGINE
# ============================================================================
function Invoke-EvdEventTriagePipeline {
    param(
        [Parameter(Mandatory = $true)]
        [datetime]$Since,
        [Parameter(Mandatory = $true)]
        [int]$LookbackHours,
        [Parameter(Mandatory = $true)]
        $HostInfo,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]]$Notes
    )
    $exportedEvents = [System.Collections.Generic.List[object]]::new()
    $dedupKeys = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $summaryStats = [ordered]@{}
    $consoleMsgMax = $(if ($script:DetailLevel -eq 3) { 0 } elseif ($script:DetailLevel -eq 1) { 90 } else { 180 })

    Enter-EvdStep -Label 'Event Log service and Windows version'
    $svc = Get-Service -Name 'EventLog' -ErrorAction SilentlyContinue
    if ($null -eq $svc -or $svc.Status -ne 'Running') {
        Write-Host '[BLOCKED] Windows Event Log service (EventLog) is not running.' -ForegroundColor Red
        Set-ToolkitTaskbarProgress -State 2 -Percent 100
        return [PSCustomObject]@{ Blocked = $true; ExitCode = 2; Events = $exportedEvents; Stats = $summaryStats; TopProviders = @(); SuppressedNoiseCount = 0 }
    }
    $relText = $(if ($HostInfo.ReleaseDisplay -ne 'Unknown') { (' ' + $HostInfo.ReleaseDisplay) } else { '' })
    $coreTag = $(if ($HostInfo.IsServerCore) { ' [Server Core]' } else { '' })
    $lbLabel = $(if ($script:CurrentAllTime) { 'AllTime' } else { ($LookbackHours.ToString() + 'h') })
    Write-Host ('[PASS] EventLog Running | ' + $HostInfo.Caption + $relText + $coreTag + ' (Build ' + $HostInfo.FullBuild + ')') -ForegroundColor Green
    Write-Host ('       Engine: ' + $env:PS_ENGINE + ' (' + $HostInfo.PowerShellVersion + ') | Host: ' + $HostInfo.HostTerminal + ' | Uptime: ' + $HostInfo.UptimeHours + 'h | Lookback: ' + $lbLabel + ' | Detail: Level ' + $script:DetailLevel) -ForegroundColor Gray
    Write-Host ''

    $sysProviderLookup = Get-EvdLogProviderLookup -LogName 'System'
    $appProviderLookup = Get-EvdLogProviderLookup -LogName 'Application'

    # CHECK 2/6: Unexpected Shutdowns, BugChecks & WHEA
    Enter-EvdStep -Label 'Unexpected shutdowns (41, 6008), blue screens (1001) and hardware errors (WHEA)'
    $critList = [System.Collections.Generic.List[object]]::new()

    $kpProviders = Select-EvdRegisteredProviders -CandidateNames @('Microsoft-Windows-Kernel-Power') -ProviderLookup $sysProviderLookup
    if ((Get-ToolkitItemCount $kpProviders) -gt 0) {
        foreach ($ev in (Invoke-EvdSafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $kpProviders; Id = 41; StartTime = $Since } -Notes $Notes)) {
            if ($null -ne $ev) { $critList.Add($ev) }
        }
    }
    $bcProviders = Select-EvdRegisteredProviders -CandidateNames @('Microsoft-Windows-WER-SystemErrorReporting', 'BugCheck') -ProviderLookup $sysProviderLookup
    if ((Get-ToolkitItemCount $bcProviders) -gt 0) {
        foreach ($ev in (Invoke-EvdSafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $bcProviders; Id = 1001; StartTime = $Since } -Notes $Notes)) {
            if ($null -ne $ev) { $critList.Add($ev) }
        }
    }
    $elProviders = Select-EvdRegisteredProviders -CandidateNames @('EventLog') -ProviderLookup $sysProviderLookup
    if ((Get-ToolkitItemCount $elProviders) -gt 0) {
        foreach ($ev in (Invoke-EvdSafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $elProviders; Id = 6008; StartTime = $Since } -Notes $Notes)) {
            if ($null -ne $ev) { $critList.Add($ev) }
        }
    }

    [object[]]$sysCrit = @($critList | Sort-Object -Property TimeCreated -Descending)
    $sysCritCount = Get-ToolkitItemCount $sysCrit
    $summaryStats['CrashPowerEvents'] = $sysCritCount
    if ($sysCritCount -gt 0) {
        Write-Host ('[ALERT] Found ' + $sysCritCount + ' critical power/reboot/BugCheck event(s):') -ForegroundColor Red
        foreach ($e in $sysCrit) {
            Add-EvdTriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'Crash/Power' -EventRecord $e
        }
        [object[]]$sysCritTop = @($sysCrit | Select-Object -First $(if ($script:DetailLevel -eq 1) { 5 } elseif ($script:DetailLevel -eq 3) { 40 } else { 15 }))
        foreach ($e in $sysCritTop) {
            if ($null -eq $e) { continue }
            $ts = Get-EvdSafeEventTimestamp -EventRecord $e
            $eid = Get-EvdSafeEventId -EventRecord $e
            $pname = Get-EvdSafeProviderName -EventRecord $e
            $msg = Format-EvdEventMessage -EventRecord $e -MaxLength $consoleMsgMax
            Write-Host ('  - [' + $ts + '] ID ' + $eid + ' (' + $pname + '): ' + $msg) -ForegroundColor Yellow
        }
    } elseif ((Get-ToolkitItemCount $kpProviders) -eq 0 -and (Get-ToolkitItemCount $bcProviders) -eq 0 -and (Get-ToolkitItemCount $elProviders) -eq 0) {
        Write-EvdProviderSkip -What 'Kernel-Power / BugCheck / EventLog 6008' -LogName 'System' -Notes $Notes
    } else {
        Write-Host '[PASS] Zero Kernel-Power (41), BugCheck (1001), or Dirty Shutdown (6008) events.' -ForegroundColor Green
    }

    $wheaProviders = Select-EvdRegisteredProviders -CandidateNames @('Microsoft-Windows-WHEA-Logger') -ProviderLookup $sysProviderLookup
    [object[]]$wheaPriority = @()
    [object[]]$wheaAll = @()
    if ((Get-ToolkitItemCount $wheaProviders) -gt 0) {
        $wheaPriority = @(Invoke-EvdSafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $wheaProviders; Id = @(17, 18, 19, 20, 47); StartTime = $Since } -Notes $Notes)
        $wheaAll = @(Invoke-EvdSafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $wheaProviders; Level = @(1, 2, 3); StartTime = $Since } -Notes $Notes)
    }
    foreach ($e in $wheaPriority) {
        Add-EvdTriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'WHEA-Hardware' -EventRecord $e
    }
    foreach ($e in $wheaAll) {
        Add-EvdTriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'WHEA-Hardware' -EventRecord $e
    }
    $wheaPrioCount = Get-ToolkitItemCount $wheaPriority
    $wheaAllCount = Get-ToolkitItemCount $wheaAll
    $summaryStats['WheaPriorityEvents'] = $wheaPrioCount
    $summaryStats['WheaAllWarningErrorEvents'] = $wheaAllCount
    if ($wheaPrioCount -gt 0 -or $wheaAllCount -gt 0) {
        Write-Host ('[WARN] WHEA-Logger recorded ' + $wheaPrioCount + ' priority fault(s) (IDs 17/18/19/20/47) and ' + $wheaAllCount + ' total Warning/Error event(s).') -ForegroundColor Yellow
        [object[]]$wheaTop = @($wheaPriority | Sort-Object -Property TimeCreated -Descending | Select-Object -First $(if ($script:DetailLevel -eq 1) { 3 } elseif ($script:DetailLevel -eq 3) { 25 } else { 8 }))
        foreach ($e in $wheaTop) {
            if ($null -eq $e) { continue }
            $ts = Get-EvdSafeEventTimestamp -EventRecord $e
            $eid = Get-EvdSafeEventId -EventRecord $e
            $msg = Format-EvdEventMessage -EventRecord $e -MaxLength $consoleMsgMax
            Write-Host ('  - [' + $ts + '] WHEA ID ' + $eid + ': ' + $msg) -ForegroundColor Yellow
        }
    } elseif ((Get-ToolkitItemCount $wheaProviders) -eq 0) {
        Write-EvdProviderSkip -What 'WHEA-Logger hardware faults' -LogName 'System' -Notes $Notes
    } else {
        Write-Host '[PASS] Zero WHEA-Logger hardware fault events.' -ForegroundColor Green
    }
    Write-Host ''

    # CHECK 3/6: Storage, NTFS & Disk/NVMe Controller Health
    Enter-EvdStep -Label 'Disk, NTFS and storage controller events (7, 11, 51, 129, 153)'
    $diskCandidates = @('disk', 'ntfs', 'Microsoft-Windows-Ntfs', 'stornvme', 'storahci', 'storvsc', 'volmgr', 'partmgr', 'storsvc', 'vmbus')
    $diskProviders = Select-EvdRegisteredProviders -CandidateNames $diskCandidates -ProviderLookup $sysProviderLookup

    [object[]]$diskPriority = @()
    [object[]]$diskWarnErr = @()
    if ((Get-ToolkitItemCount $diskProviders) -gt 0) {
        $diskPriority = @(Invoke-EvdSafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $diskProviders; Id = @(7, 11, 51, 129, 153); StartTime = $Since } -Notes $Notes)
        $diskWarnErr = @(Invoke-EvdSafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $diskProviders; Level = @(1, 2, 3); StartTime = $Since } -Notes $Notes)
    }

    $diskSeen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $diskCombined = [System.Collections.Generic.List[object]]::new()
    foreach ($e in $diskPriority) {
        Add-EvdTriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'Storage-Priority' -EventRecord $e
        $rk = [string](Get-ToolkitSafeProperty -InputObject $e -PropertyName 'RecordId' -DefaultValue '')
        if ([string]::IsNullOrEmpty($rk) -or $diskSeen.Add($rk)) { if ($null -ne $e) { $diskCombined.Add($e) } }
    }
    foreach ($e in $diskWarnErr) {
        Add-EvdTriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'Storage-Health' -EventRecord $e
        $rk = [string](Get-ToolkitSafeProperty -InputObject $e -PropertyName 'RecordId' -DefaultValue '')
        if ([string]::IsNullOrEmpty($rk) -or $diskSeen.Add($rk)) { if ($null -ne $e) { $diskCombined.Add($e) } }
    }

    [object[]]$diskSorted = @($diskCombined | Sort-Object -Property TimeCreated -Descending)
    $diskPrioCount = Get-ToolkitItemCount $diskPriority
    $diskTotalCount = Get-ToolkitItemCount $diskSorted
    $summaryStats['StoragePriorityEvents'] = $diskPrioCount
    $summaryStats['StorageTotalEvents'] = $diskTotalCount
    if ($diskTotalCount -gt 0) {
        Write-Host ('[WARN] Found ' + $diskTotalCount + ' storage/NTFS event(s) (' + $diskPrioCount + ' priority Disk/NVMe IDs 7/11/51/129/153):') -ForegroundColor Yellow
        [object[]]$diskTop = @($diskSorted | Select-Object -First $(if ($script:DetailLevel -eq 1) { 3 } elseif ($script:DetailLevel -eq 3) { 30 } else { 10 }))
        foreach ($e in $diskTop) {
            if ($null -eq $e) { continue }
            $ts = Get-EvdSafeEventTimestamp -EventRecord $e
            $eid = Get-EvdSafeEventId -EventRecord $e
            $pname = Get-EvdSafeProviderName -EventRecord $e
            $msg = Format-EvdEventMessage -EventRecord $e -MaxLength $consoleMsgMax
            Write-Host ('  - [' + $ts + '] ID ' + $eid + ' (' + $pname + '): ' + $msg) -ForegroundColor Gray
        }
    } elseif ((Get-ToolkitItemCount $diskProviders) -eq 0) {
        Write-EvdProviderSkip -What 'Disk / NTFS / storage controller events' -LogName 'System' -Notes $Notes
    } else {
        Write-Host '[PASS] Zero disk, NTFS, or storage controller warnings/errors.' -ForegroundColor Green
    }
    Write-Host ''

    # CHECK 4/6: Application Crashes, Hangs & WER Buckets
    Enter-EvdStep -Label 'Application crashes (1000), hangs (1002) and error reports (1001)'
    $appFaultProviders = Select-EvdRegisteredProviders -CandidateNames @('Application Error', 'Application Hang') -ProviderLookup $appProviderLookup
    [object[]]$appFaults = @()
    if ((Get-ToolkitItemCount $appFaultProviders) -gt 0) {
        $appFaults = @(Invoke-EvdSafeWinEventQuery -FilterHashtable @{ LogName = 'Application'; ProviderName = $appFaultProviders; Id = @(1000, 1002); StartTime = $Since } -Notes $Notes)
    } else {
        $appFaults = @(Invoke-EvdSafeWinEventQuery -FilterHashtable @{ LogName = 'Application'; Id = @(1000, 1002); StartTime = $Since } -Notes $Notes)
    }

    $werProviders = Select-EvdRegisteredProviders -CandidateNames @('Windows Error Reporting') -ProviderLookup $appProviderLookup
    [object[]]$werEvents = @()
    if ((Get-ToolkitItemCount $werProviders) -gt 0) {
        $werEvents = @(Invoke-EvdSafeWinEventQuery -FilterHashtable @{ LogName = 'Application'; ProviderName = $werProviders; Id = 1001; StartTime = $Since } -Notes $Notes)
    }

    foreach ($e in $appFaults) {
        Add-EvdTriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'AppCrash' -EventRecord $e
    }
    # Preserve up to 500 most recent WER buckets for thorough signature correlation
    [object[]]$werTopExport = @($werEvents | Select-Object -First 500)
    foreach ($e in $werTopExport) {
        Add-EvdTriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'WER-Report' -EventRecord $e
    }

    $appFaultCount = Get-ToolkitItemCount $appFaults
    $werCount = Get-ToolkitItemCount $werEvents
    $summaryStats['AppCrashHangEvents'] = $appFaultCount
    $summaryStats['WerReportEvents'] = $werCount
    if ($appFaultCount -gt 0) {
        Write-Host ('[WARN] Found ' + $appFaultCount + ' Application Error (1000) / Hang (1002) event(s) | WER ID 1001 reports: ' + $werCount) -ForegroundColor Yellow
        [object[]]$appTop = @($appFaults | Sort-Object -Property TimeCreated -Descending | Select-Object -First $(if ($script:DetailLevel -eq 1) { 5 } elseif ($script:DetailLevel -eq 3) { 35 } else { 12 }))
        foreach ($e in $appTop) {
            if ($null -eq $e) { continue }
            $ts = Get-EvdSafeEventTimestamp -EventRecord $e
            $eid = Get-EvdSafeEventId -EventRecord $e
            $pname = Get-EvdSafeProviderName -EventRecord $e
            $msg = Format-EvdEventMessage -EventRecord $e -MaxLength $consoleMsgMax
            Write-Host ('  - [' + $ts + '] ID ' + $eid + ' (' + $pname + '): ' + $msg) -ForegroundColor Gray
        }
    } else {
        Write-Host ('[PASS] Zero Application Error (1000) or Hang (1002) events (WER ID 1001 reports: ' + $werCount + ').') -ForegroundColor Green
    }
    Write-Host ''

    # CHECK 5/6: Windows Update, Setup Servicing & TPM / Secure Boot 2023 Telemetry
    Enter-EvdStep -Label 'Windows Update history, update errors, TPM and Secure Boot 2023'
    [object[]]$wuSys = @()
    [object[]]$wuOp = @()
    [object[]]$setupErrs = @()
    $wuProviders = Select-EvdRegisteredProviders -CandidateNames @('Microsoft-Windows-WindowsUpdateClient') -ProviderLookup $sysProviderLookup
    if ((Get-ToolkitItemCount $wuProviders) -gt 0) {
        $wuSys = @(Invoke-EvdSafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $wuProviders; Level = @(1, 2, 3); StartTime = $Since } -Notes $Notes)
    }
    $wuOp = @(Invoke-EvdSafeWinEventQuery -FilterHashtable @{ LogName = 'Microsoft-Windows-WindowsUpdateClient/Operational'; Level = @(1, 2, 3); StartTime = $Since } -Notes $Notes)
    $setupErrs = @(Invoke-EvdSafeWinEventQuery -FilterHashtable @{ LogName = 'Setup'; Level = @(1, 2, 3); StartTime = $Since } -Notes $Notes)

    [object[]]$wuAll = @($wuSys + $wuOp | Sort-Object -Property TimeCreated -Descending)
    foreach ($e in $wuAll) {
        Add-EvdTriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'WindowsUpdate' -EventRecord $e
    }
    foreach ($e in $setupErrs) {
        Add-EvdTriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'Setup-Servicing' -EventRecord $e
    }

    $tpmProviders = Select-EvdRegisteredProviders -CandidateNames @('Microsoft-Windows-TPM-WMI') -ProviderLookup $sysProviderLookup
    [object[]]$tpmEvents = @()
    $tpmPresent = ((Get-ToolkitItemCount $tpmProviders) -gt 0)
    if ($tpmPresent) {
        $tpmEvents = @(Invoke-EvdSafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $tpmProviders; StartTime = $Since } -Notes $Notes)
        foreach ($e in $tpmEvents) {
            Add-EvdTriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'TPM-WMI' -EventRecord $e
        }
    } else {
        if ($null -ne $Notes) { $Notes.Add('Microsoft-Windows-TPM-WMI provider is not registered on this host (normal on older Windows 10 / VMs without vTPM).') }
    }

    # Secure Boot 2023 state: one read through the shared component (same verdict in every toolkit)
    $sbState = Get-EvdSecureBootState
    $sbEnabled = [string]$sbState.Enabled
    $sbStatus = $(if ([string]::IsNullOrEmpty($sbState.Status)) { 'NotPresent' } else { [string]$sbState.Status })
    $sbCapable = [string]$sbState.Capable
    $sbError = [string]$sbState.ErrorCode

    $wuAllCount = Get-ToolkitItemCount $wuAll
    $setupErrCount = Get-ToolkitItemCount $setupErrs
    $tpmEventsCount = Get-ToolkitItemCount $tpmEvents
    $summaryStats['WindowsUpdateWarnErrEvents'] = $wuAllCount
    $summaryStats['SetupServicingWarnErrEvents'] = $setupErrCount
    $summaryStats['TpmWmiEvents'] = $tpmEventsCount
    $summaryStats['SecureBootEnabled'] = $sbEnabled
    $summaryStats['SecureBootCA2023Status'] = $sbStatus
    $summaryStats['SecureBootCA2023Capable'] = $sbCapable
    $summaryStats['SecureBootCA2023Error'] = $sbError

    # Update & change timeline: the anchor for "it started after an update" troubleshooting
    $updTimeline = Get-ToolkitUpdateTimeline -Since $Since -AllTime:$script:CurrentAllTime -Notes $Notes
    $curOs = $updTimeline.CurrentOs
    $osAge = $(if ($null -ne $curOs.ActiveSince) { ' since ' + $curOs.ActiveSince.ToString('yyyy-MM-dd') + ' (' + [int]((Get-Date) - $curOs.ActiveSince).TotalDays + ' days)' } else { '' })
    Write-Host ('      - Windows version / build               : ' + $curOs.Version + ' (build ' + $curOs.Build + ')' + $osAge) -ForegroundColor White
    $lf = $updTimeline.LastFeature
    if ($null -ne $lf) {
        Write-Host ('      - Last feature update                   : ' + $lf.FromVersion + ' -> ' + $lf.ToVersion + ' on ' + $lf.DateText) -ForegroundColor White
    }
    $lq = $updTimeline.LastQuality
    if ($null -ne $lq) {
        $lqAge = $(if ($null -ne $lq.Date) { ' (' + [int]((Get-Date) - [datetime]$lq.Date).TotalDays + ' days ago)' } else { '' })
        Write-Host ('      - Last quality (cumulative) update      : ' + $(if ($lq.KB) { $lq.KB } else { $lq.Title }) + ' on ' + $lq.DateText + $lqAge) -ForegroundColor White
    }
    $failedUpd = Get-ToolkitItemCount $updTimeline.FailedInWindow
    $drvInWindow = Get-ToolkitItemCount @($updTimeline.Drivers | Where-Object { $null -ne $_.Date -and ($script:CurrentAllTime -or [datetime]$_.Date -ge $Since) })
    Write-Host ('      - Update installs failed in window      : ' + $failedUpd + ' | Driver installs in window: ' + $drvInWindow) -ForegroundColor $(if ($failedUpd -gt 0) { 'Yellow' } else { 'Gray' })
    $summaryStats['UpdateInstallFailuresInWindow'] = $failedUpd
    $summaryStats['DriverInstallsInWindow'] = $drvInWindow
    Write-Host ('      - Windows Update Client Warnings/Errors : ' + $wuAllCount + ' | Setup Log Warn/Err: ' + $setupErrCount) -ForegroundColor $(if ($wuAllCount -gt 0 -or $setupErrCount -gt 0) { 'Yellow' } else { 'Green' })
    if ($tpmPresent) {
        Write-Host ('      - TPM-WMI / Secure Boot Firmware Events : ' + $tpmEventsCount + ' (Enabled=' + $sbEnabled + ', UEFICA2023Status=' + $sbStatus + ', Capable=' + $sbCapable + ')') -ForegroundColor Cyan
    } else {
        Write-Host ('      - TPM-WMI / Secure Boot Firmware Events : Not registered (Enabled=' + $sbEnabled + ', UEFICA2023Status=' + $sbStatus + ')') -ForegroundColor DarkGray
    }
    [object[]]$wuTop = @($wuAll | Select-Object -First $(if ($script:DetailLevel -eq 1) { 3 } elseif ($script:DetailLevel -eq 3) { 25 } else { 8 }))
    foreach ($e in $wuTop) {
        if ($null -eq $e) { continue }
        $ts = Get-EvdSafeEventTimestamp -EventRecord $e
        $eid = Get-EvdSafeEventId -EventRecord $e
        $msg = Format-EvdEventMessage -EventRecord $e -MaxLength $consoleMsgMax
        Write-Host ('  - [' + $ts + '] WU ID ' + $eid + ': ' + $msg) -ForegroundColor Gray
    }
    [object[]]$tpmTop = @($tpmEvents | Sort-Object -Property TimeCreated -Descending | Select-Object -First $(if ($script:DetailLevel -eq 1) { 3 } elseif ($script:DetailLevel -eq 3) { 25 } else { 8 }))
    foreach ($e in $tpmTop) {
        if ($null -eq $e) { continue }
        $ts = Get-EvdSafeEventTimestamp -EventRecord $e
        $eid = Get-EvdSafeEventId -EventRecord $e
        $msg = Format-EvdEventMessage -EventRecord $e -MaxLength $consoleMsgMax
        Write-Host ('  - [' + $ts + '] TPM-WMI ID ' + $eid + ': ' + $msg) -ForegroundColor Gray
    }
    Write-Host ''

    # CHECK 6/6: Top Recurring Providers + Capture General System/Application Critical/Error Events
    Enter-EvdStep -Label 'All System and Application critical and error events'
    [object[]]$sysErrs = @(Invoke-EvdSafeWinEventQuery -FilterHashtable @{ LogName = 'System'; Level = @(1, 2); StartTime = $Since } -Notes $Notes)
    [object[]]$appErrs = @(Invoke-EvdSafeWinEventQuery -FilterHashtable @{ LogName = 'Application'; Level = @(1, 2); StartTime = $Since } -Notes $Notes)

    $suppressedNoiseCount = 0
    $sysAdded = 0
    $appAdded = 0
    # Add non-duplicate, non-benign general Critical/Error events (cap at 1500 per log to keep memory/CSV bounded)
    foreach ($e in @($sysErrs | Select-Object -First 1500)) {
        if ($null -eq $e) { continue }
        $pn = Get-EvdSafeProviderName -EventRecord $e
        $eid = Get-EvdSafeEventId -EventRecord $e
        $lvRaw = Get-ToolkitSafeProperty -InputObject $e -PropertyName 'Level' -DefaultValue 2
        $lvInt = 2
        try { $lvInt = [int](@($lvRaw) | Select-Object -Last 1) } catch { $lvInt = 2 }
        $rawMsg = [string](Get-ToolkitSafeProperty -InputObject $e -PropertyName 'Message' -DefaultValue '')
        if (Test-EvdIsBenignEventNoise -ProviderName $pn -LogName 'System' -EventId $eid -Level $lvInt -Message $rawMsg) {
            $suppressedNoiseCount++
            continue
        }
        $before = Get-ToolkitItemCount $exportedEvents
        Add-EvdTriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'System-CriticalError' -EventRecord $e
        if ((Get-ToolkitItemCount $exportedEvents) -gt $before) { $sysAdded++ }
    }
    foreach ($e in @($appErrs | Select-Object -First 1500)) {
        if ($null -eq $e) { continue }
        $pn = Get-EvdSafeProviderName -EventRecord $e
        $eid = Get-EvdSafeEventId -EventRecord $e
        $lvRaw = Get-ToolkitSafeProperty -InputObject $e -PropertyName 'Level' -DefaultValue 2
        $lvInt = 2
        try { $lvInt = [int](@($lvRaw) | Select-Object -Last 1) } catch { $lvInt = 2 }
        $rawMsg = [string](Get-ToolkitSafeProperty -InputObject $e -PropertyName 'Message' -DefaultValue '')
        if (Test-EvdIsBenignEventNoise -ProviderName $pn -LogName 'Application' -EventId $eid -Level $lvInt -Message $rawMsg) {
            $suppressedNoiseCount++
            continue
        }
        $before = Get-ToolkitItemCount $exportedEvents
        Add-EvdTriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'Application-CriticalError' -EventRecord $e
        if ((Get-ToolkitItemCount $exportedEvents) -gt $before) { $appAdded++ }
    }

    $summaryStats['SystemCriticalErrorTotal'] = (Get-ToolkitItemCount $sysErrs)
    $summaryStats['ApplicationCriticalErrorTotal'] = (Get-ToolkitItemCount $appErrs)
    $summaryStats['GeneralErrorsAddedToTriage'] = ($sysAdded + $appAdded)
    $summaryStats['BenignNoiseSuppressed'] = $suppressedNoiseCount

    [object[]]$topSys = @($sysErrs | Group-Object -Property ProviderName | Sort-Object -Property Count -Descending | Select-Object -First 10)
    [object[]]$topApp = @($appErrs | Group-Object -Property ProviderName | Sort-Object -Property Count -Descending | Select-Object -First 10)

    $topProviderRecords = [System.Collections.Generic.List[object]]::new()
    if ((Get-ToolkitItemCount $topSys) -gt 0) {
        Write-Host ('      Top System Critical/Error Providers (Total=' + (Get-ToolkitItemCount $sysErrs) + ', +' + $sysAdded + ' added to triage):') -ForegroundColor White
        $shown = 0
        foreach ($g in $topSys) {
            if ($null -eq $g) { continue }
            $gName = [string](Get-ToolkitSafeProperty -InputObject $g -PropertyName 'Name' -DefaultValue 'Unknown')
            $gCount = [int](Get-ToolkitSafeProperty -InputObject $g -PropertyName 'Count' -DefaultValue 0)
            $topProviderRecords.Add([PSCustomObject]@{ LogName = 'System'; ProviderName = $gName; CriticalErrorCount = $gCount })
            $shown++
            if ($shown -le 5 -or $script:DetailLevel -eq 3) {
                Write-Host ('        * ' + $gName + ' : ' + $gCount + ' event(s)') -ForegroundColor Yellow
            }
        }
    } else {
        Write-Host '      Top System Critical/Error Providers: None' -ForegroundColor Green
    }

    if ((Get-ToolkitItemCount $topApp) -gt 0) {
        Write-Host ('      Top Application Critical/Error Providers (Total=' + (Get-ToolkitItemCount $appErrs) + ', +' + $appAdded + ' added to triage):') -ForegroundColor White
        $shown = 0
        foreach ($g in $topApp) {
            if ($null -eq $g) { continue }
            $gName = [string](Get-ToolkitSafeProperty -InputObject $g -PropertyName 'Name' -DefaultValue 'Unknown')
            $gCount = [int](Get-ToolkitSafeProperty -InputObject $g -PropertyName 'Count' -DefaultValue 0)
            $topProviderRecords.Add([PSCustomObject]@{ LogName = 'Application'; ProviderName = $gName; CriticalErrorCount = $gCount })
            $shown++
            if ($shown -le 5 -or $script:DetailLevel -eq 3) {
                Write-Host ('        * ' + $gName + ' : ' + $gCount + ' event(s)') -ForegroundColor Yellow
            }
        }
    } else {
        Write-Host '      Top Application Critical/Error Providers: None' -ForegroundColor Green
    }
    if ($suppressedNoiseCount -gt 0) {
        Write-Host ('      Benign Noise Suppressed (DCOM 10016 / SPP) : ' + $suppressedNoiseCount + ' event(s)') -ForegroundColor DarkGray
    }
    Write-Host ''

    Show-EvdTerminalOnlyErrorTranslations -Events @($exportedEvents.ToArray())

    $correlation = Get-EvdChangeCorrelation -Events @($exportedEvents.ToArray()) -Timeline $updTimeline -Since $Since
    if ((Get-ToolkitItemCount $correlation.Linked) -gt 0) {
        Write-Host '[CHANGE] Problems that started within 72 hours after an update or driver install (time match, not proof):' -ForegroundColor Magenta
        foreach ($lk in @($correlation.Linked | Select-Object -First $(if ($script:DetailLevel -eq 3) { 25 } else { 5 }))) {
            $nc = @($lk.NearbyChanges)[0]
            $hrs = [math]::Round(($lk.FirstSeen - $nc.Date).TotalHours, 1)
            Write-Host ('  - ' + $lk.Signature + ' (x' + $lk.Count + ') first seen ' + $lk.FirstSeen.ToString('yyyy-MM-dd HH:mm') + ', ' + $hrs + 'h after: ' + $nc.Label) -ForegroundColor Magenta
        }
        Write-Host ''
    }

    return [PSCustomObject]@{
        Blocked              = $false
        ExitCode             = 0
        Events               = $exportedEvents
        Stats                = $summaryStats
        TopProviders         = @($topProviderRecords.ToArray())
        SuppressedNoiseCount = $suppressedNoiseCount
        UpdateTimeline       = $updTimeline
        Correlation          = $correlation
    }
}

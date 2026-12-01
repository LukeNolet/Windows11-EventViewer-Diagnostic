# Invoke-EventTriagePipeline.ps1 -- Module 4: Six-Stage Event Viewer Triage Engine
# Version: 2.5.0 (Extracted from standalone Invoke-EventViewerDiagnostics.cmd)
# Encoding: Pure 7-bit ASCII, strict CRLF, zero BOM. Dot-source in PowerShell 5.1+ / 7.x.
Set-StrictMode -Version 2.0

# ============================================================================
# MODULE 4: SIX-STAGE EVENT VIEWER TRIAGE ENGINE (WINDOWS 11 25H2+)
# ============================================================================
function Invoke-EventTriagePipeline {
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
    $exportedEvents = New-Object System.Collections.Generic.List[object]
    $dedupKeys = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $summaryStats = [ordered]@{}
    $consoleMsgMax = $(if ($script:DetailLevel -eq 3) { 0 } elseif ($script:DetailLevel -eq 1) { 90 } else { 180 })

    Set-TerminalProgress -State 1 -Percent 10
    Write-Host '[CHECK 1/6] Verifying Windows Event Log service (EventLog) & OS context...' -ForegroundColor Cyan
    $svc = Get-Service -Name 'EventLog' -ErrorAction SilentlyContinue
    if ($null -eq $svc -or $svc.Status -ne 'Running') {
        Write-Host '[BLOCKED] Windows Event Log service (EventLog) is not running.' -ForegroundColor Red
        Set-TerminalProgress -State 2 -Percent 100
        return [PSCustomObject]@{ Blocked = $true; ExitCode = 2; Events = $exportedEvents; Stats = $summaryStats; TopProviders = @(); SuppressedNoiseCount = 0 }
    }
    $relText = $(if ($HostInfo.ReleaseDisplay -ne 'Unknown') { (' ' + $HostInfo.ReleaseDisplay) } else { '' })
    $lbLabel = $(if ($script:CurrentAllTime) { 'AllTime' } else { ($LookbackHours.ToString() + 'h') })
    Write-Host ('[PASS] EventLog Running | ' + $HostInfo.Caption + $relText + ' (Build ' + $HostInfo.FullBuild + ')') -ForegroundColor Green
    Write-Host ('       Engine: ' + $env:PS_ENGINE + ' (' + $HostInfo.PowerShellVersion + ') | Host: ' + $HostInfo.HostTerminal + ' | Uptime: ' + $HostInfo.UptimeHours + 'h | Lookback: ' + $lbLabel + ' | Detail: Level ' + $script:DetailLevel) -ForegroundColor Gray
    Write-Host ''

    $sysProviderLookup = Get-LogProviderLookup -LogName 'System'
    $appProviderLookup = Get-LogProviderLookup -LogName 'Application'

    # CHECK 2/6: Unexpected Shutdowns, BugChecks & WHEA
    Set-TerminalProgress -State 1 -Percent 22
    Write-Host '[CHECK 2/6] Auditing Unexpected Shutdowns (41/6008), BugChecks (1001) & WHEA Faults (17/18/19/20/47)...' -ForegroundColor Cyan
    $critList = New-Object System.Collections.Generic.List[object]

    $kpProviders = Select-RegisteredProviders -CandidateNames @('Microsoft-Windows-Kernel-Power') -ProviderLookup $sysProviderLookup
    if ((Get-ItemCount $kpProviders) -gt 0) {
        foreach ($ev in (Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $kpProviders; Id = 41; StartTime = $Since } -Notes $Notes)) {
            if ($null -ne $ev) { $critList.Add($ev) }
        }
    }
    $bcProviders = Select-RegisteredProviders -CandidateNames @('Microsoft-Windows-WER-SystemErrorReporting', 'BugCheck') -ProviderLookup $sysProviderLookup
    if ((Get-ItemCount $bcProviders) -gt 0) {
        foreach ($ev in (Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $bcProviders; Id = 1001; StartTime = $Since } -Notes $Notes)) {
            if ($null -ne $ev) { $critList.Add($ev) }
        }
    }
    $elProviders = Select-RegisteredProviders -CandidateNames @('EventLog') -ProviderLookup $sysProviderLookup
    if ((Get-ItemCount $elProviders) -gt 0) {
        foreach ($ev in (Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $elProviders; Id = 6008; StartTime = $Since } -Notes $Notes)) {
            if ($null -ne $ev) { $critList.Add($ev) }
        }
    }

    [object[]]$sysCrit = @($critList | Sort-Object -Property TimeCreated -Descending)
    $sysCritCount = Get-ItemCount $sysCrit
    $summaryStats['CrashPowerEvents'] = $sysCritCount
    if ($sysCritCount -gt 0) {
        Write-Host ('[ALERT] Found ' + $sysCritCount + ' critical power/reboot/BugCheck event(s):') -ForegroundColor Red
        foreach ($e in $sysCrit) {
            Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'Crash/Power' -EventRecord $e
        }
        [object[]]$sysCritTop = @($sysCrit | Select-Object -First $(if ($script:DetailLevel -eq 1) { 5 } elseif ($script:DetailLevel -eq 3) { 40 } else { 15 }))
        foreach ($e in $sysCritTop) {
            if ($null -eq $e) { continue }
            $ts = Get-SafeEventTimestamp -EventRecord $e
            $eid = Get-SafeEventId -EventRecord $e
            $pname = Get-SafeProviderName -EventRecord $e
            $msg = Format-EventMessage -EventRecord $e -MaxLength $consoleMsgMax
            Write-Host ('  - [' + $ts + '] ID ' + $eid + ' (' + $pname + '): ' + $msg) -ForegroundColor Yellow
        }
    } elseif ((Get-ItemCount $kpProviders) -eq 0 -and (Get-ItemCount $bcProviders) -eq 0 -and (Get-ItemCount $elProviders) -eq 0) {
        Write-ProviderSkip -What 'Kernel-Power / BugCheck / EventLog 6008' -LogName 'System' -Notes $Notes
    } else {
        Write-Host '[PASS] Zero Kernel-Power (41), BugCheck (1001), or Dirty Shutdown (6008) events.' -ForegroundColor Green
    }

    $wheaProviders = Select-RegisteredProviders -CandidateNames @('Microsoft-Windows-WHEA-Logger') -ProviderLookup $sysProviderLookup
    [object[]]$wheaPriority = @()
    [object[]]$wheaAll = @()
    if ((Get-ItemCount $wheaProviders) -gt 0) {
        $wheaPriority = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $wheaProviders; Id = @(17, 18, 19, 20, 47); StartTime = $Since } -Notes $Notes)
        $wheaAll = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $wheaProviders; Level = @(1, 2, 3); StartTime = $Since } -Notes $Notes)
    }
    foreach ($e in $wheaPriority) {
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'WHEA-Hardware' -EventRecord $e
    }
    foreach ($e in $wheaAll) {
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'WHEA-Hardware' -EventRecord $e
    }
    $wheaPrioCount = Get-ItemCount $wheaPriority
    $wheaAllCount = Get-ItemCount $wheaAll
    $summaryStats['WheaPriorityEvents'] = $wheaPrioCount
    $summaryStats['WheaAllWarningErrorEvents'] = $wheaAllCount
    if ($wheaPrioCount -gt 0 -or $wheaAllCount -gt 0) {
        Write-Host ('[WARN] WHEA-Logger recorded ' + $wheaPrioCount + ' priority fault(s) (IDs 17/18/19/20/47) and ' + $wheaAllCount + ' total Warning/Error event(s).') -ForegroundColor Yellow
        [object[]]$wheaTop = @($wheaPriority | Sort-Object -Property TimeCreated -Descending | Select-Object -First $(if ($script:DetailLevel -eq 1) { 3 } elseif ($script:DetailLevel -eq 3) { 25 } else { 8 }))
        foreach ($e in $wheaTop) {
            if ($null -eq $e) { continue }
            $ts = Get-SafeEventTimestamp -EventRecord $e
            $eid = Get-SafeEventId -EventRecord $e
            $msg = Format-EventMessage -EventRecord $e -MaxLength $consoleMsgMax
            Write-Host ('  - [' + $ts + '] WHEA ID ' + $eid + ': ' + $msg) -ForegroundColor Yellow
        }
    } elseif ((Get-ItemCount $wheaProviders) -eq 0) {
        Write-ProviderSkip -What 'WHEA-Logger hardware faults' -LogName 'System' -Notes $Notes
    } else {
        Write-Host '[PASS] Zero WHEA-Logger hardware fault events.' -ForegroundColor Green
    }
    Write-Host ''

    # CHECK 3/6: Storage, NTFS & Disk/NVMe Controller Health
    Set-TerminalProgress -State 1 -Percent 34
    Write-Host '[CHECK 3/6] Auditing Storage, NTFS & Disk/NVMe Controller Health (IDs 7/11/51/129/153 + Warnings/Errors)...' -ForegroundColor Cyan
    $diskCandidates = @('disk', 'ntfs', 'Microsoft-Windows-Ntfs', 'stornvme', 'storahci', 'storvsc', 'volmgr', 'partmgr', 'storsvc', 'vmbus')
    $diskProviders = Select-RegisteredProviders -CandidateNames $diskCandidates -ProviderLookup $sysProviderLookup

    [object[]]$diskPriority = @()
    [object[]]$diskWarnErr = @()
    if ((Get-ItemCount $diskProviders) -gt 0) {
        $diskPriority = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $diskProviders; Id = @(7, 11, 51, 129, 153); StartTime = $Since } -Notes $Notes)
        $diskWarnErr = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $diskProviders; Level = @(1, 2, 3); StartTime = $Since } -Notes $Notes)
    }

    $diskSeen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $diskCombined = New-Object System.Collections.Generic.List[object]
    foreach ($e in $diskPriority) {
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'Storage-Priority' -EventRecord $e
        $rk = [string](Get-SafeProperty -InputObject $e -PropertyName 'RecordId' -DefaultValue '')
        if ([string]::IsNullOrEmpty($rk) -or $diskSeen.Add($rk)) { if ($null -ne $e) { $diskCombined.Add($e) } }
    }
    foreach ($e in $diskWarnErr) {
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'Storage-Health' -EventRecord $e
        $rk = [string](Get-SafeProperty -InputObject $e -PropertyName 'RecordId' -DefaultValue '')
        if ([string]::IsNullOrEmpty($rk) -or $diskSeen.Add($rk)) { if ($null -ne $e) { $diskCombined.Add($e) } }
    }

    [object[]]$diskSorted = @($diskCombined | Sort-Object -Property TimeCreated -Descending)
    $diskPrioCount = Get-ItemCount $diskPriority
    $diskTotalCount = Get-ItemCount $diskSorted
    $summaryStats['StoragePriorityEvents'] = $diskPrioCount
    $summaryStats['StorageTotalEvents'] = $diskTotalCount
    if ($diskTotalCount -gt 0) {
        Write-Host ('[WARN] Found ' + $diskTotalCount + ' storage/NTFS event(s) (' + $diskPrioCount + ' priority Disk/NVMe IDs 7/11/51/129/153):') -ForegroundColor Yellow
        [object[]]$diskTop = @($diskSorted | Select-Object -First $(if ($script:DetailLevel -eq 1) { 3 } elseif ($script:DetailLevel -eq 3) { 30 } else { 10 }))
        foreach ($e in $diskTop) {
            if ($null -eq $e) { continue }
            $ts = Get-SafeEventTimestamp -EventRecord $e
            $eid = Get-SafeEventId -EventRecord $e
            $pname = Get-SafeProviderName -EventRecord $e
            $msg = Format-EventMessage -EventRecord $e -MaxLength $consoleMsgMax
            Write-Host ('  - [' + $ts + '] ID ' + $eid + ' (' + $pname + '): ' + $msg) -ForegroundColor Gray
        }
    } elseif ((Get-ItemCount $diskProviders) -eq 0) {
        Write-ProviderSkip -What 'Disk / NTFS / storage controller events' -LogName 'System' -Notes $Notes
    } else {
        Write-Host '[PASS] Zero disk, NTFS, or storage controller warnings/errors.' -ForegroundColor Green
    }
    Write-Host ''

    # CHECK 4/6: Application Crashes, Hangs & WER Buckets
    Set-TerminalProgress -State 1 -Percent 46
    Write-Host '[CHECK 4/6] Auditing Application Crashes (1000), Hangs (1002) & WER Buckets (1001)...' -ForegroundColor Cyan
    $appFaultProviders = Select-RegisteredProviders -CandidateNames @('Application Error', 'Application Hang') -ProviderLookup $appProviderLookup
    [object[]]$appFaults = @()
    if ((Get-ItemCount $appFaultProviders) -gt 0) {
        $appFaults = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'Application'; ProviderName = $appFaultProviders; Id = @(1000, 1002); StartTime = $Since } -Notes $Notes)
    } else {
        $appFaults = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'Application'; Id = @(1000, 1002); StartTime = $Since } -Notes $Notes)
    }

    $werProviders = Select-RegisteredProviders -CandidateNames @('Windows Error Reporting') -ProviderLookup $appProviderLookup
    [object[]]$werEvents = @()
    if ((Get-ItemCount $werProviders) -gt 0) {
        $werEvents = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'Application'; ProviderName = $werProviders; Id = 1001; StartTime = $Since } -Notes $Notes)
    }

    foreach ($e in $appFaults) {
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'AppCrash' -EventRecord $e
    }
    # Preserve up to 500 most recent WER buckets for thorough signature correlation
    [object[]]$werTopExport = @($werEvents | Select-Object -First 500)
    foreach ($e in $werTopExport) {
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'WER-Report' -EventRecord $e
    }

    $appFaultCount = Get-ItemCount $appFaults
    $werCount = Get-ItemCount $werEvents
    $summaryStats['AppCrashHangEvents'] = $appFaultCount
    $summaryStats['WerReportEvents'] = $werCount
    if ($appFaultCount -gt 0) {
        Write-Host ('[WARN] Found ' + $appFaultCount + ' Application Error (1000) / Hang (1002) event(s) | WER ID 1001 reports: ' + $werCount) -ForegroundColor Yellow
        [object[]]$appTop = @($appFaults | Sort-Object -Property TimeCreated -Descending | Select-Object -First $(if ($script:DetailLevel -eq 1) { 5 } elseif ($script:DetailLevel -eq 3) { 35 } else { 12 }))
        foreach ($e in $appTop) {
            if ($null -eq $e) { continue }
            $ts = Get-SafeEventTimestamp -EventRecord $e
            $eid = Get-SafeEventId -EventRecord $e
            $pname = Get-SafeProviderName -EventRecord $e
            $msg = Format-EventMessage -EventRecord $e -MaxLength $consoleMsgMax
            Write-Host ('  - [' + $ts + '] ID ' + $eid + ' (' + $pname + '): ' + $msg) -ForegroundColor Gray
        }
    } else {
        Write-Host ('[PASS] Zero Application Error (1000) or Hang (1002) events (WER ID 1001 reports: ' + $werCount + ').') -ForegroundColor Green
    }
    Write-Host ''

    # CHECK 5/6: Windows Update, Setup Servicing & TPM / Secure Boot 2023 Telemetry
    Set-TerminalProgress -State 1 -Percent 56
    Write-Host '[CHECK 5/6] Auditing Windows Update, Setup Servicing & TPM / Secure Boot 2023 Telemetry...' -ForegroundColor Cyan
    [object[]]$wuSys = @()
    [object[]]$wuOp = @()
    [object[]]$setupErrs = @()
    $wuProviders = Select-RegisteredProviders -CandidateNames @('Microsoft-Windows-WindowsUpdateClient') -ProviderLookup $sysProviderLookup
    if ((Get-ItemCount $wuProviders) -gt 0) {
        $wuSys = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $wuProviders; Level = @(1, 2, 3); StartTime = $Since } -Notes $Notes)
    }
    $wuOp = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'Microsoft-Windows-WindowsUpdateClient/Operational'; Level = @(1, 2, 3); StartTime = $Since } -Notes $Notes)
    $setupErrs = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'Setup'; Level = @(1, 2, 3); StartTime = $Since } -Notes $Notes)

    [object[]]$wuAll = @($wuSys + $wuOp | Sort-Object -Property TimeCreated -Descending)
    foreach ($e in $wuAll) {
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'WindowsUpdate' -EventRecord $e
    }
    foreach ($e in $setupErrs) {
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'Setup-Servicing' -EventRecord $e
    }

    $tpmProviders = Select-RegisteredProviders -CandidateNames @('Microsoft-Windows-TPM-WMI') -ProviderLookup $sysProviderLookup
    [object[]]$tpmEvents = @()
    $tpmPresent = ((Get-ItemCount $tpmProviders) -gt 0)
    if ($tpmPresent) {
        $tpmEvents = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $tpmProviders; StartTime = $Since } -Notes $Notes)
        foreach ($e in $tpmEvents) {
            Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'TPM-WMI' -EventRecord $e
        }
    } else {
        if ($null -ne $Notes) { $Notes.Add('Microsoft-Windows-TPM-WMI provider is not registered on this host (normal on VMs without vTPM).') }
    }

    $sbEnabled = 'Unknown'
    $sbStatus = 'NotPresent'
    $sbCapable = ''
    $sbError = ''
    try {
        $sbStatePath = 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State'
        if (Test-Path -LiteralPath $sbStatePath) {
            $sbSt = Get-ItemProperty -LiteralPath $sbStatePath -ErrorAction Stop
            $sbEnabled = [string](Get-SafeProperty -InputObject $sbSt -PropertyName 'UEFISecureBootEnabled' -DefaultValue 'Unknown')
        }
        $sbPath = 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\Servicing'
        if (Test-Path -LiteralPath $sbPath) {
            $sbReg = Get-ItemProperty -LiteralPath $sbPath -ErrorAction Stop
            $sbStatus = [string](Get-SafeProperty -InputObject $sbReg -PropertyName 'UEFICA2023Status' -DefaultValue 'NotPresent')
            $sbCapable = [string](Get-SafeProperty -InputObject $sbReg -PropertyName 'WindowsUEFICA2023Capable' -DefaultValue '')
            $sbError = [string](Get-SafeProperty -InputObject $sbReg -PropertyName 'UEFICA2023Error' -DefaultValue '')
        }
    } catch {
        $sbStatus = 'Unavailable'
    }

    $wuAllCount = Get-ItemCount $wuAll
    $setupErrCount = Get-ItemCount $setupErrs
    $tpmEventsCount = Get-ItemCount $tpmEvents
    $summaryStats['WindowsUpdateWarnErrEvents'] = $wuAllCount
    $summaryStats['SetupServicingWarnErrEvents'] = $setupErrCount
    $summaryStats['TpmWmiEvents'] = $tpmEventsCount
    $summaryStats['SecureBootEnabled'] = $sbEnabled
    $summaryStats['SecureBootCA2023Status'] = $sbStatus
    $summaryStats['SecureBootCA2023Capable'] = $sbCapable
    $summaryStats['SecureBootCA2023Error'] = $sbError

    Write-Host ('      - Windows Update Client Warnings/Errors : ' + $wuAllCount + ' | Setup Log Warn/Err: ' + $setupErrCount) -ForegroundColor $(if ($wuAllCount -gt 0 -or $setupErrCount -gt 0) { 'Yellow' } else { 'Green' })
    if ($tpmPresent) {
        Write-Host ('      - TPM-WMI / Secure Boot Firmware Events : ' + $tpmEventsCount + ' (Enabled=' + $sbEnabled + ', UEFICA2023Status=' + $sbStatus + ', Capable=' + $sbCapable + ')') -ForegroundColor Cyan
    } else {
        Write-Host ('      - TPM-WMI / Secure Boot Firmware Events : Not registered (Enabled=' + $sbEnabled + ', UEFICA2023Status=' + $sbStatus + ')') -ForegroundColor DarkGray
    }
    [object[]]$wuTop = @($wuAll | Select-Object -First $(if ($script:DetailLevel -eq 1) { 3 } elseif ($script:DetailLevel -eq 3) { 25 } else { 8 }))
    foreach ($e in $wuTop) {
        if ($null -eq $e) { continue }
        $ts = Get-SafeEventTimestamp -EventRecord $e
        $eid = Get-SafeEventId -EventRecord $e
        $msg = Format-EventMessage -EventRecord $e -MaxLength $consoleMsgMax
        Write-Host ('  - [' + $ts + '] WU ID ' + $eid + ': ' + $msg) -ForegroundColor Gray
    }
    [object[]]$tpmTop = @($tpmEvents | Sort-Object -Property TimeCreated -Descending | Select-Object -First $(if ($script:DetailLevel -eq 1) { 3 } elseif ($script:DetailLevel -eq 3) { 25 } else { 8 }))
    foreach ($e in $tpmTop) {
        if ($null -eq $e) { continue }
        $ts = Get-SafeEventTimestamp -EventRecord $e
        $eid = Get-SafeEventId -EventRecord $e
        $msg = Format-EventMessage -EventRecord $e -MaxLength $consoleMsgMax
        Write-Host ('  - [' + $ts + '] TPM-WMI ID ' + $eid + ': ' + $msg) -ForegroundColor Gray
    }
    Write-Host ''

    # CHECK 6/6: Top Recurring Providers + Capture General System/Application Critical/Error Events
    Set-TerminalProgress -State 1 -Percent 66
    Write-Host '[CHECK 6/6] Auditing All System & Application Critical/Error Events & Top Providers...' -ForegroundColor Cyan
    [object[]]$sysErrs = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; Level = @(1, 2); StartTime = $Since } -Notes $Notes)
    [object[]]$appErrs = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'Application'; Level = @(1, 2); StartTime = $Since } -Notes $Notes)

    $suppressedNoiseCount = 0
    $sysAdded = 0
    $appAdded = 0
    # Add non-duplicate, non-benign general Critical/Error events (cap at 1500 per log to keep memory/CSV bounded)
    foreach ($e in @($sysErrs | Select-Object -First 1500)) {
        if ($null -eq $e) { continue }
        $pn = Get-SafeProviderName -EventRecord $e
        $eid = Get-SafeEventId -EventRecord $e
        $lvRaw = Get-SafeProperty -InputObject $e -PropertyName 'Level' -DefaultValue 2
        $lvInt = 2
        try { $lvInt = [int](@($lvRaw) | Select-Object -Last 1) } catch { $lvInt = 2 }
        $rawMsg = [string](Get-SafeProperty -InputObject $e -PropertyName 'Message' -DefaultValue '')
        if (Test-IsBenignEventNoise -ProviderName $pn -LogName 'System' -EventId $eid -Level $lvInt -Message $rawMsg) {
            $suppressedNoiseCount++
            continue
        }
        $before = Get-ItemCount $exportedEvents
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'System-CriticalError' -EventRecord $e
        if ((Get-ItemCount $exportedEvents) -gt $before) { $sysAdded++ }
    }
    foreach ($e in @($appErrs | Select-Object -First 1500)) {
        if ($null -eq $e) { continue }
        $pn = Get-SafeProviderName -EventRecord $e
        $eid = Get-SafeEventId -EventRecord $e
        $lvRaw = Get-SafeProperty -InputObject $e -PropertyName 'Level' -DefaultValue 2
        $lvInt = 2
        try { $lvInt = [int](@($lvRaw) | Select-Object -Last 1) } catch { $lvInt = 2 }
        $rawMsg = [string](Get-SafeProperty -InputObject $e -PropertyName 'Message' -DefaultValue '')
        if (Test-IsBenignEventNoise -ProviderName $pn -LogName 'Application' -EventId $eid -Level $lvInt -Message $rawMsg) {
            $suppressedNoiseCount++
            continue
        }
        $before = Get-ItemCount $exportedEvents
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'Application-CriticalError' -EventRecord $e
        if ((Get-ItemCount $exportedEvents) -gt $before) { $appAdded++ }
    }

    $summaryStats['SystemCriticalErrorTotal'] = (Get-ItemCount $sysErrs)
    $summaryStats['ApplicationCriticalErrorTotal'] = (Get-ItemCount $appErrs)
    $summaryStats['GeneralErrorsAddedToTriage'] = ($sysAdded + $appAdded)
    $summaryStats['BenignNoiseSuppressed'] = $suppressedNoiseCount

    [object[]]$topSys = @($sysErrs | Group-Object -Property ProviderName | Sort-Object -Property Count -Descending | Select-Object -First 10)
    [object[]]$topApp = @($appErrs | Group-Object -Property ProviderName | Sort-Object -Property Count -Descending | Select-Object -First 10)

    $topProviderRecords = New-Object System.Collections.Generic.List[object]
    if ((Get-ItemCount $topSys) -gt 0) {
        Write-Host ('      Top System Critical/Error Providers (Total=' + (Get-ItemCount $sysErrs) + ', +' + $sysAdded + ' added to triage):') -ForegroundColor White
        $shown = 0
        foreach ($g in $topSys) {
            if ($null -eq $g) { continue }
            $gName = [string](Get-SafeProperty -InputObject $g -PropertyName 'Name' -DefaultValue 'Unknown')
            $gCount = [int](Get-SafeProperty -InputObject $g -PropertyName 'Count' -DefaultValue 0)
            $topProviderRecords.Add([PSCustomObject]@{ LogName = 'System'; ProviderName = $gName; CriticalErrorCount = $gCount })
            $shown++
            if ($shown -le 5 -or $script:DetailLevel -eq 3) {
                Write-Host ('        * ' + $gName + ' : ' + $gCount + ' event(s)') -ForegroundColor Yellow
            }
        }
    } else {
        Write-Host '      Top System Critical/Error Providers: None' -ForegroundColor Green
    }

    if ((Get-ItemCount $topApp) -gt 0) {
        Write-Host ('      Top Application Critical/Error Providers (Total=' + (Get-ItemCount $appErrs) + ', +' + $appAdded + ' added to triage):') -ForegroundColor White
        $shown = 0
        foreach ($g in $topApp) {
            if ($null -eq $g) { continue }
            $gName = [string](Get-SafeProperty -InputObject $g -PropertyName 'Name' -DefaultValue 'Unknown')
            $gCount = [int](Get-SafeProperty -InputObject $g -PropertyName 'Count' -DefaultValue 0)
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

    Show-TerminalOnlyErrorTranslations -Events @($exportedEvents.ToArray())

    return [PSCustomObject]@{
        Blocked              = $false
        ExitCode             = 0
        Events               = $exportedEvents
        Stats                = $summaryStats
        TopProviders         = @($topProviderRecords.ToArray())
        SuppressedNoiseCount = $suppressedNoiseCount
    }
}

# Write-UnifiedAiDiagnosticReport.ps1 -- Module 7: Unified 17-Section AI Forensic Diagnostic Dossier
# Version: 2.5.0 (Extracted from standalone Invoke-EventViewerDiagnostics.cmd)
# Encoding: Pure 7-bit ASCII, strict CRLF, zero BOM. Dot-source in PowerShell 5.1+ / 7.x.
Set-StrictMode -Version 2.0

# ============================================================================
# MODULE 7: UNIFIED MAXIMUM-DETAIL AI FORENSIC DIAGNOSTIC DOSSIER
# ============================================================================
function Write-UnifiedAiDiagnosticReport {
    param(
        [Parameter(Mandatory = $true)]
        $Triage,
        [Parameter(Mandatory = $true)]
        $HostInfo,
        [Parameter(Mandatory = $true)]
        $SystemProfile,
        [Parameter(Mandatory = $true)]
        $CompanionData,
        [Parameter(Mandatory = $false)]
        [object[]]$EvtxManifest = @(),
        [Parameter(Mandatory = $true)]
        [datetime]$Since,
        [Parameter(Mandatory = $true)]
        [int]$LookbackHours,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]]$Notes,
        [Parameter(Mandatory = $true)]
        [string]$PrimaryOutputPath,
        [Parameter(Mandatory = $false)]
        [string]$SecondaryOutputPath = ''
    )

    Set-TerminalProgress -State 1 -Percent 95
    if (-not [string]::IsNullOrWhiteSpace($SecondaryOutputPath)) {
        Write-Host '[BUNDLE 3/4] Generating 17-section AI Forensic Diagnostic Dossier (ZIP + sidecar)...' -ForegroundColor Cyan
    } else {
        Write-Host '[AI DOSSIER] Generating 17-section AI Forensic Diagnostic Dossier (sidecar)...' -ForegroundColor Cyan
    }

    [object[]]$evList = @()
    if ($null -ne $Triage -and $null -ne $Triage.Events) { $evList = @($Triage.Events) }
    $statsMap = $(if ($null -ne $Triage -and $null -ne $Triage.Stats) { $Triage.Stats } else { [ordered]@{} })
    [object[]]$topProvs = $(if ($null -ne $Triage -and $null -ne $Triage.TopProviders) { @($Triage.TopProviders) } else { @() })
    $suppressedCount = [int](Get-SafeProperty -InputObject $Triage -PropertyName 'SuppressedNoiseCount' -DefaultValue 0)

    $critCount = 0; $errCount = 0; $warnCount = 0; $infoCount = 0
    $p0Count = 0; $p1Count = 0; $p2Count = 0; $p3Count = 0
    foreach ($evItem in $evList) {
        $lv = [string](Get-SafeProperty -InputObject $evItem -PropertyName 'Level' -DefaultValue '')
        if ($lv -match '^(1|Critical|Level 1)$') { $critCount++ }
        elseif ($lv -match '^(2|Error|Level 2)$') { $errCount++ }
        elseif ($lv -match '^(3|Warning|Level 3)$') { $warnCount++ }
        else { $infoCount++ }

        $scVal = [int](Get-SafeProperty -InputObject $evItem -PropertyName 'ImportanceScore' -DefaultValue 2)
        if ($scVal -ge 5) { $p0Count++ }
        elseif ($scVal -eq 4) { $p1Count++ }
        elseif ($scVal -eq 3) { $p2Count++ }
        else { $p3Count++ }
    }

    $kpCount = $(if ($statsMap.Contains('CrashPowerEvents')) { [int]$statsMap['CrashPowerEvents'] } else { 0 })
    $wheaCount = $(if ($statsMap.Contains('WheaPriorityEvents')) { [int]$statsMap['WheaPriorityEvents'] } else { 0 })
    $storCount = $(if ($statsMap.Contains('StoragePriorityEvents')) { [int]$statsMap['StoragePriorityEvents'] } else { 0 })
    $appCount = $(if ($statsMap.Contains('AppCrashHangEvents')) { [int]$statsMap['AppCrashHangEvents'] } else { 0 })
    $wuCount = $(if ($statsMap.Contains('WindowsUpdateWarnErrEvents')) { [int]$statsMap['WindowsUpdateWarnErrEvents'] } else { 0 })
    $setupCount = $(if ($statsMap.Contains('SetupServicingWarnErrEvents')) { [int]$statsMap['SetupServicingWarnErrEvents'] } else { 0 })
    $tpmCount = $(if ($statsMap.Contains('TpmWmiEvents')) { [int]$statsMap['TpmWmiEvents'] } else { 0 })
    $sysErrTotal = $(if ($statsMap.Contains('SystemCriticalErrorTotal')) { [int]$statsMap['SystemCriticalErrorTotal'] } else { 0 })
    $appErrTotal = $(if ($statsMap.Contains('ApplicationCriticalErrorTotal')) { [int]$statsMap['ApplicationCriticalErrorTotal'] } else { 0 })

    $sbObj = $CompanionData.SecureBoot
    $sbEnabled = [string](Get-SafeProperty -InputObject $sbObj -PropertyName 'UEFISecureBootEnabled' -DefaultValue 'Unknown')
    $sbStatus = [string](Get-SafeProperty -InputObject $sbObj -PropertyName 'UEFICA2023Status' -DefaultValue 'NotPresent')
    $sbCapable = [string](Get-SafeProperty -InputObject $sbObj -PropertyName 'WindowsUEFICA2023Capable' -DefaultValue '')
    $sbError = [string](Get-SafeProperty -InputObject $sbObj -PropertyName 'UEFICA2023Error' -DefaultValue '')
    $sbErrorEvent = [string](Get-SafeProperty -InputObject $sbObj -PropertyName 'UEFICA2023ErrorEvent' -DefaultValue '')

    [object[]]$storageRows = @($CompanionData.StorageRows)
    [object[]]$pnpRows = @($CompanionData.PnpRows)
    [object[]]$dumpRows = @($CompanionData.DumpRows)
    [object[]]$racRows = @($CompanionData.RacRows)
    [object[]]$hfRows = @($CompanionData.HotfixRows)
    [object[]]$wuaRows = @($CompanionData.WuaRows)
    [string[]]$winreLines = @($CompanionData.WinReLines)
    [object[]]$drvStoreRows = @($CompanionData.DriverStoreRows)
    [object[]]$signedDrvRows = @($CompanionData.SignedDriverRows)
    [object[]]$progRows = @($CompanionData.InstalledPrograms)

    # Classify SMART / storage health (one severity per finding):
    #   CRITICAL : HealthStatus Unhealthy / Pred Fail / Error, or any uncorrected read/write errors
    #   WARNING  : HealthStatus Warning / Degraded, or wear >= 80%
    #   INFO     : HealthStatus Unknown or blank (USB bridges, virtual disks, RAID members) - not an alert
    $unhealthyDisks = New-Object System.Collections.Generic.List[string]
    $degradedDisks = New-Object System.Collections.Generic.List[string]
    $unknownHealthDisks = New-Object System.Collections.Generic.List[string]
    foreach ($sd in $storageRows) {
        $hs = ([string](Get-SafeProperty -InputObject $sd -PropertyName 'HealthStatus' -DefaultValue '')).Trim()
        $ru = [string](Get-SafeProperty -InputObject $sd -PropertyName 'ReadErrorsUncorrected' -DefaultValue '')
        $wu = [string](Get-SafeProperty -InputObject $sd -PropertyName 'WriteErrorsUncorrected' -DefaultValue '')
        $wr = [string](Get-SafeProperty -InputObject $sd -PropertyName 'Wear' -DefaultValue '')
        $ruInt = 0; $wuInt = 0; $wrInt = 0
        [void][int]::TryParse($ru, [ref]$ruInt)
        [void][int]::TryParse($wu, [ref]$wuInt)
        [void][int]::TryParse($wr, [ref]$wrInt)
        $diskLabel = ([string](Get-SafeProperty -InputObject $sd -PropertyName 'FriendlyName' -DefaultValue 'Disk') + ' (Health=' + $hs + ', Wear=' + $wr + ', UncorrR=' + $ru + ', UncorrW=' + $wu + ')')
        if ($hs -match '(?i)^(Unhealthy|Pred Fail|Error)$' -or $ruInt -gt 0 -or $wuInt -gt 0) {
            $unhealthyDisks.Add($diskLabel)
        } elseif ($hs -match '(?i)^(Warning|Degraded)$' -or $wrInt -ge 80) {
            $degradedDisks.Add($diskLabel)
        } elseif ($hs -notmatch '(?i)^(Healthy|OK)$') {
            $unknownHealthDisks.Add($diskLabel)
        }
    }
    $lowSpaceDrives = New-Object System.Collections.Generic.List[string]
    foreach ($ld in @($SystemProfile.LogicalDisks)) {
        if ($ld.SizeGB -gt 0 -and $ld.FreePct -lt 10.0) {
            $lowSpaceDrives.Add(($ld.DeviceID + ' ' + $ld.FreeGB + ' GB free (' + $ld.FreePct + '%)'))
        }
    }

    $suspects = New-Object System.Collections.Generic.List[string]
    $critFlags = 0; $warnFlags = 0

    $sc1 = if ($wheaCount -gt 0) {
        $critFlags++; $suspects.Add('[CRITICAL-P0] Hardware/WHEA errors detected (' + $wheaCount + ' priority fault(s)).')
        '[CRITICAL] ' + $wheaCount + ' WHEA priority hardware error(s)'
    } else { '[OK]       0 WHEA hardware errors' }

    $dumpCount = Get-ItemCount $dumpRows
    $sc2 = if ($kpCount -gt 0 -or $dumpCount -gt 0) {
        if ($kpCount -gt 0) { $critFlags++; $suspects.Add('[CRITICAL-P0] Crash/Shutdown activity: ' + $kpCount + ' Kernel-Power/BugCheck/6008 event(s) and ' + $dumpCount + ' crash dump file(s).') }
        else { $warnFlags++; $suspects.Add('[HIGH-P1] Crash dump files found (' + $dumpCount + ' .dmp file(s)) with 0 new Crash/Power events in window.') }
        $(if ($kpCount -gt 0) { '[CRITICAL] ' } else { '[WARN]     ' }) + $kpCount + ' Crash/Power event(s) | ' + $dumpCount + ' dump file(s)'
    } else { '[OK]       0 Crash/Power events | 0 crash dumps' }

    # Each storage finding raises exactly one flag whose severity matches its suspect tag
    $unhealthyCount = Get-ItemCount $unhealthyDisks
    $degradedCount = Get-ItemCount $degradedDisks
    $unknownHealthCount = Get-ItemCount $unknownHealthDisks
    $lowSpaceCount = Get-ItemCount $lowSpaceDrives
    $storUnknownSuffix = $(if ($unknownHealthCount -gt 0) { ' | HealthUnknown=' + $unknownHealthCount + ' (info)' } else { '' })
    if ($unhealthyCount -gt 0) { $critFlags++; $suspects.Add('[CRITICAL-P0] SMART/Storage health failure: ' + ($unhealthyDisks -join '; ')) }
    if ($degradedCount -gt 0) { $warnFlags++; $suspects.Add('[HIGH-P1] SMART/Storage health warning: ' + ($degradedDisks -join '; ')) }
    if ($storCount -gt 0) { $warnFlags++; $suspects.Add('[HIGH-P1] Storage/NVMe/NTFS priority events (IDs 7/11/51/129/153) detected (' + $storCount + ' event(s)). Correlate with SMART counters before treating as disk failure.') }
    if ($lowSpaceCount -gt 0) { $warnFlags++; $suspects.Add('[MEDIUM-P2] Low disk free space (<10%): ' + ($lowSpaceDrives -join ', ')) }
    $sc3 = if ($unhealthyCount -gt 0) {
        '[CRITICAL] StorageEvents=' + $storCount + ' | SmartFailures=' + $unhealthyCount + ' | SmartWarnings=' + $degradedCount + ' | LowSpaceDrives=' + $lowSpaceCount + $storUnknownSuffix
    } elseif ($storCount -gt 0 -or $degradedCount -gt 0 -or $lowSpaceCount -gt 0) {
        '[WARN]     StorageEvents=' + $storCount + ' | SmartFailures=0 | SmartWarnings=' + $degradedCount + ' | LowSpaceDrives=' + $lowSpaceCount + $storUnknownSuffix
    } else { '[OK]       0 Storage priority errors | SMART Healthy | Disk space OK' + $storUnknownSuffix }

    $sc4 = if ($appCount -gt 0) {
        $warnFlags++; $suspects.Add('[HIGH-P1] Application crashes or hangs detected (' + $appCount + ' event(s)).')
        '[WARN]     ' + $appCount + ' App crash/hang event(s)'
    } else { '[OK]       0 App crashes/hangs' }

    $sc5 = if ($wuCount -gt 0 -or $setupCount -gt 0) {
        $warnFlags++; $suspects.Add('[MEDIUM-P2] Windows Update/Setup servicing issues: WU=' + $wuCount + ', Setup=' + $setupCount + '.')
        '[WARN]     WU Warn/Err=' + $wuCount + ' | Setup Warn/Err=' + $setupCount
    } else { '[OK]       0 Windows Update / Setup errors' }

    # Secure Boot 2023 CA status, interpreted the same way as Check-SecureBoot2023.cmd:
    #   Failed / Error, or a non-zero UEFICA2023Error while not yet Updated -> WARN (needs attention)
    #   Secure Boot disabled (UEFISecureBootEnabled=0)                       -> WARN
    #   InProgress / PendingReboot                                           -> INFO (update staged, reboot to finish)
    #   NotStarted / NotPresent (any Capable value)                          -> INFO (normal until Windows Update rolls it out)
    #   Updated                                                              -> OK
    $sbErrInt = 0
    [void][int]::TryParse($sbError, [ref]$sbErrInt)
    $sbFailed = ($sbStatus -match '(?i)^(Failed|Error)$') -or ($sbErrInt -ne 0 -and $sbStatus -ne 'Updated')
    $sbDisabled = ($sbEnabled -eq '0')
    $sbStaged = ($sbStatus -match '(?i)^(InProgress|PendingReboot)$')
    $sbNeedsAttention = ($sbFailed -or $sbDisabled)
    $sbDetail = 'Enabled=' + $sbEnabled + ' | Status=' + $sbStatus + ' | Capable=' + $sbCapable + ' | Error=' + $sbError + ' | TPM-WMI=' + $tpmCount
    $sc6 = if ($sbNeedsAttention) {
        $sbWhy = $(if ($sbDisabled -and $sbFailed) { 'Secure Boot is disabled and 2023 CA servicing reported an error' } elseif ($sbDisabled) { 'Secure Boot is disabled in firmware' } else { '2023 CA servicing reported a failure or error code' })
        $warnFlags++; $suspects.Add('[HIGH-P1] Secure Boot 2023 servicing requires attention (' + $sbWhy + '): Enabled=' + $sbEnabled + ', Status=' + $sbStatus + ', Capable=' + $sbCapable + ', Error=' + $sbError + '.')
        '[WARN]     ' + $sbDetail
    } elseif ($sbStaged) {
        '[INFO]     ' + $sbDetail + ' (2023 CA update staged; reboot to finish)'
    } elseif ($sbStatus -ne 'Updated') {
        '[INFO]     ' + $sbDetail + ' (2023 CA update not yet applied; normal until Windows Update rolls it out)'
    } else { '[OK]       ' + $sbDetail }

    $pnpCount = Get-ItemCount $pnpRows
    $sc7 = if ($pnpCount -gt 0) {
        $warnFlags++; $suspects.Add('[MEDIUM-P2] PnP device error(s) detected: ' + $pnpCount + ' device(s) in Error/Degraded state.')
        '[WARN]     ' + $pnpCount + ' PnP device(s) in Error/Degraded state'
    } else { '[OK]       0 PnP device errors' }

    $sc8 = if (($sysErrTotal + $appErrTotal) -gt 0) {
        if ($sysErrTotal -ge 50 -or $appErrTotal -ge 50) {
            $warnFlags++; $suspects.Add('[MEDIUM-P2] High general Critical/Error volume: System=' + $sysErrTotal + ', Application=' + $appErrTotal + '.')
            '[WARN]     System Crit/Err=' + $sysErrTotal + ' | Application Crit/Err=' + $appErrTotal
        } else {
            '[INFO]     System Crit/Err=' + $sysErrTotal + ' | Application Crit/Err=' + $appErrTotal
        }
    } else { '[OK]       0 System / Application Critical or Error events' }

    # Pending reboot warns only for CBS RebootPending / WU RebootRequired. PendingFileRenameOperations and
    # stopped services that exited cleanly (ExitCode 0) are shown as info; only failed services (ExitCode<>0) warn.
    $stoppedSvcCount = Get-ItemCount $SystemProfile.StoppedAutoServices
    $failedSvcCount = Get-ItemCount @($SystemProfile.StoppedAutoServices | Where-Object { $null -ne $_ -and [bool](Get-SafeProperty -InputObject $_ -PropertyName 'Failed' -DefaultValue $false) })
    $pfroCount = [int](Get-SafeProperty -InputObject $SystemProfile -PropertyName 'PendingFileRenames' -DefaultValue 0)
    if ($SystemProfile.PendingReboot) { $warnFlags++; $suspects.Add('[MEDIUM-P2] Pending reboot detected: ' + ($SystemProfile.PendingReasons -join ', ')) }
    if ($failedSvcCount -gt 0) {
        $failedNames = @($SystemProfile.StoppedAutoServices | Where-Object { $null -ne $_ -and [bool](Get-SafeProperty -InputObject $_ -PropertyName 'Failed' -DefaultValue $false) } | Select-Object -First 10 | ForEach-Object { [string]$_.Name + ' (exit ' + [string]$_.ExitCode + ')' })
        $warnFlags++; $suspects.Add('[MEDIUM-P2] ' + $failedSvcCount.ToString() + ' automatic-start service(s) stopped with a failure exit code: ' + ($failedNames -join ', '))
    }
    $sc9Detail = 'PendingReboot=' + $SystemProfile.PendingReboot + ' | FailedAutoServices=' + $failedSvcCount + ' | StoppedAutoServices=' + $stoppedSvcCount + ' | PendingFileRenames=' + $pfroCount
    $sc9 = if ($SystemProfile.PendingReboot -or $failedSvcCount -gt 0) {
        '[WARN]     ' + $sc9Detail
    } elseif ($stoppedSvcCount -gt 0 -or $pfroCount -gt 0) {
        '[INFO]     ' + $sc9Detail + ' (no failures; clean stops and file renames are normal)'
    } else { '[OK]       No pending reboot | All monitored automatic services running' }

    $sc10 = '[INFO]     ' + $SystemProfile.BitLockerStatus

    $overallBanner = if ($critFlags -gt 0) { 'CRITICAL ISSUES FOUND (' + $critFlags + ' Critical, ' + $warnFlags + ' Warning)' }
                     elseif ($warnFlags -gt 0) { 'ATTENTION NEEDED (' + $warnFlags + ' Warning)' }
                     else { 'HEALTHY (All Priority Checks Passed)' }

    $collectedAtIso = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss zzz')
    $lbSum = $(if ($script:CurrentAllTime) { 'All Time (entire retained log history)' } else { ($LookbackHours.ToString() + ' hours (since ' + $Since.ToString('yyyy-MM-dd HH:mm:ss') + ')') })
    $triagedEventCount = Get-ItemCount $evList

    $aiSb = New-Object System.Text.StringBuilder
    [void]$aiSb.AppendLine('================================================================================')
    [void]$aiSb.AppendLine('WINDOWS EVENT VIEWER & SYSTEM DIAGNOSTICS - FULL AI FORENSIC DOSSIER')
    [void]$aiSb.AppendLine('OVERALL SYSTEM HEALTH : ' + $overallBanner)
    [void]$aiSb.AppendLine('COMPUTER / WINDOW     : ' + $env:COMPUTERNAME + ' | ' + $lbSum + ' | Collected At: ' + $collectedAtIso)
    [void]$aiSb.AppendLine('TOOLKIT EDITION       : ' + $env:EVD_EDITION + ' v' + $env:EVD_VERSION + ' | OS: ' + $HostInfo.Caption + ' (Build ' + $HostInfo.FullBuild + ')')
    [void]$aiSb.AppendLine('================================================================================')
    [void]$aiSb.AppendLine('')
    [void]$aiSb.AppendLine('[AI_INSTRUCTIONS]')
    [void]$aiSb.AppendLine('  ROLE: You are a Senior Windows Systems Engineer analyzing a structured Windows')
    [void]$aiSb.AppendLine('  Event Viewer & System Inventory AI Dossier (17 sections: SECTION 0 through SECTION 16).')
    [void]$aiSb.AppendLine('  Follow every rule below strictly:')
    [void]$aiSb.AppendLine('')
    [void]$aiSb.AppendLine('  1. APPROVED SOURCES ONLY (STRICT GROUNDING POLICY):')
    [void]$aiSb.AppendLine('     - Base ALL event-ID definitions, bugcheck/NTSTATUS/HRESULT interpretations, and')
    [void]$aiSb.AppendLine('       remediation procedures EXCLUSIVELY on these trusted sources:')
    [void]$aiSb.AppendLine('         * Microsoft Learn (learn.microsoft.com) & Microsoft Support (support.microsoft.com)')
    [void]$aiSb.AppendLine('         * Microsoft Windows Hardware Dev Center (BugCheck, WHEA, Storage, PnP, DISM/CBS docs)')
    [void]$aiSb.AppendLine('         * Official PC / Motherboard / Component OEM websites (using Manufacturer/Model/SKU in SECTION 1)')
    [void]$aiSb.AppendLine('         * Official application vendor websites & release notes for installed software')
    [void]$aiSb.AppendLine('         * ElevenForum (elevenforum.com / 11forums) for verified Windows troubleshooting guides')
    [void]$aiSb.AppendLine('     - DO NOT recommend unverified random forum posts, third-party "PC cleaner / driver')
    [void]$aiSb.AppendLine('       booster / registry optimizer" tools, or undocumented registry hacks.')
    [void]$aiSb.AppendLine('')
    [void]$aiSb.AppendLine('  2. TIME-WINDOW FOCUS & FILTERING RULES (FULL EXPORT -> NARROWED PERIOD ANALYSIS):')
    [void]$aiSb.AppendLine('     This dossier may contain a full historical export (e.g., 14d, 30d, or All Time).')
    [void]$aiSb.AppendLine('     Use "Collected At" in SECTION 1 as anchor T_now. If the user asks you to focus on a')
    [void]$aiSb.AppendLine('     specific period (e.g., "past week" = [T_now - 7 days, T_now], "last 24 hours", or')
    [void]$aiSb.AppendLine('     a specific date/time range), apply these exact per-section filtering rules:')
    [void]$aiSb.AppendLine('     (A) MUST FILTER STRICTLY TO THE REQUESTED WINDOW ([TIME-FILTERABLE: YES]):')
    [void]$aiSb.AppendLine('         * SECTION 4 (Rated & Deduplicated Event Signatures): Keep ONLY signatures with >=1')
    [void]$aiSb.AppendLine('           timestamp inside the requested window (check Timestamps list) and recount.')
    [void]$aiSb.AppendLine('         * SECTION 5 (Full Chronological Event Timeline): Filter strictly by TimeCreated.')
    [void]$aiSb.AppendLine('         * SECTION 8 (Crash Dump Inventory): Filter strictly by dump LastWriteTime.')
    [void]$aiSb.AppendLine('         * SECTION 10 (Reliability Monitor History): Filter strictly by TimeGenerated.')
    [void]$aiSb.AppendLine('         * SECTION 12 (CBS [SR] & DISM Log Highlights): Filter by leading YYYY-MM-DD HH:MM:SS.')
    [void]$aiSb.AppendLine('     (B) HYBRID FILTERING ([TIME-FILTERABLE: HYBRID] - HIGHLIGHT WINDOW + KEEP BASELINE):')
    [void]$aiSb.AppendLine('         * SECTION 11 (Installed Windows Updates): Highlight updates whose InstalledOn/Date')
    [void]$aiSb.AppendLine('           falls inside the requested window as recent change suspects; keep older updates')
    [void]$aiSb.AppendLine('           as baseline OS patch context.')
    [void]$aiSb.AppendLine('         * SECTION 15 (Installed Programs): Highlight programs whose InstallDate falls inside')
    [void]$aiSb.AppendLine('           the requested window as recent change suspects; keep older/undated programs for')
    [void]$aiSb.AppendLine('           software version & conflict correlation.')
    [void]$aiSb.AppendLine('     (C) CANNOT BE TIME-FILTERED - ALWAYS KEEP ([TIME-FILTERABLE: NO]):')
    [void]$aiSb.AppendLine('         * SECTION 1 (System Context: Manufacturer/Model/SKU, BIOS, CPU, GPU, RAM, Drives,')
    [void]$aiSb.AppendLine('           BitLocker, Pending Reboots, Stopped Auto Services) - live system baseline.')
    [void]$aiSb.AppendLine('         * SECTION 6 (Storage & SMART Reliability Counters) - cumulative hardware wear/errors.')
    [void]$aiSb.AppendLine('         * SECTION 7 (PnP Error/Degraded Devices) - live Device Manager fault state.')
    [void]$aiSb.AppendLine('         * SECTION 9 (Windows RE & Secure Boot 2023 Servicing) - live UEFI/WinRE state.')
    [void]$aiSb.AppendLine('         * SECTION 13 (Driver Store) & SECTION 14 (Signed Hardware Drivers) - live driver state')
    [void]$aiSb.AppendLine('           (DriverReleaseDate is driver release date, NOT install date); ALWAYS audit.')
    [void]$aiSb.AppendLine('     (D) RE-TALLY RULE FOR SECTION 0, SECTION 2 & SECTION 3:')
    [void]$aiSb.AppendLine('         * SECTION 0 (Scorecard), SECTION 2 (Counts), and SECTION 3 (Top Providers) reflect')
    [void]$aiSb.AppendLine('           the FULL export window. When focusing on a narrower period, RECOMPUTE the focused')
    [void]$aiSb.AppendLine('           verdict and severity counts from filtered SECTION 5 events and state the exact')
    [void]$aiSb.AppendLine('           start/end timestamps used for filtering.')
    [void]$aiSb.AppendLine('')
    [void]$aiSb.AppendLine('  3. DRIVER, HARDWARE & SOFTWARE VERSION VERIFICATION POLICY (WHQL & OEM ONLY):')
    [void]$aiSb.AppendLine('     - Check EVERY relevant driver version (SECTION 13 Driver Store & SECTION 14 Signed Drivers)')
    [void]$aiSb.AppendLine('       and installed program version (SECTION 15 Installed Programs) against the OFFICIAL source.')
    [void]$aiSb.AppendLine('     - ALWAYS use the PC/hardware MANUFACTURER''S official support website (matching the exact')
    [void]$aiSb.AppendLine('       Manufacturer, Model, and SystemSKU in SECTION 1) for BIOS, chipset, storage, audio, and GPU.')
    [void]$aiSb.AppendLine('     - DO NOT recommend generic/reference drivers when OEM-customized drivers are required,')
    [void]$aiSb.AppendLine('       and ONLY recommend WHQL-signed drivers.')
    [void]$aiSb.AppendLine('     - Flag any unsigned, non-WHQL, severely outdated, or mismatched-platform drivers found.')
    [void]$aiSb.AppendLine('')
    [void]$aiSb.AppendLine('  4. MANDATORY CROSS-SECTION TRIAGE WORKFLOW:')
    [void]$aiSb.AppendLine('     - Step A: Start with [SECTION 0: SYSTEM HEALTH SCORECARD] and [TOP ROOT-CAUSE SUSPECTS].')
    [void]$aiSb.AppendLine('     - Step B: Check [SECTION 1: SYSTEM CONTEXT] for Manufacturer/Model/SKU, BIOS, CPU/GPU, RAM,')
    [void]$aiSb.AppendLine('       Disk Free Space, OS Build (Build+UBR), Uptime, BitLocker, Pending Reboots, Stopped Services.')
    [void]$aiSb.AppendLine('     - Step C: Review [SECTION 2] (Executive Counts & Noise Filter) and [SECTION 3] (Top Providers).')
    [void]$aiSb.AppendLine('     - Step D: Analyze [SECTION 4] (Rated Signatures) and [SECTION 5] (Chronological Timeline)')
    [void]$aiSb.AppendLine('       in strict bracketed importance order (benign Windows chatter is already pre-filtered):')
    [void]$aiSb.AppendLine('         [CRITICAL-P0] = Level 1 Critical, Hardware/WHEA, BSOD/BugCheck 1001, Kernel-Power 41,')
    [void]$aiSb.AppendLine('                         Dirty Shutdown 6008, Disk/NTFS/NVMe (7/51/55/98/129/153), TPM-WMI 1801')
    [void]$aiSb.AppendLine('         [HIGH-P1]     = App Crash/Hang (1000/1002), App WER 1001, WU Install Fail 20, Service')
    [void]$aiSb.AppendLine('                         Crash (7000/7031/7034), Display TDR 4101, TPM/BitLocker (1795/1796/24620)')
    [void]$aiSb.AppendLine('         [MEDIUM-P2]   = Level 2 Errors, Level 3 Warnings, Shutdown/Servicing (1074/1808)')
    [void]$aiSb.AppendLine('         [LOW-P3]      = Remaining notable informational triage events')
    [void]$aiSb.AppendLine('     - Step E: Correlate events with [SECTION 6 through SECTION 16] using exact timestamps.')
    [void]$aiSb.AppendLine('     - Step F: Apply official correlation checks & avoid false positives:')
    [void]$aiSb.AppendLine('         * Kernel-Power 41: Distinguish BugCheckCode != 0 vs. BugCheckCode=0 (power/thermal/volmgr 46).')
    [void]$aiSb.AppendLine('         * Secure Boot 2023: If UEFICA2023Status=Updated + Event 1808 present, older 1801 is resolved.')
    [void]$aiSb.AppendLine('')
    [void]$aiSb.AppendLine('  5. REQUIRED OUTPUT FORMAT (DETAILED ERRORS & RESOLUTIONS):')
    [void]$aiSb.AppendLine('     (A) EXECUTIVE HEALTH VERDICT: Overall status, active time window analyzed, and top 1-3 takeaways.')
    [void]$aiSb.AppendLine('     (B) DETAILED ERROR-BY-ERROR ANALYSIS (ranked [CRITICAL-P0] -> [HIGH-P1] -> [MEDIUM-P2]):')
    [void]$aiSb.AppendLine('         For EACH distinct error or warning signature, provide:')
    [void]$aiSb.AppendLine('         1. Error Identity, Timestamps & Official Meaning (cite Microsoft Learn / Support / OEM / ElevenForum).')
    [void]$aiSb.AppendLine('         2. Possible Causes & Differential Diagnosis + read-only PowerShell 5.1/7.x verification commands.')
    [void]$aiSb.AppendLine('         3. Step-by-Step Resolution Instructions (copy-pasteable PowerShell/CLI, OEM WHQL drivers only,')
    [void]$aiSb.AppendLine('            and safety caveats such as BitLocker -rc 2 before BIOS/Secure Boot updates).')
    [void]$aiSb.AppendLine('         4. Verification Criteria proving the issue is resolved.')
    [void]$aiSb.AppendLine('     (C) DRIVER & SOFTWARE VERSION AUDIT: Highlight outdated/unsigned drivers (pointing to OEM WHQL')
    [void]$aiSb.AppendLine('         support page) and outdated applications (pointing to official vendor site).')
    [void]$aiSb.AppendLine('     (D) NON-ACTIONABLE / RESOLVED ITEMS: Briefly list historical/resolved signals to ignore.')
    [void]$aiSb.AppendLine('')
    [void]$aiSb.AppendLine('  6. ADDITIONAL EXPORTED BUNDLE FILES YOU MAY REQUEST FOR HIGHER CERTAINTY:')
    [void]$aiSb.AppendLine('     In Mode [1], this dossier is accompanied by EventViewer_Diagnostics_<STAMP>.zip containing')
    [void]$aiSb.AppendLine('     full Excel-compatible CSV spreadsheets, raw portable .evtx logs, and companion text files.')
    [void]$aiSb.AppendLine('     If you need unfiltered rows, raw XML payloads, or higher certainty, request specific files:')
    [void]$aiSb.AppendLine('       * priority_event_triage.csv                  - Full triaged events with ImportanceRating & RecordIds')
    [void]$aiSb.AppendLine('       * top_error_providers.csv                    - Complete Critical/Error provider counts per log')
    [void]$aiSb.AppendLine('       * evtx\evtx_export_manifest.csv              - Export status & sizes of all archived channels')
    [void]$aiSb.AppendLine('       * evtx\*.evtx (+ LocaleMetaData\*.MTA)       - Raw portable Event Viewer channels for full XML')
    [void]$aiSb.AppendLine('       * companion\storage_reliability_counters.csv - Full SMART/storage reliability counter columns')
    [void]$aiSb.AppendLine('       * companion\reliability_records.csv          - Complete Win32_ReliabilityRecords history')
    [void]$aiSb.AppendLine('       * companion\pnp_device_errors.csv            - Full PnP error/degraded device list & ProblemCodes')
    [void]$aiSb.AppendLine('       * companion\installed_hotfixes.csv           - Complete Get-HotFix KB table')
    [void]$aiSb.AppendLine('       * companion\wua_update_history.csv           - Complete WUA COM installed update history')
    [void]$aiSb.AppendLine('       * companion\secure_boot_servicing.csv        - Full Secure Boot 2023 servicing registry table')
    [void]$aiSb.AppendLine('       * companion\crash_dump_inventory.csv         - Crash dump paths, sizes & timestamps (for WinDbg)')
    [void]$aiSb.AppendLine('       * companion\driver_store.csv                 - Complete pnputil /enum-drivers OEM driver store')
    [void]$aiSb.AppendLine('       * companion\hardware_signed_drivers.csv      - Complete Win32_PnPSignedDriver device/driver table')
    [void]$aiSb.AppendLine('       * companion\installed_programs.csv           - Complete Registry Uninstall software inventory')
    [void]$aiSb.AppendLine('       * companion\winre_status.txt                 - Full reagentc /info output (zero Wi-Fi credentials)')
    [void]$aiSb.AppendLine('       * companion\cbs_sr_tail.txt & dism_log_tail.txt - Raw 500-line servicing log tails')
    [void]$aiSb.AppendLine('')
    [void]$aiSb.AppendLine('  7. MANDATORY CAUTION & VERIFICATION POLICY (NEVER RECOMMEND OR RUN CODE BLINDLY):')
    [void]$aiSb.AppendLine('     - Be conservative and cautious: NEVER recommend destructive commands, registry edits,')
    [void]$aiSb.AppendLine('       driver uninstalls, BIOS flashes, or repair scripts blindly or as a guaranteed fix.')
    [void]$aiSb.AppendLine('     - Clearly label every command as [READ-ONLY VERIFICATION] vs. [SYSTEM-MODIFYING ACTION].')
    [void]$aiSb.AppendLine('     - Before any system-modifying action, state the exact risk/impact, prerequisites (e.g.,')
    [void]$aiSb.AppendLine('       verified backups, 48-digit BitLocker recovery key, System Restore point, AC power),')
    [void]$aiSb.AppendLine('       and rollback steps.')
    [void]$aiSb.AppendLine('     - EXPLICITLY advise the technician to ALWAYS independently verify every finding against')
    [void]$aiSb.AppendLine('       the live machine and official documentation, and NEVER run AI-generated commands or')
    [void]$aiSb.AppendLine('       scripts blindly without reviewing what each line does first.')
    [void]$aiSb.AppendLine('')

    # SECTION 0
    [void]$aiSb.AppendLine('[SECTION 0: SYSTEM HEALTH SCORECARD & TOP ROOT-CAUSE SUSPECTS (FULL EXPORT WINDOW - RE-TALLY IF FILTERING)]')
    [void]$aiSb.AppendLine('  1. Hardware / WHEA       : ' + $sc1)
    [void]$aiSb.AppendLine('  2. Crashes / Dumps       : ' + $sc2)
    [void]$aiSb.AppendLine('  3. Disk / SMART / Space  : ' + $sc3)
    [void]$aiSb.AppendLine('  4. App Crashes / Hangs   : ' + $sc4)
    [void]$aiSb.AppendLine('  5. Windows Update / Setup: ' + $sc5)
    [void]$aiSb.AppendLine('  6. Secure Boot 2023 / TPM: ' + $sc6)
    [void]$aiSb.AppendLine('  7. PnP Device Errors     : ' + $sc7)
    [void]$aiSb.AppendLine('  8. General Sys/App Errors: ' + $sc8)
    [void]$aiSb.AppendLine('  9. Reboot / Auto Services: ' + $sc9)
    [void]$aiSb.AppendLine(' 10. BitLocker Status      : ' + $sc10)
    [void]$aiSb.AppendLine('')
    [void]$aiSb.AppendLine('[TOP ROOT-CAUSE SUSPECTS]')
    if ((Get-ItemCount $suspects) -eq 0) {
        [void]$aiSb.AppendLine('  - None detected in the selected time window.')
    } else {
        $sIdx = 1
        foreach ($sItem in $suspects) {
            [void]$aiSb.AppendLine('  ' + $sIdx + '. ' + $sItem)
            $sIdx++
        }
    }
    [void]$aiSb.AppendLine('')

    # SECTION 1: SYSTEM, HARDWARE, DISK SPACE, GPU, BITLOCKER & PENDING REBOOT
    [void]$aiSb.AppendLine('[SECTION 1: SYSTEM, HARDWARE, DISK SPACE, GPU, BITLOCKER & PENDING REBOOT | TIME-FILTERABLE: NO - Live Snapshot | ALWAYS KEEP]')
    [void]$aiSb.AppendLine('Toolkit Edition   : ' + $env:EVD_EDITION + ' (v' + $env:EVD_VERSION + ')')
    [void]$aiSb.AppendLine('Collected At      : ' + $collectedAtIso)
    [void]$aiSb.AppendLine('Computer Name     : ' + $env:COMPUTERNAME)
    [void]$aiSb.AppendLine('OS Caption        : ' + $HostInfo.Caption + ' | Release=' + $HostInfo.ReleaseDisplay + ' | InstallType=' + $HostInfo.InstallationType)
    [void]$aiSb.AppendLine('OS Build / Arch   : ' + $HostInfo.Version + ' (Build ' + $HostInfo.FullBuild + ', ' + $HostInfo.Architecture + ', ServerCore=' + $HostInfo.IsServerCore + ', Source=' + $HostInfo.ContextSource + ')')
    [void]$aiSb.AppendLine('PowerShell / Host : ' + $env:PS_ENGINE + ' (' + $HostInfo.PowerShellVersion + ', Edition=' + $HostInfo.PowerShellEdition + ') | Console=' + $HostInfo.HostTerminal)
    [void]$aiSb.AppendLine('Last Boot / Uptime: ' + $(if ($null -ne $HostInfo.LastBootUpTime) { [string]$HostInfo.LastBootUpTime } else { 'Unknown' }) + ' | Uptime=' + $HostInfo.UptimeHours + 'h')
    [void]$aiSb.AppendLine('Hardware Model    : ' + $SystemProfile.Manufacturer + ' ' + $SystemProfile.Model + $(if (-not [string]::IsNullOrWhiteSpace($SystemProfile.SystemSKU)) { ' | SystemSKU=' + $SystemProfile.SystemSKU } else { '' }))
    [void]$aiSb.AppendLine('BIOS / UEFI       : ' + $SystemProfile.BiosVersion + $(if ($SystemProfile.BiosDate) { ' (' + $SystemProfile.BiosDate + ')' } else { '' }))
    [void]$aiSb.AppendLine('Processor         : ' + $SystemProfile.CpuSummary)
    [void]$aiSb.AppendLine('Memory (RAM)      : Total=' + $SystemProfile.TotalRamGB + ' GB | Free=' + $SystemProfile.FreeRamGB + ' GB (' + $SystemProfile.RamFreePct + '% free)')
    [void]$aiSb.AppendLine('BitLocker         : ' + $SystemProfile.BitLockerStatus)
    [void]$aiSb.AppendLine('Pending Reboot    : ' + $(if ($SystemProfile.PendingReboot) { 'YES (' + ($SystemProfile.PendingReasons -join '; ') + ')' } else { 'No' }))
    [void]$aiSb.AppendLine('Pending File Renames: ' + [int](Get-SafeProperty -InputObject $SystemProfile -PropertyName 'PendingFileRenames' -DefaultValue 0) + ' (SessionManager\PendingFileRenameOperations; informational, common on healthy PCs)')
    [void]$aiSb.AppendLine('Lookback / Detail : ' + $lbSum + ' | Detail Level ' + $script:DetailLevel)
    [void]$aiSb.AppendLine('Fixed Drives:')
    if ((Get-ItemCount $SystemProfile.LogicalDisks) -eq 0) {
        [void]$aiSb.AppendLine('  (None enumerated)')
    } else {
        foreach ($ld in @($SystemProfile.LogicalDisks)) {
            $flag = $(if ($ld.FreePct -lt 10.0) { ' [LOW SPACE]' } else { '' })
            [void]$aiSb.AppendLine('  - ' + $ld.DeviceID + ' [' + $ld.VolumeName + '] (' + $ld.FileSystem + '): ' + $ld.FreeGB + ' GB free / ' + $ld.SizeGB + ' GB (' + $ld.FreePct + '% free)' + $flag)
        }
    }
    [void]$aiSb.AppendLine('Display / GPU Adapters:')
    if ((Get-ItemCount $SystemProfile.GpuAdapters) -eq 0) {
        [void]$aiSb.AppendLine('  (None enumerated)')
    } else {
        foreach ($ga in @($SystemProfile.GpuAdapters)) {
            [void]$aiSb.AppendLine('  - ' + $ga.Name + ' | Driver=' + $ga.DriverVersion + ' (' + $ga.DriverDate + ') | Status=' + $ga.Status + ' | ErrCode=' + $ga.ErrorCode)
        }
    }
    [void]$aiSb.AppendLine('Stopped Automatic-Start Services (non-delayed, non-trigger-start; Failed=True means non-zero exit code):')
    if ($stoppedSvcCount -eq 0) {
        [void]$aiSb.AppendLine('  (None)')
    } else {
        foreach ($ss in @($SystemProfile.StoppedAutoServices | Select-Object -First 30)) {
            [void]$aiSb.AppendLine('  - ' + $ss.Name + ' (' + $ss.DisplayName + ') | State=' + $ss.State + ' | ExitCode=' + $ss.ExitCode + ' | Failed=' + [bool](Get-SafeProperty -InputObject $ss -PropertyName 'Failed' -DefaultValue $false))
        }
    }
    [void]$aiSb.AppendLine('')

    # SECTION 2: EXECUTIVE EVENT COUNTS & NOISE FILTERING
    [void]$aiSb.AppendLine('[SECTION 2: EXECUTIVE EVENT COUNTS, SEVERITY BREAKDOWN & NOISE FILTERING (FULL EXPORT WINDOW - RE-TALLY IF FILTERING)]')
    [void]$aiSb.AppendLine('Total Triaged Rows       : ' + $triagedEventCount)
    [void]$aiSb.AppendLine('Priority Tier Breakdown  : [CRITICAL-P0]=' + $p0Count + ' | [HIGH-P1]=' + $p1Count + ' | [MEDIUM-P2]=' + $p2Count + ' | [LOW-P3]=' + $p3Count)
    [void]$aiSb.AppendLine('Severity Breakdown       : Critical=' + $critCount + ' | Error=' + $errCount + ' | Warning=' + $warnCount + ' | Info/Other=' + $infoCount)
    [void]$aiSb.AppendLine('Benign Noise Suppressed  : ' + $suppressedCount + ' (DCOM 10016 / DeviceSetupManager / SPP / Time-Service / routine lifecycle noise)')
    foreach ($k in $statsMap.Keys) {
        [void]$aiSb.AppendLine('  - ' + $k + ': ' + $statsMap[$k])
    }
    [void]$aiSb.AppendLine('')

    # SECTION 3: TOP RECURRING CRITICAL & ERROR PROVIDERS
    [void]$aiSb.AppendLine('[SECTION 3: TOP RECURRING CRITICAL & ERROR PROVIDERS (FULL EXPORT WINDOW - RE-TALLY IF FILTERING)]')
    if ((Get-ItemCount $topProvs) -eq 0) {
        [void]$aiSb.AppendLine('  (No Critical or Error providers recorded in System or Application logs.)')
    } else {
        foreach ($tp in $topProvs) {
            [void]$aiSb.AppendLine('  - [' + $tp.CriticalErrorCount + 'x] [' + $tp.LogName + '] ' + $tp.ProviderName)
        }
    }
    [void]$aiSb.AppendLine('')

    # SECTION 4: RATED & DEDUPLICATED EVENT SIGNATURES
    [void]$aiSb.AppendLine('[SECTION 4: RATED & DEDUPLICATED EVENT SIGNATURES | TIME-FILTERABLE: YES (Field=TimeSpan/Timestamps)]')
    if ($triagedEventCount -eq 0) {
        [void]$aiSb.AppendLine('  (No triaged events in selected window.)')
    } else {
        [object[]]$groupedRaw = @($evList | Group-Object -Property {
            $gCat = [string](Get-SafeProperty -InputObject $_ -PropertyName 'Category' -DefaultValue 'General')
            $gLog = [string](Get-SafeProperty -InputObject $_ -PropertyName 'LogName' -DefaultValue '')
            $gPrv = [string](Get-SafeProperty -InputObject $_ -PropertyName 'ProviderName' -DefaultValue '')
            $gId  = [string](Get-SafeProperty -InputObject $_ -PropertyName 'EventId' -DefaultValue '')
            $gLvl = [string](Get-SafeProperty -InputObject $_ -PropertyName 'Level' -DefaultValue '')
            ($gCat + '|' + $gLog + '|' + $gPrv + '|' + $gId + '|' + $gLvl)
        })

        $sigList = New-Object System.Collections.Generic.List[object]
        foreach ($grp in $groupedRaw) {
            [object[]]$items = @($grp.Group | Sort-Object -Property TimeCreated -Descending)
            $maxScore = 2
            $maxRating = '2/5 [LOW-P3]'
            foreach ($it in $items) {
                $sc = [int](Get-SafeProperty -InputObject $it -PropertyName 'ImportanceScore' -DefaultValue 2)
                if ($sc -gt $maxScore) {
                    $maxScore = $sc
                    $maxRating = [string](Get-SafeProperty -InputObject $it -PropertyName 'ImportanceRating' -DefaultValue '2/5 [LOW-P3]')
                }
            }
            $sigList.Add([PSCustomObject]@{
                ImportanceScore  = $maxScore
                ImportanceRating = $maxRating
                Count            = $grp.Count
                Items            = $items
            })
        }

        [object[]]$sortedSigs = @($sigList | Sort-Object -Property @{ Expression = 'ImportanceScore'; Descending = $true }, @{ Expression = 'Count'; Descending = $true })
        $maxSig = $(if ($script:DetailLevel -ge 3) { 100000 } elseif ($script:DetailLevel -eq 2) { 250 } else { 75 })
        $sigMsgLimit = $(if ($script:DetailLevel -ge 3) { 0 } elseif ($script:DetailLevel -eq 2) { 2000 } else { 600 })
        $maxTsList = $(if ($script:DetailLevel -ge 3) { 100 } else { 25 })
        $rank = 0
        foreach ($sig in $sortedSigs) {
            $rank++
            if ($rank -gt $maxSig) {
                [void]$aiSb.AppendLine('... (' + ((Get-ItemCount $sortedSigs) - $maxSig) + ' additional lower-priority signature(s) preserved in priority_event_triage.csv)')
                break
            }
            [object[]]$grpItems = @($sig.Items)
            $firstEv = $grpItems[0]
            $lastEv = $grpItems[(Get-ItemCount $grpItems) - 1]
            $gCat = [string](Get-SafeProperty -InputObject $firstEv -PropertyName 'Category' -DefaultValue 'General')
            $gLog = [string](Get-SafeProperty -InputObject $firstEv -PropertyName 'LogName' -DefaultValue '')
            $gPrv = [string](Get-SafeProperty -InputObject $firstEv -PropertyName 'ProviderName' -DefaultValue '')
            $gId  = [string](Get-SafeProperty -InputObject $firstEv -PropertyName 'EventId' -DefaultValue '')
            $gLvl = [string](Get-SafeProperty -InputObject $firstEv -PropertyName 'Level' -DefaultValue '')
            $gTs1 = [string](Get-SafeProperty -InputObject $firstEv -PropertyName 'TimeCreated' -DefaultValue '')
            $gTs2 = [string](Get-SafeProperty -InputObject $lastEv -PropertyName 'TimeCreated' -DefaultValue '')
            $recJoin = (@($grpItems | Select-Object -First 15 | ForEach-Object { [string](Get-SafeProperty -InputObject $_ -PropertyName 'RecordId' -DefaultValue '') }) -join ', ')
            $tsSlice = @($grpItems | Select-Object -First $maxTsList | ForEach-Object { [string](Get-SafeProperty -InputObject $_ -PropertyName 'TimeCreated' -DefaultValue '') })
            $tsJoin = ($tsSlice -join ', ') + $(if ((Get-ItemCount $grpItems) -gt $maxTsList) { ' ... (+' + ((Get-ItemCount $grpItems) - $maxTsList) + ' older)' } else { '' })

            [void]$aiSb.AppendLine('--- SIGNATURE #' + $rank + ' | ' + $sig.ImportanceRating + ' | ' + $gCat + ' | ' + $gLvl + ' | Count=' + $sig.Count + ' ---')
            [void]$aiSb.AppendLine('Log / Provider : ' + $gLog + ' | ' + $gPrv + ' | EventID=' + $gId + ' | RecordIds=' + $recJoin)
            [void]$aiSb.AppendLine('TimeSpan       : Latest=' + $gTs1 + ' | Earliest=' + $gTs2)
            [void]$aiSb.AppendLine('Timestamps     : ' + $tsJoin)

            # Emit up to 3 distinct variant sample messages so distinct crashing apps/services are never hidden
            $seenMsgs = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
            $sampleNum = 0
            foreach ($evSample in $grpItems) {
                $mClean = (([string](Get-SafeProperty -InputObject $evSample -PropertyName 'Message' -DefaultValue '')) -replace '\r?\n', ' ' -replace '\s+', ' ').Trim()
                if ([string]::IsNullOrWhiteSpace($mClean)) { $mClean = '(No formatted message text; inspect evtx/)' }
                if (-not $seenMsgs.Add($mClean)) { continue }
                $sampleNum++
                $mOut = $(if ($sigMsgLimit -gt 0 -and $mClean.Length -gt $sigMsgLimit) { $mClean.Substring(0, $sigMsgLimit) + '... [truncated]' } else { $mClean })
                $sTs = [string](Get-SafeProperty -InputObject $evSample -PropertyName 'TimeCreated' -DefaultValue '')
                [void]$aiSb.AppendLine('Sample #' + $sampleNum + ' [' + $sTs + ']: ' + $mOut)
                if ($sampleNum -ge 3) { break }
            }
        }
    }
    [void]$aiSb.AppendLine('')

    # SECTION 5: TRUE CHRONOLOGICAL EVENT TIMELINE (NEWEST FIRST)
    [void]$aiSb.AppendLine('[SECTION 5: FULL CHRONOLOGICAL EVENT TIMELINE (NEWEST FIRST) | TIME-FILTERABLE: YES (Field=TimeCreated)]')
    if ($triagedEventCount -eq 0) {
        [void]$aiSb.AppendLine('  (No triaged events in selected window.)')
    } else {
        [object[]]$chronoEvents = @($evList | Sort-Object -Property @{ Expression = { $t = [string]$_.TimeCreated; if ($t -eq 'Unknown') { '0000-00-00 00:00:00' } else { $t } }; Descending = $true }, @{ Expression = 'ImportanceScore'; Descending = $true })
        $maxTl = $(if ($script:DetailLevel -ge 3) { 100000 } elseif ($script:DetailLevel -eq 2) { 500 } else { 150 })
        $tlMsgLimit = $(if ($script:DetailLevel -ge 3) { 0 } elseif ($script:DetailLevel -eq 2) { 1000 } else { 400 })
        $tlShown = 0
        foreach ($evItem in $chronoEvents) {
            $tlShown++
            if ($tlShown -gt $maxTl) {
                [void]$aiSb.AppendLine('... (' + ($triagedEventCount - $maxTl) + ' older event(s) omitted at Level ' + $script:DetailLevel + '; run Level 3 or see priority_event_triage.csv)')
                break
            }
            $tTs  = [string](Get-SafeProperty -InputObject $evItem -PropertyName 'TimeCreated' -DefaultValue '')
            $tRat = [string](Get-SafeProperty -InputObject $evItem -PropertyName 'ImportanceRating' -DefaultValue '')
            $tCat = [string](Get-SafeProperty -InputObject $evItem -PropertyName 'Category' -DefaultValue '')
            $tLvl = [string](Get-SafeProperty -InputObject $evItem -PropertyName 'Level' -DefaultValue '')
            $tId  = [string](Get-SafeProperty -InputObject $evItem -PropertyName 'EventId' -DefaultValue '')
            $tRec = [string](Get-SafeProperty -InputObject $evItem -PropertyName 'RecordId' -DefaultValue '')
            $tLog = [string](Get-SafeProperty -InputObject $evItem -PropertyName 'LogName' -DefaultValue '')
            $tPrv = [string](Get-SafeProperty -InputObject $evItem -PropertyName 'ProviderName' -DefaultValue '')
            $tMsg = (([string](Get-SafeProperty -InputObject $evItem -PropertyName 'Message' -DefaultValue '')) -replace '\r?\n', ' ' -replace '\s+', ' ').Trim()
            if ([string]::IsNullOrWhiteSpace($tMsg)) { $tMsg = '(No formatted message text; inspect evtx/)' }
            if ($tlMsgLimit -gt 0 -and $tMsg.Length -gt $tlMsgLimit) { $tMsg = $tMsg.Substring(0, $tlMsgLimit) + '...' }
            [void]$aiSb.AppendLine($tRat + ' ' + $tTs + ' | ' + $tLvl + ' | ID=' + $tId + ' | Rec=' + $tRec + ' | ' + $tCat + ' | ' + $tLog + ' | ' + $tPrv)
            [void]$aiSb.AppendLine('  Detail: ' + $tMsg)
        }
    }
    [void]$aiSb.AppendLine('')

    # SECTION 6: STORAGE & SMART RELIABILITY COUNTERS
    [void]$aiSb.AppendLine('[SECTION 6: STORAGE & SMART RELIABILITY COUNTERS | TIME-FILTERABLE: NO - Live Hardware Snapshot ' + $collectedAtIso + ' | ALWAYS KEEP]')
    if ((Get-ItemCount $storageRows) -eq 0) {
        [void]$aiSb.AppendLine('  (No physical disks enumerated.)')
    } else {
        foreach ($sd in $storageRows) {
            [void]$aiSb.AppendLine('  - Disk #' + $sd.DeviceId + ': ' + $sd.FriendlyName + ' | Media=' + $sd.MediaType + ' | Bus=' + $sd.BusType + ' | Size=' + $sd.SizeGB + ' GB | Health=' + $sd.HealthStatus + ' (' + $sd.OperationalStatus + ') | Counters=' + $sd.CounterStatus)
            if ($sd.CounterStatus -eq 'OK') {
                [void]$aiSb.AppendLine('      Temp=' + $sd.Temperature + 'C (Max=' + $sd.TemperatureMax + 'C) | Wear=' + $sd.Wear + '% | PowerOnHours=' + $sd.PowerOnHours + ' | ReadErr=' + $sd.ReadErrorsTotal + ' (Uncorr=' + $sd.ReadErrorsUncorrected + ') | WriteErr=' + $sd.WriteErrorsTotal + ' (Uncorr=' + $sd.WriteErrorsUncorrected + ') | MaxLat(ms) R/W/F=' + $sd.ReadLatencyMax + '/' + $sd.WriteLatencyMax + '/' + $sd.FlushLatencyMax)
            }
        }
    }
    [void]$aiSb.AppendLine('')

    # SECTION 7: PNP DEVICES IN ERROR OR DEGRADED STATE
    [void]$aiSb.AppendLine('[SECTION 7: PNP DEVICES IN ERROR OR DEGRADED STATE | TIME-FILTERABLE: NO - Live Snapshot ' + $collectedAtIso + ' | ALWAYS KEEP]')
    if ($pnpCount -eq 0) {
        [void]$aiSb.AppendLine('  (None - all PnP devices healthy.)')
    } else {
        foreach ($pd in $pnpRows) {
            [void]$aiSb.AppendLine('  - [' + $pd.Status + '] ' + $pd.FriendlyName + ' | Class=' + $pd.Class + ' | ProblemCode=' + $pd.ProblemCode + ' | Present=' + $pd.Present + ' | InstanceId=' + $pd.InstanceId)
        }
    }
    [void]$aiSb.AppendLine('')

    # SECTION 8: CRASH DUMP INVENTORY
    [void]$aiSb.AppendLine('[SECTION 8: CRASH DUMP INVENTORY (METADATA ONLY) | TIME-FILTERABLE: YES (Field=LastWriteTime)]')
    if ($dumpCount -eq 0) {
        [void]$aiSb.AppendLine('  (No Minidump or MEMORY.DMP files found as of ' + $collectedAtIso + '.)')
    } else {
        foreach ($dm in $dumpRows) {
            [void]$aiSb.AppendLine('  - [' + $dm.DumpType + '] ' + $dm.Name + ' | Size=' + $dm.SizeMB + ' MB | Created=' + $dm.CreationTime + ' | Modified=' + $dm.LastWriteTime + ' | Path=' + $dm.FullPath)
        }
    }
    [void]$aiSb.AppendLine('')

    # SECTION 9: WINDOWS RE & SECURE BOOT 2023 SERVICING
    [void]$aiSb.AppendLine('[SECTION 9: WINDOWS RE & SECURE BOOT 2023 SERVICING TELEMETRY | TIME-FILTERABLE: NO - Live Snapshot ' + $collectedAtIso + ' | ALWAYS KEEP]')
    [void]$aiSb.AppendLine('Secure Boot State & CA 2023 Servicing:')
    [void]$aiSb.AppendLine('  - UEFISecureBootEnabled    : ' + $sbEnabled)
    [void]$aiSb.AppendLine('  - UEFICA2023Status         : ' + $sbStatus)
    [void]$aiSb.AppendLine('  - WindowsUEFICA2023Capable : ' + $sbCapable)
    [void]$aiSb.AppendLine('  - UEFICA2023Error          : ' + $sbError)
    [void]$aiSb.AppendLine('  - UEFICA2023ErrorEvent     : ' + $sbErrorEvent)
    [void]$aiSb.AppendLine('Windows RE (reagentc.exe /info):')
    foreach ($wl in $winreLines) {
        if (-not [string]::IsNullOrWhiteSpace($wl)) {
            [void]$aiSb.AppendLine('  ' + $wl.TrimEnd())
        }
    }
    [void]$aiSb.AppendLine('')

    # SECTION 10: RELIABILITY MONITOR HISTORY
    [void]$aiSb.AppendLine('[SECTION 10: RELIABILITY MONITOR HISTORY (WIN32_RELIABILITYRECORDS) | TIME-FILTERABLE: YES (Field=TimeGenerated)]')
    $racCount = Get-ItemCount $racRows
    if ($racCount -eq 0) {
        [void]$aiSb.AppendLine('  (No Reliability Monitor records in selected lookback window.)')
    } else {
        [void]$aiSb.AppendLine('Total Reliability Records in Window: ' + $racCount)
        $maxRac = $(if ($script:DetailLevel -ge 3) { 100000 } elseif ($script:DetailLevel -eq 2) { 100 } else { 40 })
        foreach ($rr in @($racRows | Select-Object -First $maxRac)) {
            $rm = $rr.Message
            if ($script:DetailLevel -eq 1 -and $rm.Length -gt 350) { $rm = $rm.Substring(0, 350) + '...' }
            [void]$aiSb.AppendLine('  - ' + $rr.TimeGenerated + ' | ' + $rr.SourceName + ' | Product=' + $rr.ProductName + ' | ID=' + $rr.EventId + ' | ' + $rm)
        }
        if ($racCount -gt $maxRac) {
            [void]$aiSb.AppendLine('  ... (' + ($racCount - $maxRac) + ' additional reliability record(s) in companion/reliability_records.csv)')
        }
    }
    [void]$aiSb.AppendLine('')

    # SECTION 11: ALL INSTALLED WINDOWS UPDATES (GET-HOTFIX + WUA COM HISTORY)
    $hfCount = Get-ItemCount $hfRows
    $wuaCount = Get-ItemCount $wuaRows
    [void]$aiSb.AppendLine('[SECTION 11: ALL INSTALLED WINDOWS UPDATES (Get-HotFix=' + $hfCount + ' | WUA History=' + $wuaCount + ') | TIME-FILTERABLE: HYBRID (Highlight Window + Keep Baseline)]')
    if ($hfCount -eq 0) {
        [void]$aiSb.AppendLine('  [Get-HotFix] None enumerated.')
    } else {
        [void]$aiSb.AppendLine('  [Get-HotFix - All Installed KBs]')
        foreach ($hf in $hfRows) {
            [void]$aiSb.AppendLine('    - ' + $hf.InstalledOn + ' | ' + $hf.HotFixID + ' | ' + $hf.Description)
        }
    }
    if ($wuaCount -gt 0) {
        [void]$aiSb.AppendLine('  [Windows Update Agent History - Installed Updates]')
        foreach ($wu in $wuaRows) {
            [void]$aiSb.AppendLine('    - ' + $wu.Date + ' | ' + $wu.Title)
        }
    }
    [void]$aiSb.AppendLine('')

    # SECTION 12: CBS.LOG [SR] & DISM.LOG ERROR / REPAIR HIGHLIGHTS
    [void]$aiSb.AppendLine('[SECTION 12: CBS.LOG [SR] & DISM.LOG ERROR / REPAIR HIGHLIGHTS | TIME-FILTERABLE: YES (Field=Log Timestamp)]')
    [string[]]$cbsLines = @($CompanionData.CbsResult.Lines)
    [string[]]$cbsAlerts = @($cbsLines | Where-Object {
        ($_ -match '(?i)Cannot repair|Hashes for file member|HASH MISMATCH|corrupt|failed|error|0x800|Repairing|Repaired') -and
        ($_ -notmatch 'DummyPath-2BA51B78|DismInitializeInternal|Lookup in table by path failed for: DRIVE_C')
    })
    [void]$aiSb.AppendLine('CBS.log [SR] Tail (' + (Get-ItemCount $cbsLines) + ' lines scanned, ' + (Get-ItemCount $cbsAlerts) + ' highlight line(s)):')
    if ((Get-ItemCount $cbsAlerts) -gt 0) {
        foreach ($cl in @($cbsAlerts | Select-Object -Last 40)) {
            [void]$aiSb.AppendLine('  ' + $cl)
        }
    } elseif ((Get-ItemCount $cbsLines) -gt 0) {
        [void]$aiSb.AppendLine('  (No CBS [SR] corruption/error keywords found; showing last 10 [SR] lines:)')
        foreach ($cl in @($cbsLines | Select-Object -Last 10)) {
            [void]$aiSb.AppendLine('  ' + $cl)
        }
    } else {
        [void]$aiSb.AppendLine('  (' + $CompanionData.CbsResult.Note + ')')
    }

    [string[]]$dismLines = @($CompanionData.DismResult.Lines)
    [string[]]$dismAlerts = @($dismLines | Where-Object {
        ($_ -match '(?i)\bError\b|Failed|0x800|Corrupt|Warning') -and
        ($_ -notmatch 'DummyPath-2BA51B78|DismInitializeInternal|Lookup in table by path failed for: DRIVE_C')
    })
    [void]$aiSb.AppendLine('dism.log Tail (' + (Get-ItemCount $dismLines) + ' lines scanned, ' + (Get-ItemCount $dismAlerts) + ' highlight line(s)):')
    if ((Get-ItemCount $dismAlerts) -gt 0) {
        foreach ($dl in @($dismAlerts | Select-Object -Last 40)) {
            [void]$aiSb.AppendLine('  ' + $dl)
        }
    } elseif ((Get-ItemCount $dismLines) -gt 0) {
        [void]$aiSb.AppendLine('  (No DISM real error/warning keywords found; showing last 10 lines:)')
        foreach ($dl in @($dismLines | Select-Object -Last 10)) {
            [void]$aiSb.AppendLine('  ' + $dl)
        }
    } else {
        [void]$aiSb.AppendLine('  (' + $CompanionData.DismResult.Note + ')')
    }
    [void]$aiSb.AppendLine('')

    # SECTION 13: WINDOWS DRIVER STORE (PNPUTIL /ENUM-DRIVERS)
    $drvStoreCount = Get-ItemCount $drvStoreRows
    [void]$aiSb.AppendLine('[SECTION 13: WINDOWS DRIVER STORE (pnputil /enum-drivers: ' + $drvStoreCount + ' package(s)) | TIME-FILTERABLE: NO - Live Snapshot ' + $collectedAtIso + ' | ALWAYS KEEP]')
    if ($drvStoreCount -eq 0) {
        [void]$aiSb.AppendLine('  (None captured)')
    } else {
        foreach ($ds in $drvStoreRows) {
            [void]$aiSb.AppendLine('  - ' + $ds.PublishedName + ' | ' + $ds.OriginalName + ' | Provider=' + $ds.Provider + ' | Class=' + $ds.Class + ' | Ver=' + $ds.Version + ' | Signer=' + $ds.Signer)
        }
    }
    [void]$aiSb.AppendLine('')

    # SECTION 14: HARDWARE IDENTIFIED & SIGNED DRIVER VERSIONS
    $signedDrvCount = Get-ItemCount $signedDrvRows
    [void]$aiSb.AppendLine('[SECTION 14: HARDWARE IDENTIFIED & SIGNED DRIVER VERSIONS (Win32_PnPSignedDriver: ' + $signedDrvCount + ' device(s)) | TIME-FILTERABLE: NO - Live Snapshot ' + $collectedAtIso + ' | ALWAYS KEEP]')
    if ($signedDrvCount -eq 0) {
        [void]$aiSb.AppendLine('  (None captured)')
    } else {
        foreach ($sd in $signedDrvRows) {
            [void]$aiSb.AppendLine('  - [' + $sd.Class + '] ' + $sd.DeviceName + ' | Mfg=' + $sd.Manufacturer + ' | Provider=' + $sd.Provider + ' | Ver=' + $sd.Version + ' | DriverReleaseDate=' + $sd.DriverDate + ' | INF=' + $sd.InfName + ' | Signed=' + $sd.IsSigned + ' (' + $sd.Signer + ')')
        }
    }
    [void]$aiSb.AppendLine('')

    # SECTION 15: ALL INSTALLED PROGRAMS (REGISTRY UNINSTALL KEYS)
    $progCount = Get-ItemCount $progRows
    [void]$aiSb.AppendLine('[SECTION 15: ALL INSTALLED PROGRAMS (Registry Uninstall Keys: ' + $progCount + ' program(s)) | TIME-FILTERABLE: HYBRID (Highlight InstallDate in Window + Keep Full List)]')
    if ($progCount -eq 0) {
        [void]$aiSb.AppendLine('  (None captured)')
    } else {
        foreach ($pr in $progRows) {
            $instDisp = $(if ([string]::IsNullOrWhiteSpace($pr.InstallDate)) { 'Unknown' } else { $pr.InstallDate })
            [void]$aiSb.AppendLine('  - InstallDate=' + $instDisp + ' | ' + $pr.Name + ' | Ver=' + $pr.Version + ' | Publisher=' + $pr.Publisher)
        }
    }
    [void]$aiSb.AppendLine('')

    # SECTION 16: EVTX EXPORT MANIFEST & COLLECTION NOTES
    [void]$aiSb.AppendLine('[SECTION 16: EVTX EXPORT MANIFEST & COLLECTION NOTES]')
    if ((Get-ItemCount $EvtxManifest) -eq 0) {
        [void]$aiSb.AppendLine('EVTX Export: Not requested in this export mode (Mode 2 - CSV + Full AI Report only).')
    } else {
        [void]$aiSb.AppendLine('EVTX Exported Channels:')
        foreach ($em in $EvtxManifest) {
            [void]$aiSb.AppendLine('  - ' + $em.Channel + ' | Status=' + $em.Status + ' | Enabled=' + $em.Enabled + ' | Size=' + $em.SizeMB + ' MB | epl=' + $em.ExportExitCode + ' | al=' + $em.ArchiveExitCode)
        }
    }
    [void]$aiSb.AppendLine('Collection Notes & Warnings:')
    if ($null -eq $Notes -or (Get-ItemCount $Notes) -eq 0) {
        [void]$aiSb.AppendLine('  (None)')
    } else {
        foreach ($n in $Notes) {
            [void]$aiSb.AppendLine('  - ' + $n)
        }
    }

    $aiReportText = $aiSb.ToString()
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $reportByteCount = $utf8NoBom.GetByteCount($aiReportText)
    [System.IO.File]::WriteAllText($PrimaryOutputPath, $aiReportText, $utf8NoBom)
    $secondaryWritten = $false
    if (-not [string]::IsNullOrWhiteSpace($SecondaryOutputPath)) {
        try {
            [System.IO.File]::WriteAllText($SecondaryOutputPath, $aiReportText, $utf8NoBom)
            $secondaryWritten = $true
        } catch {
            Write-Host ('[WARN] Could not write the AI report sidecar copy (' + $SecondaryOutputPath + '): ' + $_.Exception.Message + ' The copy inside the bundle is still complete.') -ForegroundColor Yellow
            if ($null -ne $Notes) { $Notes.Add('AI report sidecar write failed: ' + $_.Exception.Message) }
        }
    }

    return [PSCustomObject]@{
        OverallBanner = $overallBanner
        CritFlags     = $critFlags
        WarnFlags     = $warnFlags
        CritCount     = $critCount
        ErrCount      = $errCount
        WarnCount     = $warnCount
        P0Count       = $p0Count
        P1Count       = $p1Count
        P2Count       = $p2Count
        P3Count       = $p3Count
        ReportBytes   = $reportByteCount
        PrimaryPath   = $PrimaryOutputPath
        SecondaryWritten = $secondaryWritten
    }
}

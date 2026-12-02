# ============================================================================
# Component : EventViewer-Host
# Version   : 2.13.2
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Run state, host environment, detailed system profile and the timed prompt.
#             Embedded unchanged into both launchers by tools/sync-components.mjs.
# ============================================================================
# ============================================================================
# MODULE 1: RUN STATE
# ============================================================================
# Console guards (QuickEdit, sleep, no-scroll buffer, taskbar progress), safe helpers,
# output folder, memory check, running indicator and typed confirmation come from the
# shared components above. Only this tool's own run state lives here.
$script:IsWindowsTerminal = (-not [string]::IsNullOrEmpty($env:WT_SESSION))
$script:DetailLevel = 2
$script:CurrentAllTime = $false
$script:EvdStep = 0
$script:EvdSecureBootState = $null
# Excel opens a UTF-8 CSV correctly only with a byte order mark. Windows PowerShell 5.1 writes one
# for -Encoding UTF8; PowerShell 7 does not (its UTF8 has no BOM), so it needs utf8BOM.
$script:EvdCsvEncoding = $(if ($PSVersionTable.PSVersion.Major -ge 6) { 'utf8BOM' } else { 'UTF8' })

function Get-EvdSecureBootState {
    # Reads the Secure Boot 2023 state once per run (triage, companion data and the report share it)
    if ($null -eq $script:EvdSecureBootState) { $script:EvdSecureBootState = Get-ToolkitSecureBootState }
    return $script:EvdSecureBootState
}

function Enter-EvdStep {
    # One numbered step line + running indicator (shared Toolkit-Activity component)
    param([Parameter(Mandatory = $true)][string]$Label)
    $script:EvdStep++
    Set-ToolkitActivityStep -Step $script:EvdStep -Label $Label
}

# ============================================================================
# MODULE 2: HOST INFO, DETAILED SYSTEM CONTEXT & TIMED PROMPT
# ============================================================================
function Get-EvdHostEnvironmentInfo {
    $caption = 'Windows'
    $version = [System.Environment]::OSVersion.Version.ToString()
    $build = [string][System.Environment]::OSVersion.Version.Build
    $arch = $env:PROCESSOR_ARCHITECTURE
    $productType = 1
    $lastBoot = $null
    $uptimeHours = -1.0
    $releaseDisplay = ''
    $ubr = ''
    $installType = ''
    $isServerCore = $false
    $contextSource = 'CIM'

    $cvPath = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $cv = $null
    try {
        # Get-ToolkitRegistryItem reads the native 64-bit view, so a 32-bit host still sees UBR and DisplayVersion
        $cv = Get-ToolkitRegistryItem -Path $cvPath
        if ($null -ne $cv) {
            $releaseDisplay = [string](Get-ToolkitSafeProperty -InputObject $cv -PropertyName 'DisplayVersion' -DefaultValue '')
            if ([string]::IsNullOrWhiteSpace($releaseDisplay)) {
                $releaseDisplay = [string](Get-ToolkitSafeProperty -InputObject $cv -PropertyName 'ReleaseId' -DefaultValue '')
            }
            $ubrVal = Get-ToolkitSafeProperty -InputObject $cv -PropertyName 'UBR' -DefaultValue $null
            if ($null -ne $ubrVal) { $ubr = [string]$ubrVal }
            $installType = [string](Get-ToolkitSafeProperty -InputObject $cv -PropertyName 'InstallationType' -DefaultValue '')
            if ($installType -like '*Core*') { $isServerCore = $true }
        }
    } catch {
        $cv = $null
    }

    try {
        $slPath = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Server\ServerLevels'
        $sl = Get-ToolkitRegistryItem -Path $slPath
        if ($null -ne $sl) {
            $guiShell = Get-ToolkitSafeProperty -InputObject $sl -PropertyName 'Server-Gui-Shell' -DefaultValue $null
            $srvCore = Get-ToolkitSafeProperty -InputObject $sl -PropertyName 'ServerCore' -DefaultValue $null
            if ($srvCore -eq 1 -and ($null -eq $guiShell -or $guiShell -eq 0)) {
                $isServerCore = $true
            }
        }
    } catch {}

    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        $caption = [string](Get-ToolkitSafeProperty -InputObject $os -PropertyName 'Caption' -DefaultValue $caption)
        $version = [string](Get-ToolkitSafeProperty -InputObject $os -PropertyName 'Version' -DefaultValue $version)
        $build = [string](Get-ToolkitSafeProperty -InputObject $os -PropertyName 'BuildNumber' -DefaultValue $build)
        $arch = [string](Get-ToolkitSafeProperty -InputObject $os -PropertyName 'OSArchitecture' -DefaultValue $arch)
        $productType = [int](Get-ToolkitSafeProperty -InputObject $os -PropertyName 'ProductType' -DefaultValue 1)
        $lastBoot = Get-ToolkitSafeProperty -InputObject $os -PropertyName 'LastBootUpTime' -DefaultValue $null
        if ($null -ne $lastBoot) {
            try { $uptimeHours = [math]::Round(((Get-Date) - [datetime]$lastBoot).TotalHours, 1) } catch { $uptimeHours = -1.0 }
        }
    } catch {
        $contextSource = 'RegistryFallback'
        if ($null -ne $cv) {
            $regProd = [string](Get-ToolkitSafeProperty -InputObject $cv -PropertyName 'ProductName' -DefaultValue '')
            if (-not [string]::IsNullOrWhiteSpace($regProd)) { $caption = $regProd }
            $regBuild = [string](Get-ToolkitSafeProperty -InputObject $cv -PropertyName 'CurrentBuildNumber' -DefaultValue '')
            if (-not [string]::IsNullOrWhiteSpace($regBuild)) { $build = $regBuild }
            $caption = Repair-ToolkitProductName -Name $caption -Build $build
        }
    }

    $buildInt = 0
    [void][int]::TryParse($build, [ref]$buildInt)
    $fullBuild = $(if (-not [string]::IsNullOrWhiteSpace($ubr)) { ($build + '.' + $ubr) } else { $build })
    if ([string]::IsNullOrWhiteSpace($releaseDisplay)) { $releaseDisplay = 'Unknown' }

    $psVer = $PSVersionTable.PSVersion.ToString()
    $runtimeEdition = 'Desktop'
    if ($PSVersionTable.ContainsKey('PSEdition')) {
        $runtimeEdition = [string]$PSVersionTable['PSEdition']
    }
    return [PSCustomObject]@{
        Caption           = $caption.Trim()
        ReleaseDisplay    = $releaseDisplay.Trim()
        Version           = $version
        BuildNumber       = $build
        BuildInt          = $buildInt
        FullBuild         = $fullBuild
        Architecture      = $arch
        ProductType       = $productType
        IsServer          = ($productType -ne 1)
        IsServerCore      = $isServerCore
        InstallationType  = $installType
        LastBootUpTime    = $lastBoot
        UptimeHours       = $uptimeHours
        PowerShellVersion = $psVer
        PowerShellEdition = $runtimeEdition
        HostTerminal      = $(if ($script:IsWindowsTerminal) { 'Windows Terminal' } else { 'conhost.exe' })
        ContextSource     = $contextSource
    }
}

function Format-EvdBitLockerSummary {
    # One line for the console, SECTION 0 and SECTION 1, from Get-ToolkitBitLockerState
    param($State)
    if ($null -eq $State -or -not $State.Found) {
        $why = $(if ($null -ne $State -and -not [string]::IsNullOrWhiteSpace([string]$State.Error)) { ' (' + ([string]$State.Error -split "`r?`n")[0] + ')' } else { '' })
        return ('Unknown / not available on this drive or edition' + $why)
    }
    $txt = [string]$State.MountPoint + ' Protection=' + [string]$State.Protection + ' | ' + [string]$State.ConversionStatus
    if ([int]$State.EncryptionPercent -ge 0) { $txt += ' ' + [int]$State.EncryptionPercent + '%' }
    $kp = @($State.KeyProtectors)
    $txt += ' | KeyProtectors=' + $(if ($kp.Count -gt 0) { $kp -join ', ' } else { 'none' })
    if ([string]$State.Protection -eq 'Suspended' -and [int]$State.SuspendCount -ge 0) { $txt += ' | ResumesAfter=' + [int]$State.SuspendCount + ' restart(s)' }
    if ($State.RequiresBootInput) { $txt += ' | PIN/startup key needed at boot' }
    $txt += ' | Source=' + [string]$State.Source
    return $txt
}

function Get-EvdDetailedSystemProfile {
    $manufacturer = 'Unknown'
    $model = 'Unknown'
    $systemSku = ''
    $totalRamGB = 0.0
    $freeRamGB = 0.0
    $ramFreePct = 0.0
    $biosVersion = 'Unknown'
    $biosDate = ''
    $cpuSummary = 'Unknown'
    $bitLockerSummary = 'Unknown / Not Installed'
    $logicalDisks = [System.Collections.Generic.List[object]]::new()
    $gpuAdapters = [System.Collections.Generic.List[object]]::new()
    $pendingReasons = [System.Collections.Generic.List[string]]::new()
    $stoppedAutoSvcs = [System.Collections.Generic.List[object]]::new()

    try {
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
        $manufacturer = [string](Get-ToolkitSafeProperty -InputObject $cs -PropertyName 'Manufacturer' -DefaultValue 'Unknown')
        $model = [string](Get-ToolkitSafeProperty -InputObject $cs -PropertyName 'Model' -DefaultValue 'Unknown')
        $systemSku = ([string](Get-ToolkitSafeProperty -InputObject $cs -PropertyName 'SystemSKUNumber' -DefaultValue '')).Trim()
        $totBytes = [double](Get-ToolkitSafeProperty -InputObject $cs -PropertyName 'TotalPhysicalMemory' -DefaultValue 0)
        if ($totBytes -gt 0) { $totalRamGB = [math]::Round($totBytes / 1GB, 2) }
    } catch {}

    try {
        $osMem = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        $freeKB = [double](Get-ToolkitSafeProperty -InputObject $osMem -PropertyName 'FreePhysicalMemory' -DefaultValue 0)
        $totKB = [double](Get-ToolkitSafeProperty -InputObject $osMem -PropertyName 'TotalVisibleMemorySize' -DefaultValue 0)
        if ($totKB -gt 0) {
            if ($totalRamGB -le 0) { $totalRamGB = [math]::Round($totKB / 1MB, 2) }
            $freeRamGB = [math]::Round($freeKB / 1MB, 2)
            $ramFreePct = [math]::Round(($freeKB / $totKB) * 100.0, 1)
        }
    } catch {}

    try {
        $bios = Get-CimInstance -ClassName Win32_BIOS -ErrorAction Stop
        $biosVersion = [string](Get-ToolkitSafeProperty -InputObject $bios -PropertyName 'SMBIOSBIOSVersion' -DefaultValue 'Unknown')
        $bd = Get-ToolkitSafeProperty -InputObject $bios -PropertyName 'ReleaseDate' -DefaultValue $null
        if ($null -ne $bd) {
            try { $biosDate = ([datetime]$bd).ToString('yyyy-MM-dd') } catch { $biosDate = [string]$bd }
        }
    } catch {}

    try {
        [object[]]$cpus = @(Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop)
        if ((Get-ToolkitItemCount $cpus) -gt 0) {
            $c0 = $cpus[0]
            $cName = ([string](Get-ToolkitSafeProperty -InputObject $c0 -PropertyName 'Name' -DefaultValue 'Unknown')).Trim()
            $cores = [int](Get-ToolkitSafeProperty -InputObject $c0 -PropertyName 'NumberOfCores' -DefaultValue 0)
            $logical = [int](Get-ToolkitSafeProperty -InputObject $c0 -PropertyName 'NumberOfLogicalProcessors' -DefaultValue 0)
            $cpuSummary = ($cName + ' (' + (Get-ToolkitItemCount $cpus) + ' socket(s), ' + $cores + 'C/' + $logical + 'T)')
        }
    } catch {}

    try {
        [object[]]$vols = @(Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction Stop)
        foreach ($v in $vols) {
            $sz = [double](Get-ToolkitSafeProperty -InputObject $v -PropertyName 'Size' -DefaultValue 0)
            $fr = [double](Get-ToolkitSafeProperty -InputObject $v -PropertyName 'FreeSpace' -DefaultValue 0)
            $pct = $(if ($sz -gt 0) { [math]::Round(($fr / $sz) * 100.0, 1) } else { 0.0 })
            $logicalDisks.Add([PSCustomObject]@{
                DeviceID   = [string](Get-ToolkitSafeProperty -InputObject $v -PropertyName 'DeviceID' -DefaultValue '')
                VolumeName = [string](Get-ToolkitSafeProperty -InputObject $v -PropertyName 'VolumeName' -DefaultValue '')
                FileSystem = [string](Get-ToolkitSafeProperty -InputObject $v -PropertyName 'FileSystem' -DefaultValue '')
                SizeGB     = [math]::Round($sz / 1GB, 2)
                FreeGB     = [math]::Round($fr / 1GB, 2)
                FreePct    = $pct
            })
        }
    } catch {}

    try {
        [object[]]$gpus = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop)
        foreach ($g in $gpus) {
            $dd = Get-ToolkitSafeProperty -InputObject $g -PropertyName 'DriverDate' -DefaultValue $null
            $ddStr = ''
            if ($null -ne $dd) {
                try { $ddStr = ([datetime]$dd).ToString('yyyy-MM-dd') } catch { $ddStr = [string]$dd }
            }
            $gpuAdapters.Add([PSCustomObject]@{
                Name          = [string](Get-ToolkitSafeProperty -InputObject $g -PropertyName 'Name' -DefaultValue 'Unknown')
                DriverVersion = [string](Get-ToolkitSafeProperty -InputObject $g -PropertyName 'DriverVersion' -DefaultValue '')
                DriverDate    = $ddStr
                Status        = [string](Get-ToolkitSafeProperty -InputObject $g -PropertyName 'Status' -DefaultValue '')
                ErrorCode     = [string](Get-ToolkitSafeProperty -InputObject $g -PropertyName 'ConfigManagerErrorCode' -DefaultValue '')
            })
        }
    } catch {}

    # Read-only BitLocker status of the Windows drive from the shared Toolkit-BitLockerStatus component
    # (Win32_EncryptableVolume, then the BitLocker module). manage-bde text is translated on
    # non-English Windows, so the old English 'Protection Status:' match found nothing there.
    if (-not [string]::IsNullOrWhiteSpace($env:SystemDrive)) {
        try { $bitLockerSummary = Format-EvdBitLockerSummary -State (Get-ToolkitBitLockerState -MountPoint $env:SystemDrive) } catch {}
    }

    # CPU clock sample (locale-independent perf class): Task Manager's "Speed" is ProcessorFrequency
    # (the base clock) x PercentProcessorPerformance / 100, so this shows whether a "stuck at base
    # clock" reading is real or only how the value is displayed.
    $cpuClock = 'Unavailable'
    try {
        $pi = Get-CimInstance -ClassName Win32_PerfFormattedData_Counters_ProcessorInformation -Filter "Name='_Total'" -ErrorAction Stop | Select-Object -First 1
        $freq = [double](Get-ToolkitSafeProperty -InputObject $pi -PropertyName 'ProcessorFrequency' -DefaultValue 0)
        $perf = [double](Get-ToolkitSafeProperty -InputObject $pi -PropertyName 'PercentProcessorPerformance' -DefaultValue 0)
        $util = [double](Get-ToolkitSafeProperty -InputObject $pi -PropertyName 'PercentProcessorUtility' -DefaultValue 0)
        if ($freq -gt 0) {
            $cpuClock = 'Base=' + $freq + ' MHz | Performance=' + $perf + '% | Effective~' + [math]::Round($freq * $perf / 100.0) + ' MHz | Utility=' + $util + '% (single idle-time sample)'
        }
    } catch {}

    # Active power plan (powercfg output is localized; the GUID and the name in brackets are not parsed by words)
    $powerPlan = 'Unknown'
    $powercfg = Join-Path $env:SystemRoot 'System32\powercfg.exe'
    if (Test-Path -LiteralPath $powercfg) {
        $pcRes = Invoke-ToolkitNativeCommand -FilePath $powercfg -Arguments @('/getactivescheme')
        $pcLine = @($pcRes.Output | Where-Object { $_ -match '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}' } | Select-Object -First 1)
        if ((Get-ToolkitItemCount $pcLine) -gt 0 -and [string]$pcLine[0] -match '([0-9a-fA-F-]{36})\s*\((.+)\)') { $powerPlan = $Matches[2].Trim() + ' {' + $Matches[1] + '}' }
    }

    # Fast Startup (hybrid shutdown): when on, "Shut down" does not reset LastBootUpTime / uptime
    $fastStartup = 'Unknown'
    try {
        $pwrKey = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -ErrorAction Stop
        $hb = Get-ToolkitSafeProperty -InputObject $pwrKey -PropertyName 'HiberbootEnabled' -DefaultValue $null
        if ($null -ne $hb) { $fastStartup = $(if ([int]$hb -eq 1) { 'On' } else { 'Off' }) }
    } catch {}

    # Pending restart: shared Toolkit-PendingReboot (CBS, Windows Update, pending.xml, computer rename;
    # 64-bit registry view). PendingFileRenameOperations is only counted: installers, antivirus and
    # driver updates leave entries there on healthy PCs, so it never raises the PendingReboot warning.
    $pendingFileRenames = 0
    try {
        $pr = Get-ToolkitPendingReboot
        foreach ($r in @($pr.Reasons)) { $pendingReasons.Add([string]$r) }
        $pendingFileRenames = [int]$pr.PendingFileRenameCount
    } catch {}

    # Stopped Automatic-start services (excluding DelayedAutoStart, trigger-start and common one-shot services).
    # Trigger-start services are detected from the locale-independent Services\<name>\TriggerInfo registry key
    # (the same data 'sc qtriggerinfo' reads); Windows starts and stops these on demand, so 'stopped' is normal.
    # A stopped service only counts as a fault when it exited with a non-zero Win32 exit code (Failed=True).
    $benignStopped = @('MapsBroker', 'sppsvc', 'WbioSrvc', 'RemoteRegistry', 'edgeupdate', 'gupdate', 'TrustedInstaller', 'UsoSvc', 'WaaSMedicSvc', 'DoSvc', 'CDPSvc', 'OneSyncSvc', 'clr_optimization_v4.0.30319_32', 'clr_optimization_v4.0.30319_64')
    try {
        [object[]]$svcs = @(Get-CimInstance -ClassName Win32_Service -Filter "StartMode='Auto' AND State<>'Running'" -ErrorAction Stop)
        foreach ($s in $svcs) {
            $sName = [string](Get-ToolkitSafeProperty -InputObject $s -PropertyName 'Name' -DefaultValue '')
            if ($sName -in $benignStopped) { continue }
            $delayed = [bool](Get-ToolkitSafeProperty -InputObject $s -PropertyName 'DelayedAutoStart' -DefaultValue $false)
            if ($delayed) { continue }
            $isTriggerStart = $false
            if (-not [string]::IsNullOrEmpty($sName)) {
                try { $isTriggerStart = Test-Path -LiteralPath ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $sName + '\TriggerInfo') } catch { $isTriggerStart = $false }
            }
            if ($isTriggerStart) { continue }
            $sExit = [string](Get-ToolkitSafeProperty -InputObject $s -PropertyName 'ExitCode' -DefaultValue '')
            $stoppedAutoSvcs.Add([PSCustomObject]@{
                Name        = $sName
                DisplayName = [string](Get-ToolkitSafeProperty -InputObject $s -PropertyName 'DisplayName' -DefaultValue '')
                State       = [string](Get-ToolkitSafeProperty -InputObject $s -PropertyName 'State' -DefaultValue '')
                ExitCode    = $sExit
                Failed      = (-not [string]::IsNullOrEmpty($sExit) -and $sExit -ne '0')
            })
        }
    } catch {}

    return [PSCustomObject]@{
        Manufacturer        = $manufacturer.Trim()
        Model               = $model.Trim()
        SystemSKU           = $systemSku
        BiosVersion         = $biosVersion.Trim()
        BiosDate            = $biosDate
        CpuSummary          = $cpuSummary
        CpuClockSample      = $cpuClock
        PowerPlan           = $powerPlan
        FastStartup         = $fastStartup
        TotalRamGB          = $totalRamGB
        FreeRamGB           = $freeRamGB
        RamFreePct          = $ramFreePct
        BitLockerStatus     = $bitLockerSummary
        LogicalDisks        = @($logicalDisks.ToArray())
        GpuAdapters         = @($gpuAdapters.ToArray())
        PendingReboot       = ((Get-ToolkitItemCount $pendingReasons) -gt 0)
        PendingReasons      = @($pendingReasons.ToArray())
        PendingFileRenames  = $pendingFileRenames
        StoppedAutoServices = @($stoppedAutoSvcs.ToArray())
    }
}

function Read-EvdTimedChoice {
    # Wrapper: while the menu waits for a key, the shared Toolkit-Activity title and taskbar
    # show "waiting for input" (same as Read-ToolkitTypedConfirmation), then the running state returns.
    param(
        [Parameter(Mandatory = $true)]
        [string]$Prompt,
        [Parameter(Mandatory = $true)]
        [string]$Choices,
        [Parameter(Mandatory = $true)]
        [string]$DefaultChoice,
        [Parameter(Mandatory = $false)]
        [int]$TimeoutSeconds = 30
    )
    try { Set-ToolkitActivityWaiting -Waiting $true } catch {}
    try {
        return (Read-EvdTimedChoiceCore -Prompt $Prompt -Choices $Choices -DefaultChoice $DefaultChoice -TimeoutSeconds $TimeoutSeconds)
    } finally {
        try { Set-ToolkitActivityWaiting -Waiting $false } catch {}
    }
}

function Read-EvdTimedChoiceCore {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Prompt,
        [Parameter(Mandatory = $true)]
        [string]$Choices,
        [Parameter(Mandatory = $true)]
        [string]$DefaultChoice,
        [Parameter(Mandatory = $false)]
        [int]$TimeoutSeconds = 30
    )
    if (-not (Test-ToolkitInteractiveSession)) {
        return $DefaultChoice
    }
    $validKeys = $Choices.ToUpperInvariant()

    # Primary path: read keys straight from the console. The prompt is written with Write-Host first, so it
    # is visible immediately (the old 'choice.exe | Out-Host' pipe buffered the newline-less prompt until a
    # key was pressed or the timeout expired). ENTER accepts the default; invalid keys are ignored.
    $consoleOk = $false
    try {
        if (-not [Console]::IsInputRedirected) {
            while ([Console]::KeyAvailable) { [void][Console]::ReadKey($true) }
            $consoleOk = $true
        }
    } catch {
        $consoleOk = $false
    }
    if ($consoleOk) {
        Write-Host $Prompt -NoNewline
        $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
        try {
            while ([DateTime]::UtcNow -lt $deadline) {
                if (-not [Console]::KeyAvailable) {
                    Start-Sleep -Milliseconds 50
                    continue
                }
                $keyInfo = [Console]::ReadKey($true)
                if ($keyInfo.Key -eq [ConsoleKey]::Enter) {
                    Write-Host $DefaultChoice
                    return $DefaultChoice
                }
                $typed = ([string]$keyInfo.KeyChar).ToUpperInvariant()
                if ($typed.Length -eq 1 -and $validKeys.Contains($typed)) {
                    Write-Host $typed
                    return $Choices.Substring($validKeys.IndexOf($typed), 1)
                }
            }
            Write-Host ($DefaultChoice + ' (timed out, using default)')
            return $DefaultChoice
        } catch {
            Write-Host ''
            Write-Host ('[INFO] Console key read failed; using default ' + $DefaultChoice + '.') -ForegroundColor DarkGray
            return $DefaultChoice
        }
    }

    # Fallback: choice.exe sharing this console (no pipe, so its prompt is shown immediately)
    $choiceExe = Join-Path $env:SystemRoot 'System32\choice.exe'
    if (-not (Test-Path -LiteralPath $choiceExe)) {
        return $DefaultChoice
    }
    try {
        $safePrompt = $Prompt.Replace([string][char]34, [string][char]39)
        $choiceArgs = '/C ' + $Choices + ' /T ' + $TimeoutSeconds + ' /D ' + $DefaultChoice + ' /N /M ' + [char]34 + $safePrompt + [char]34
        $proc = Start-Process -FilePath $choiceExe -ArgumentList $choiceArgs -NoNewWindow -Wait -PassThru -ErrorAction Stop
        $code = [int]$proc.ExitCode
        if ($code -ge 1 -and $code -le $Choices.Length) {
            return $Choices.Substring($code - 1, 1)
        }
    } catch {}
    return $DefaultChoice
}

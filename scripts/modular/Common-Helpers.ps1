# Common-Helpers.ps1 -- Module 2: Safe Helpers, Native Runner & Detailed System Context
# Version: 2.5.0 (Extracted from standalone Invoke-EventViewerDiagnostics.cmd)
# Encoding: Pure 7-bit ASCII, strict CRLF, zero BOM. Dot-source in PowerShell 5.1+ / 7.x.
Set-StrictMode -Version 2.0

# ============================================================================
# MODULE 2: SAFE HELPERS, NATIVE RUNNER & DETAILED SYSTEM CONTEXT
# ============================================================================
function Get-SafeProperty {
    param(
        [Parameter(Mandatory = $false)]
        $InputObject,
        [Parameter(Mandatory = $true)]
        [string]$PropertyName,
        [Parameter(Mandatory = $false)]
        $DefaultValue = $null
    )
    if ($null -eq $InputObject) { return $DefaultValue }
    $prop = $InputObject.PSObject.Properties[$PropertyName]
    if ($null -eq $prop) { return $DefaultValue }
    if ($null -eq $prop.Value) { return $DefaultValue }
    return $prop.Value
}

function Get-ItemCount {
    param(
        [Parameter(Mandatory = $false)]
        $Items
    )
    if ($null -eq $Items) { return 0 }
    if ($Items -is [System.Array]) { return $Items.Count }
    if ($Items -is [System.Collections.ICollection]) { return $Items.Count }
    return 1
}

function Invoke-NativeCommand {
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,
        [Parameter(Mandatory = $false)]
        [string[]]$Arguments = @()
    )
    # Prevent Windows PowerShell 5.1 ErrorActionPreference=Stop from throwing
    # terminating NativeCommandError when stderr is redirected with 2>&1
    $prevEap = $ErrorActionPreference
    $lines = New-Object System.Collections.Generic.List[string]
    $code = -1
    try {
        $ErrorActionPreference = 'Continue'
        $rawOut = @(& $FilePath @Arguments 2>&1)
        $code = $LASTEXITCODE
        foreach ($item in $rawOut) {
            if ($null -ne $item) {
                $lines.Add([string]$item)
            }
        }
    } catch {
        $lines.Add($_.Exception.Message)
        if ($code -eq 0 -or $code -eq -1) { $code = 1 }
    } finally {
        $ErrorActionPreference = $prevEap
    }
    return [PSCustomObject]@{
        ExitCode = $code
        Output   = @($lines.ToArray())
    }
}

function Test-IsAdministrator {
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($id)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {
        return $false
    }
}

function Test-IsInteractiveSession {
    if ($env:EVD_NONINTERACTIVE -eq '1') { return $false }
    try {
        if (-not [Environment]::UserInteractive) { return $false }
        if ([Console]::IsInputRedirected) { return $false }
        return $true
    } catch {
        return $false
    }
}

function Get-HostEnvironmentInfo {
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
        if (Test-Path -LiteralPath $cvPath) {
            $cv = Get-ItemProperty -LiteralPath $cvPath -ErrorAction Stop
            $releaseDisplay = [string](Get-SafeProperty -InputObject $cv -PropertyName 'DisplayVersion' -DefaultValue '')
            if ([string]::IsNullOrWhiteSpace($releaseDisplay)) {
                $releaseDisplay = [string](Get-SafeProperty -InputObject $cv -PropertyName 'ReleaseId' -DefaultValue '')
            }
            $ubrVal = Get-SafeProperty -InputObject $cv -PropertyName 'UBR' -DefaultValue $null
            if ($null -ne $ubrVal) { $ubr = [string]$ubrVal }
            $installType = [string](Get-SafeProperty -InputObject $cv -PropertyName 'InstallationType' -DefaultValue '')
            if ($installType -like '*Core*') { $isServerCore = $true }
        }
    } catch {
        $cv = $null
    }

    try {
        $slPath = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Server\ServerLevels'
        if (Test-Path -LiteralPath $slPath) {
            $sl = Get-ItemProperty -LiteralPath $slPath -ErrorAction Stop
            $guiShell = Get-SafeProperty -InputObject $sl -PropertyName 'Server-Gui-Shell' -DefaultValue $null
            $srvCore = Get-SafeProperty -InputObject $sl -PropertyName 'ServerCore' -DefaultValue $null
            if ($srvCore -eq 1 -and ($null -eq $guiShell -or $guiShell -eq 0)) {
                $isServerCore = $true
            }
        }
    } catch {}

    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        $caption = [string](Get-SafeProperty -InputObject $os -PropertyName 'Caption' -DefaultValue $caption)
        $version = [string](Get-SafeProperty -InputObject $os -PropertyName 'Version' -DefaultValue $version)
        $build = [string](Get-SafeProperty -InputObject $os -PropertyName 'BuildNumber' -DefaultValue $build)
        $arch = [string](Get-SafeProperty -InputObject $os -PropertyName 'OSArchitecture' -DefaultValue $arch)
        $productType = [int](Get-SafeProperty -InputObject $os -PropertyName 'ProductType' -DefaultValue 1)
        $lastBoot = Get-SafeProperty -InputObject $os -PropertyName 'LastBootUpTime' -DefaultValue $null
        if ($null -ne $lastBoot) {
            try { $uptimeHours = [math]::Round(((Get-Date) - [datetime]$lastBoot).TotalHours, 1) } catch { $uptimeHours = -1.0 }
        }
    } catch {
        $contextSource = 'RegistryFallback'
        if ($null -ne $cv) {
            $regProd = [string](Get-SafeProperty -InputObject $cv -PropertyName 'ProductName' -DefaultValue '')
            if (-not [string]::IsNullOrWhiteSpace($regProd)) { $caption = $regProd }
            $regBuild = [string](Get-SafeProperty -InputObject $cv -PropertyName 'CurrentBuildNumber' -DefaultValue '')
            if (-not [string]::IsNullOrWhiteSpace($regBuild)) { $build = $regBuild }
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

function Get-DetailedSystemProfile {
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
    $logicalDisks = New-Object System.Collections.Generic.List[object]
    $gpuAdapters = New-Object System.Collections.Generic.List[object]
    $pendingReasons = New-Object System.Collections.Generic.List[string]
    $stoppedAutoSvcs = New-Object System.Collections.Generic.List[object]

    try {
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
        $manufacturer = [string](Get-SafeProperty -InputObject $cs -PropertyName 'Manufacturer' -DefaultValue 'Unknown')
        $model = [string](Get-SafeProperty -InputObject $cs -PropertyName 'Model' -DefaultValue 'Unknown')
        $systemSku = ([string](Get-SafeProperty -InputObject $cs -PropertyName 'SystemSKUNumber' -DefaultValue '')).Trim()
        $totBytes = [double](Get-SafeProperty -InputObject $cs -PropertyName 'TotalPhysicalMemory' -DefaultValue 0)
        if ($totBytes -gt 0) { $totalRamGB = [math]::Round($totBytes / 1GB, 2) }
    } catch {}

    try {
        $osMem = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        $freeKB = [double](Get-SafeProperty -InputObject $osMem -PropertyName 'FreePhysicalMemory' -DefaultValue 0)
        $totKB = [double](Get-SafeProperty -InputObject $osMem -PropertyName 'TotalVisibleMemorySize' -DefaultValue 0)
        if ($totKB -gt 0) {
            if ($totalRamGB -le 0) { $totalRamGB = [math]::Round($totKB / 1MB, 2) }
            $freeRamGB = [math]::Round($freeKB / 1MB, 2)
            $ramFreePct = [math]::Round(($freeKB / $totKB) * 100.0, 1)
        }
    } catch {}

    try {
        $bios = Get-CimInstance -ClassName Win32_BIOS -ErrorAction Stop
        $biosVersion = [string](Get-SafeProperty -InputObject $bios -PropertyName 'SMBIOSBIOSVersion' -DefaultValue 'Unknown')
        $bd = Get-SafeProperty -InputObject $bios -PropertyName 'ReleaseDate' -DefaultValue $null
        if ($null -ne $bd) {
            try { $biosDate = ([datetime]$bd).ToString('yyyy-MM-dd') } catch { $biosDate = [string]$bd }
        }
    } catch {}

    try {
        [object[]]$cpus = @(Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop)
        if ((Get-ItemCount $cpus) -gt 0) {
            $c0 = $cpus[0]
            $cName = ([string](Get-SafeProperty -InputObject $c0 -PropertyName 'Name' -DefaultValue 'Unknown')).Trim()
            $cores = [int](Get-SafeProperty -InputObject $c0 -PropertyName 'NumberOfCores' -DefaultValue 0)
            $logical = [int](Get-SafeProperty -InputObject $c0 -PropertyName 'NumberOfLogicalProcessors' -DefaultValue 0)
            $cpuSummary = ($cName + ' (' + (Get-ItemCount $cpus) + ' socket(s), ' + $cores + 'C/' + $logical + 'T)')
        }
    } catch {}

    try {
        [object[]]$vols = @(Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction Stop)
        foreach ($v in $vols) {
            $sz = [double](Get-SafeProperty -InputObject $v -PropertyName 'Size' -DefaultValue 0)
            $fr = [double](Get-SafeProperty -InputObject $v -PropertyName 'FreeSpace' -DefaultValue 0)
            $pct = $(if ($sz -gt 0) { [math]::Round(($fr / $sz) * 100.0, 1) } else { 0.0 })
            $logicalDisks.Add([PSCustomObject]@{
                DeviceID   = [string](Get-SafeProperty -InputObject $v -PropertyName 'DeviceID' -DefaultValue '')
                VolumeName = [string](Get-SafeProperty -InputObject $v -PropertyName 'VolumeName' -DefaultValue '')
                FileSystem = [string](Get-SafeProperty -InputObject $v -PropertyName 'FileSystem' -DefaultValue '')
                SizeGB     = [math]::Round($sz / 1GB, 2)
                FreeGB     = [math]::Round($fr / 1GB, 2)
                FreePct    = $pct
            })
        }
    } catch {}

    try {
        [object[]]$gpus = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop)
        foreach ($g in $gpus) {
            $dd = Get-SafeProperty -InputObject $g -PropertyName 'DriverDate' -DefaultValue $null
            $ddStr = ''
            if ($null -ne $dd) {
                try { $ddStr = ([datetime]$dd).ToString('yyyy-MM-dd') } catch { $ddStr = [string]$dd }
            }
            $gpuAdapters.Add([PSCustomObject]@{
                Name          = [string](Get-SafeProperty -InputObject $g -PropertyName 'Name' -DefaultValue 'Unknown')
                DriverVersion = [string](Get-SafeProperty -InputObject $g -PropertyName 'DriverVersion' -DefaultValue '')
                DriverDate    = $ddStr
                Status        = [string](Get-SafeProperty -InputObject $g -PropertyName 'Status' -DefaultValue '')
                ErrorCode     = [string](Get-SafeProperty -InputObject $g -PropertyName 'ConfigManagerErrorCode' -DefaultValue '')
            })
        }
    } catch {}

    # Read-only BitLocker status on OS drive via Invoke-NativeCommand (PS 5.x stderr-safe)
    $bdeExe = Join-Path $env:SystemRoot 'System32\manage-bde.exe'
    if ((Test-Path -LiteralPath $bdeExe) -and (-not [string]::IsNullOrWhiteSpace($env:SystemDrive))) {
        $bdeRes = Invoke-NativeCommand -FilePath $bdeExe -Arguments @('-status', $env:SystemDrive)
        $protLine = @($bdeRes.Output | Where-Object { $_ -match 'Protection Status:' } | Select-Object -First 1)
        $pctLine  = @($bdeRes.Output | Where-Object { $_ -match 'Percentage Encrypted:' } | Select-Object -First 1)
        if ((Get-ItemCount $protLine) -gt 0) {
            $bitLockerSummary = ([string]$protLine[0]).Trim()
            if ((Get-ItemCount $pctLine) -gt 0) {
                $bitLockerSummary += ' | ' + ([string]$pctLine[0]).Trim()
            }
        }
    }

    # Read-only official Windows Pending Reboot markers (only CBS and Windows Update count as a real pending reboot)
    $pendingFileRenames = 0
    try {
        if (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') {
            $pendingReasons.Add('CBS\RebootPending')
        }
        if (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') {
            $pendingReasons.Add('WindowsUpdate\RebootRequired')
        }
        $smPath = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager'
        if (Test-Path -LiteralPath $smPath) {
            $sm = Get-ItemProperty -LiteralPath $smPath -ErrorAction SilentlyContinue
            $pfro = Get-SafeProperty -InputObject $sm -PropertyName 'PendingFileRenameOperations' -DefaultValue $null
            # PendingFileRenameOperations is informational only: installers, AV and driver updates leave
            # entries here on healthy PCs, so it never raises the PendingReboot warning on its own.
            if ($null -ne $pfro -and (Get-ItemCount @($pfro)) -gt 0) {
                $pendingFileRenames = (Get-ItemCount @($pfro))
            }
        }
    } catch {}

    # Stopped Automatic-start services (excluding DelayedAutoStart, trigger-start and common one-shot services).
    # Trigger-start services are detected from the locale-independent Services\<name>\TriggerInfo registry key
    # (the same data 'sc qtriggerinfo' reads); Windows starts and stops these on demand, so 'stopped' is normal.
    # A stopped service only counts as a fault when it exited with a non-zero Win32 exit code (Failed=True).
    $benignStopped = @('MapsBroker', 'sppsvc', 'WbioSrvc', 'RemoteRegistry', 'edgeupdate', 'gupdate', 'TrustedInstaller', 'UsoSvc', 'WaaSMedicSvc', 'DoSvc', 'CDPSvc', 'OneSyncSvc', 'clr_optimization_v4.0.30319_32', 'clr_optimization_v4.0.30319_64')
    try {
        [object[]]$svcs = @(Get-CimInstance -ClassName Win32_Service -Filter "StartMode='Auto' AND State<>'Running'" -ErrorAction Stop)
        foreach ($s in $svcs) {
            $sName = [string](Get-SafeProperty -InputObject $s -PropertyName 'Name' -DefaultValue '')
            if ($sName -in $benignStopped) { continue }
            $delayed = [bool](Get-SafeProperty -InputObject $s -PropertyName 'DelayedAutoStart' -DefaultValue $false)
            if ($delayed) { continue }
            $isTriggerStart = $false
            if (-not [string]::IsNullOrEmpty($sName)) {
                try { $isTriggerStart = Test-Path -LiteralPath ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $sName + '\TriggerInfo') } catch { $isTriggerStart = $false }
            }
            if ($isTriggerStart) { continue }
            $sExit = [string](Get-SafeProperty -InputObject $s -PropertyName 'ExitCode' -DefaultValue '')
            $stoppedAutoSvcs.Add([PSCustomObject]@{
                Name        = $sName
                DisplayName = [string](Get-SafeProperty -InputObject $s -PropertyName 'DisplayName' -DefaultValue '')
                State       = [string](Get-SafeProperty -InputObject $s -PropertyName 'State' -DefaultValue '')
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
        TotalRamGB          = $totalRamGB
        FreeRamGB           = $freeRamGB
        RamFreePct          = $ramFreePct
        BitLockerStatus     = $bitLockerSummary
        LogicalDisks        = @($logicalDisks.ToArray())
        GpuAdapters         = @($gpuAdapters.ToArray())
        PendingReboot       = ((Get-ItemCount $pendingReasons) -gt 0)
        PendingReasons      = @($pendingReasons.ToArray())
        PendingFileRenames  = $pendingFileRenames
        StoppedAutoServices = @($stoppedAutoSvcs.ToArray())
    }
}

function Read-TimedChoice {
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
    if (-not (Test-IsInteractiveSession)) {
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

function Resolve-WritableOutputDir {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PreferredDir,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]]$Notes
    )
    $pubDocs = $(if (-not [string]::IsNullOrWhiteSpace($env:PUBLIC)) { Join-Path $env:PUBLIC 'Documents' } else { '' })
    $candidates = @($PreferredDir, $env:TEMP, $pubDocs)
    foreach ($dir in $candidates) {
        if ([string]::IsNullOrWhiteSpace($dir)) { continue }
        $cleanDir = $dir.TrimEnd('\')
        if (-not (Test-Path -LiteralPath $cleanDir)) { continue }
        $probe = Join-Path $cleanDir ('.evd_write_test_' + [Guid]::NewGuid().ToString('N') + '.tmp')
        try {
            [System.IO.File]::WriteAllText($probe, 'ok', [System.Text.Encoding]::ASCII)
            Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
            if ($cleanDir -ne $PreferredDir.TrimEnd('\')) {
                if ($null -ne $Notes) { $Notes.Add("Script directory was not writable; output redirected to: $cleanDir") }
                Write-Host ('[WARN] Script directory is not writable; saving output to: ' + $cleanDir) -ForegroundColor Yellow
            }
            return $cleanDir
        } catch {
            continue
        }
    }
    throw 'No writable output directory was found (tested script directory, %TEMP%, and %PUBLIC%\Documents).'
}

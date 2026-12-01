# Export-CompanionDiagnostics.ps1 -- Module 6: Companion Diagnostics (12 Read-Only Collectors)
# Version: 2.5.0 (Extracted from standalone Invoke-EventViewerDiagnostics.cmd)
# Encoding: Pure 7-bit ASCII, strict CRLF, zero BOM. Dot-source in PowerShell 5.1+ / 7.x.
Set-StrictMode -Version 2.0

# ============================================================================
# MODULE 6: COMPANION DIAGNOSTICS (STORAGE, RAC, PNP, HOTFIX, WINRE, SB, DUMPS)
# ============================================================================
function Read-SharedLogTail {
    param(
        [Parameter(Mandatory = $true)]
        [string]$SourcePath,
        [Parameter(Mandatory = $false)]
        [string]$DestPath = '',
        [Parameter(Mandatory = $false)]
        [string]$ContainsFilter = '',
        [Parameter(Mandatory = $false)]
        [int]$TailLines = 500
    )
    if (-not (Test-Path -LiteralPath $SourcePath)) {
        return [PSCustomObject]@{ Found = $false; LinesWritten = 0; Note = 'File not found'; Lines = @() }
    }
    $queue = New-Object 'System.Collections.Generic.Queue[string]'
    $hasFilter = (-not [string]::IsNullOrEmpty($ContainsFilter))
    $fs = $null
    $sr = $null
    try {
        $shareFlags = [System.IO.FileShare]([System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete)
        $fs = New-Object System.IO.FileStream($SourcePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, $shareFlags)
        $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8, $true)
        while (-not $sr.EndOfStream) {
            $line = $sr.ReadLine()
            if ($hasFilter -and ($line.IndexOf($ContainsFilter, [System.StringComparison]::Ordinal) -lt 0)) { continue }
            if ($queue.Count -ge $TailLines) { [void]$queue.Dequeue() }
            $queue.Enqueue($line)
        }
        [string[]]$outArr = @($queue.ToArray())
        if (-not [string]::IsNullOrWhiteSpace($DestPath)) {
            [System.IO.File]::WriteAllLines($DestPath, $outArr, [System.Text.Encoding]::UTF8)
        }
        return [PSCustomObject]@{ Found = $true; LinesWritten = (Get-ItemCount $outArr); Note = 'OK'; Lines = $outArr }
    } catch {
        return [PSCustomObject]@{ Found = $true; LinesWritten = 0; Note = $_.Exception.Message; Lines = @() }
    } finally {
        if ($null -ne $sr) { $sr.Dispose() }
        if ($null -ne $fs) { $fs.Dispose() }
    }
}

function Export-CompanionDiagnostics {
    param(
        [Parameter(Mandatory = $false)]
        [string]$CompDir = '',
        [Parameter(Mandatory = $true)]
        [datetime]$Since,
        [Parameter(Mandatory = $true)]
        $HostInfo,
        [Parameter(Mandatory = $false)]
        [bool]$ExportFiles = $true,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]]$Notes
    )
    $doWrite = ($ExportFiles -and (-not [string]::IsNullOrWhiteSpace($CompDir)))
    if ($doWrite) {
        Write-Host '[BUNDLE 2/4] Collecting companion hardware, reliability, PnP, WinRE, Secure Boot, dumps & servicing logs...' -ForegroundColor Cyan
        [void](New-Item -ItemType Directory -Path $CompDir -Force)
    } else {
        Write-Host '[COMPANION] Collecting hardware, reliability, PnP, WinRE, Secure Boot, dumps & servicing telemetry for AI report...' -ForegroundColor Cyan
    }

    $writeCsvOrHeader = {
        param([string]$FileName, [object[]]$Rows, [string]$HeaderLine)
        if (-not $doWrite) { return }
        $targetPath = Join-Path $CompDir $FileName
        if ((Get-ItemCount $Rows) -gt 0) {
            $Rows | Export-Csv -LiteralPath $targetPath -NoTypeInformation -Encoding UTF8
        } else {
            [System.IO.File]::WriteAllText($targetPath, ($HeaderLine + [Environment]::NewLine), [System.Text.Encoding]::UTF8)
        }
    }

    # 1. Storage Reliability Counters (with Win32_DiskDrive fallback)
    Set-TerminalProgress -State 1 -Percent 81
    $storageRows = New-Object System.Collections.Generic.List[object]
    $storageCollected = $false
    $hasStorageCmdlets = ($null -ne (Get-Command -Name 'Get-PhysicalDisk' -ErrorAction SilentlyContinue)) -and ($null -ne (Get-Command -Name 'Get-StorageReliabilityCounter' -ErrorAction SilentlyContinue))
    if ($hasStorageCmdlets) {
        try {
            [object[]]$disks = @(Get-PhysicalDisk -ErrorAction Stop)
            foreach ($d in $disks) {
                $rc = $null
                $rcStatus = 'OK'
                try { $rc = $d | Get-StorageReliabilityCounter -ErrorAction Stop } catch { $rcStatus = 'UnsupportedOrVirtual' }
                $sizeBytes = [double](Get-SafeProperty -InputObject $d -PropertyName 'Size' -DefaultValue 0)
                $storageRows.Add([PSCustomObject]@{
                    DeviceId                = [string](Get-SafeProperty -InputObject $d -PropertyName 'DeviceId' -DefaultValue '')
                    FriendlyName            = [string](Get-SafeProperty -InputObject $d -PropertyName 'FriendlyName' -DefaultValue '')
                    MediaType               = [string](Get-SafeProperty -InputObject $d -PropertyName 'MediaType' -DefaultValue '')
                    BusType                 = [string](Get-SafeProperty -InputObject $d -PropertyName 'BusType' -DefaultValue '')
                    HealthStatus            = [string](Get-SafeProperty -InputObject $d -PropertyName 'HealthStatus' -DefaultValue '')
                    OperationalStatus       = [string]((Get-SafeProperty -InputObject $d -PropertyName 'OperationalStatus' -DefaultValue '') -join ';')
                    SizeGB                  = [math]::Round($sizeBytes / 1GB, 2)
                    CounterStatus           = $rcStatus
                    Temperature             = (Get-SafeProperty -InputObject $rc -PropertyName 'Temperature' -DefaultValue '')
                    TemperatureMax          = (Get-SafeProperty -InputObject $rc -PropertyName 'TemperatureMax' -DefaultValue '')
                    Wear                    = (Get-SafeProperty -InputObject $rc -PropertyName 'Wear' -DefaultValue '')
                    PowerOnHours            = (Get-SafeProperty -InputObject $rc -PropertyName 'PowerOnHours' -DefaultValue '')
                    ReadErrorsTotal         = (Get-SafeProperty -InputObject $rc -PropertyName 'ReadErrorsTotal' -DefaultValue '')
                    ReadErrorsUncorrected   = (Get-SafeProperty -InputObject $rc -PropertyName 'ReadErrorsUncorrected' -DefaultValue '')
                    WriteErrorsTotal        = (Get-SafeProperty -InputObject $rc -PropertyName 'WriteErrorsTotal' -DefaultValue '')
                    WriteErrorsUncorrected  = (Get-SafeProperty -InputObject $rc -PropertyName 'WriteErrorsUncorrected' -DefaultValue '')
                    ReadLatencyMax          = (Get-SafeProperty -InputObject $rc -PropertyName 'ReadLatencyMax' -DefaultValue '')
                    WriteLatencyMax         = (Get-SafeProperty -InputObject $rc -PropertyName 'WriteLatencyMax' -DefaultValue '')
                    FlushLatencyMax         = (Get-SafeProperty -InputObject $rc -PropertyName 'FlushLatencyMax' -DefaultValue '')
                    StartStopCycleCount     = (Get-SafeProperty -InputObject $rc -PropertyName 'StartStopCycleCount' -DefaultValue '')
                    LoadUnloadCycleCount    = (Get-SafeProperty -InputObject $rc -PropertyName 'LoadUnloadCycleCount' -DefaultValue '')
                })
            }
            if ((Get-ItemCount $storageRows) -gt 0) {
                $storageCollected = $true
                Write-Host ('  - [OK]   Storage Reliability Counters : ' + (Get-ItemCount $storageRows) + ' physical disk(s) inspected') -ForegroundColor Green
            }
        } catch {
            if ($null -ne $Notes) { $Notes.Add('Get-PhysicalDisk / Get-StorageReliabilityCounter fell back to Win32_DiskDrive: ' + $_.Exception.Message) }
        }
    }
    if (-not $storageCollected) {
        try {
            [object[]]$cimDisks = @(Get-CimInstance -ClassName Win32_DiskDrive -ErrorAction Stop)
            foreach ($cd in $cimDisks) {
                $cSize = [double](Get-SafeProperty -InputObject $cd -PropertyName 'Size' -DefaultValue 0)
                $storageRows.Add([PSCustomObject]@{
                    DeviceId                = [string](Get-SafeProperty -InputObject $cd -PropertyName 'Index' -DefaultValue '')
                    FriendlyName            = [string](Get-SafeProperty -InputObject $cd -PropertyName 'Model' -DefaultValue '')
                    MediaType               = [string](Get-SafeProperty -InputObject $cd -PropertyName 'MediaType' -DefaultValue '')
                    BusType                 = [string](Get-SafeProperty -InputObject $cd -PropertyName 'InterfaceType' -DefaultValue '')
                    HealthStatus            = [string](Get-SafeProperty -InputObject $cd -PropertyName 'Status' -DefaultValue '')
                    OperationalStatus       = [string](Get-SafeProperty -InputObject $cd -PropertyName 'Status' -DefaultValue '')
                    SizeGB                  = [math]::Round($cSize / 1GB, 2)
                    CounterStatus           = 'CimWin32DiskDriveFallback'
                    Temperature             = ''; TemperatureMax = ''; Wear = ''; PowerOnHours = ''
                    ReadErrorsTotal         = ''; ReadErrorsUncorrected = ''; WriteErrorsTotal = ''; WriteErrorsUncorrected = ''
                    ReadLatencyMax          = ''; WriteLatencyMax = ''; FlushLatencyMax = ''; StartStopCycleCount = ''; LoadUnloadCycleCount = ''
                })
            }
            Write-Host ('  - [INFO] Storage Reliability Counters : ' + (Get-ItemCount $storageRows) + ' disk(s) via Win32_DiskDrive fallback') -ForegroundColor Cyan
        } catch {
            Write-Host ('  - [WARN] Storage Reliability Counters : ' + $_.Exception.Message) -ForegroundColor Yellow
            if ($null -ne $Notes) { $Notes.Add('Win32_DiskDrive fallback error: ' + $_.Exception.Message) }
        }
    }
    & $writeCsvOrHeader 'storage_reliability_counters.csv' @($storageRows.ToArray()) '"DeviceId","FriendlyName","MediaType","BusType","HealthStatus","OperationalStatus","SizeGB","CounterStatus","Temperature","TemperatureMax","Wear","PowerOnHours","ReadErrorsTotal","ReadErrorsUncorrected","WriteErrorsTotal","WriteErrorsUncorrected","ReadLatencyMax","WriteLatencyMax","FlushLatencyMax","StartStopCycleCount","LoadUnloadCycleCount"'

    # 2. Win32_ReliabilityRecords
    Set-TerminalProgress -State 1 -Percent 83
    $racRows = New-Object System.Collections.Generic.List[object]
    try {
        [object[]]$racRaw = @(Get-CimInstance -ClassName Win32_ReliabilityRecords -ErrorAction Stop)
        foreach ($r in $racRaw) {
            $tg = Get-SafeProperty -InputObject $r -PropertyName 'TimeGenerated' -DefaultValue $null
            $tgFormatted = ''
            if ($null -ne $tg) {
                try {
                    $tgDt = [datetime]$tg
                    if ((-not $script:CurrentAllTime) -and ($tgDt -lt $Since)) { continue }
                    $tgFormatted = $tgDt.ToString('yyyy-MM-dd HH:mm:ss')
                } catch {
                    $tgFormatted = [string]$tg
                }
            }
            $racRows.Add([PSCustomObject]@{
                TimeGenerated = $tgFormatted
                SourceName    = [string](Get-SafeProperty -InputObject $r -PropertyName 'SourceName' -DefaultValue '')
                ProductName   = [string](Get-SafeProperty -InputObject $r -PropertyName 'ProductName' -DefaultValue '')
                EventId       = [string](Get-SafeProperty -InputObject $r -PropertyName 'EventIdentifier' -DefaultValue '')
                Message       = (([string](Get-SafeProperty -InputObject $r -PropertyName 'Message' -DefaultValue '')) -replace '\r?\n', ' ').Trim()
            })
        }
        Write-Host ('  - [OK]   Win32_ReliabilityRecords     : ' + (Get-ItemCount $racRows) + ' record(s) in lookback window') -ForegroundColor Green
    } catch {
        Write-Host ('  - [WARN] Win32_ReliabilityRecords     : ' + $_.Exception.Message) -ForegroundColor Yellow
        if ($null -ne $Notes) { $Notes.Add('Win32_ReliabilityRecords query error: ' + $_.Exception.Message) }
    }
    [object[]]$racSorted = @($racRows | Sort-Object -Property TimeGenerated -Descending)
    & $writeCsvOrHeader 'reliability_records.csv' $racSorted '"TimeGenerated","SourceName","ProductName","EventId","Message"'

    # 3. PnP Device Errors (Get-PnpDevice + Win32_PnPEntity fallback)
    Set-TerminalProgress -State 1 -Percent 85
    $pnpRows = New-Object System.Collections.Generic.List[object]
    $hasPnpCmdlet = ($null -ne (Get-Command -Name 'Get-PnpDevice' -ErrorAction SilentlyContinue))
    $pnpCollected = $false
    if ($hasPnpCmdlet) {
        try {
            [object[]]$pnpErrs = @(Get-PnpDevice -Status @('Error', 'Degraded') -ErrorAction Stop)
            foreach ($dev in $pnpErrs) {
                $pnpRows.Add([PSCustomObject]@{
                    Status       = [string](Get-SafeProperty -InputObject $dev -PropertyName 'Status' -DefaultValue '')
                    Class        = [string](Get-SafeProperty -InputObject $dev -PropertyName 'Class' -DefaultValue '')
                    FriendlyName = [string](Get-SafeProperty -InputObject $dev -PropertyName 'FriendlyName' -DefaultValue '')
                    InstanceId   = [string](Get-SafeProperty -InputObject $dev -PropertyName 'InstanceId' -DefaultValue '')
                    ProblemCode  = [string](Get-SafeProperty -InputObject $dev -PropertyName 'Problem' -DefaultValue '')
                    Present      = [string](Get-SafeProperty -InputObject $dev -PropertyName 'Present' -DefaultValue '')
                })
            }
            $pnpCollected = $true
        } catch {
            if ([string]$_.FullyQualifiedErrorId -like '*CmdletizationQuery_NotFound*' -or $_.Exception.Message -like '*No MSFT_PnpDevice objects found*') {
                $pnpCollected = $true
            } else {
                if ($null -ne $Notes) { $Notes.Add('Get-PnpDevice fell back to Win32_PnPEntity: ' + $_.Exception.Message) }
            }
        }
    }
    if (-not $pnpCollected) {
        try {
            [object[]]$cimDevs = @(Get-CimInstance -ClassName Win32_PnPEntity -Filter 'ConfigManagerErrorCode <> 0' -ErrorAction Stop)
            foreach ($dev in $cimDevs) {
                $pnpRows.Add([PSCustomObject]@{
                    Status       = [string](Get-SafeProperty -InputObject $dev -PropertyName 'Status' -DefaultValue 'Error')
                    Class        = [string](Get-SafeProperty -InputObject $dev -PropertyName 'PNPClass' -DefaultValue '')
                    FriendlyName = [string](Get-SafeProperty -InputObject $dev -PropertyName 'Name' -DefaultValue '')
                    InstanceId   = [string](Get-SafeProperty -InputObject $dev -PropertyName 'DeviceID' -DefaultValue '')
                    ProblemCode  = [string](Get-SafeProperty -InputObject $dev -PropertyName 'ConfigManagerErrorCode' -DefaultValue '')
                    Present      = [string](Get-SafeProperty -InputObject $dev -PropertyName 'Present' -DefaultValue '')
                })
            }
        } catch {
            if ($null -ne $Notes) { $Notes.Add('Win32_PnPEntity fallback error: ' + $_.Exception.Message) }
        }
    }
    $pnpCount = Get-ItemCount $pnpRows
    Write-Host ('  - [' + $(if ($pnpCount -gt 0) { 'WARN' } else { 'OK' }) + ']   PnP Devices in Error/Degraded: ' + $pnpCount) -ForegroundColor $(if ($pnpCount -gt 0) { 'Yellow' } else { 'Green' })
    & $writeCsvOrHeader 'pnp_device_errors.csv' @($pnpRows.ToArray()) '"Status","Class","FriendlyName","InstanceId","ProblemCode","Present"'

    # 4. Installed Hotfixes (Get-HotFix + Win32_QuickFixEngineering fallback)
    Set-TerminalProgress -State 1 -Percent 87
    $hfRows = New-Object System.Collections.Generic.List[object]
    $hfCollected = $false
    try {
        [object[]]$hotfixes = @(Get-HotFix -ErrorAction Stop)
        foreach ($hf in $hotfixes) {
            $instDate = ''
            $rawDate = $null
            try { $rawDate = Get-SafeProperty -InputObject $hf -PropertyName 'InstalledOn' -DefaultValue $null } catch { $rawDate = $null }
            if ($null -ne $rawDate) {
                try { $instDate = ([datetime]$rawDate).ToString('yyyy-MM-dd') } catch { $instDate = [string]$rawDate }
            }
            $hfRows.Add([PSCustomObject]@{
                HotFixID    = [string](Get-SafeProperty -InputObject $hf -PropertyName 'HotFixID' -DefaultValue '')
                Description = [string](Get-SafeProperty -InputObject $hf -PropertyName 'Description' -DefaultValue '')
                InstalledOn = $instDate
                Caption     = [string](Get-SafeProperty -InputObject $hf -PropertyName 'Caption' -DefaultValue '')
            })
        }
        $hfCollected = $true
        Write-Host ('  - [OK]   Installed Hotfixes (Get-HotFix): ' + (Get-ItemCount $hfRows) + ' update(s)') -ForegroundColor Green
    } catch {
        if ($null -ne $Notes) { $Notes.Add('Get-HotFix fell back to Win32_QuickFixEngineering: ' + $_.Exception.Message) }
    }
    if (-not $hfCollected) {
        try {
            [object[]]$qfe = @(Get-CimInstance -ClassName Win32_QuickFixEngineering -ErrorAction Stop)
            foreach ($hf in $qfe) {
                $instDate = ''
                $rawDate = Get-SafeProperty -InputObject $hf -PropertyName 'InstalledOn' -DefaultValue $null
                if ($null -ne $rawDate -and -not [string]::IsNullOrWhiteSpace([string]$rawDate)) {
                    try { $instDate = ([datetime]$rawDate).ToString('yyyy-MM-dd') } catch { $instDate = [string]$rawDate }
                }
                $hfRows.Add([PSCustomObject]@{
                    HotFixID    = [string](Get-SafeProperty -InputObject $hf -PropertyName 'HotFixID' -DefaultValue '')
                    Description = [string](Get-SafeProperty -InputObject $hf -PropertyName 'Description' -DefaultValue '')
                    InstalledOn = $instDate
                    Caption     = [string](Get-SafeProperty -InputObject $hf -PropertyName 'Caption' -DefaultValue '')
                })
            }
            Write-Host ('  - [INFO] Installed Hotfixes (CIM)     : ' + (Get-ItemCount $hfRows) + ' update(s) via Win32_QuickFixEngineering') -ForegroundColor Cyan
        } catch {
            Write-Host ('  - [WARN] Installed Hotfixes error     : ' + $_.Exception.Message) -ForegroundColor Yellow
            if ($null -ne $Notes) { $Notes.Add('Win32_QuickFixEngineering fallback error: ' + $_.Exception.Message) }
        }
    }
    [object[]]$hfSorted = @($hfRows | Sort-Object -Property InstalledOn -Descending)
    & $writeCsvOrHeader 'installed_hotfixes.csv' $hfSorted '"HotFixID","Description","InstalledOn","Caption"'

    # 5. Windows RE Status (reagentc.exe /info ONLY - zero Wi-Fi credential queries)
    Set-TerminalProgress -State 1 -Percent 89
    $reagentc = Join-Path $env:SystemRoot 'System32\reagentc.exe'
    $winreLines = New-Object System.Collections.Generic.List[string]
    if (Test-Path -LiteralPath $reagentc) {
        $winreLines.Add('=== reagentc.exe /info ===')
        $reInfo = Invoke-NativeCommand -FilePath $reagentc -Arguments @('/info')
        foreach ($l in $reInfo.Output) { $winreLines.Add($l) }
        if ($ExportFiles -and -not [string]::IsNullOrWhiteSpace($CompDir)) {
            [System.IO.File]::WriteAllLines((Join-Path $CompDir 'winre_status.txt'), $winreLines.ToArray(), [System.Text.Encoding]::UTF8)
        }
        if ($reInfo.ExitCode -eq 0) {
            Write-Host '  - [OK]   Windows RE Status (reagentc) : WinRE /info captured (zero Wi-Fi credentials queried)' -ForegroundColor Green
        } else {
            Write-Host ('  - [INFO] Windows RE Status (reagentc) : /info exited ' + $reInfo.ExitCode) -ForegroundColor DarkGray
            if ($null -ne $Notes) { $Notes.Add('reagentc /info exited ' + $reInfo.ExitCode) }
        }
    } else {
        $winreLines.Add('reagentc.exe not found on this host.')
        if ($ExportFiles -and -not [string]::IsNullOrWhiteSpace($CompDir)) {
            [System.IO.File]::WriteAllLines((Join-Path $CompDir 'winre_status.txt'), $winreLines.ToArray(), [System.Text.Encoding]::UTF8)
        }
        Write-Host '  - [INFO] Windows RE Status (reagentc) : reagentc.exe not present' -ForegroundColor DarkGray
    }

    # 6. Secure Boot 2023 CA Servicing Telemetry
    Set-TerminalProgress -State 1 -Percent 90
    $sbEnabled = 'Unknown'
    $sbStatus = 'NotPresent'
    $sbCapable = ''
    $sbError = ''
    $sbErrorEvent = ''
    try {
        $sbStatePath = 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State'
        if (Test-Path -LiteralPath $sbStatePath) {
            $st = Get-ItemProperty -LiteralPath $sbStatePath -ErrorAction Stop
            $sbEnabled = [string](Get-SafeProperty -InputObject $st -PropertyName 'UEFISecureBootEnabled' -DefaultValue 'Unknown')
        }
        $sbSvcPath = 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\Servicing'
        if (Test-Path -LiteralPath $sbSvcPath) {
            $sv = Get-ItemProperty -LiteralPath $sbSvcPath -ErrorAction Stop
            $sbStatus = [string](Get-SafeProperty -InputObject $sv -PropertyName 'UEFICA2023Status' -DefaultValue 'NotPresent')
            $sbCapable = [string](Get-SafeProperty -InputObject $sv -PropertyName 'WindowsUEFICA2023Capable' -DefaultValue '')
            $sbError = [string](Get-SafeProperty -InputObject $sv -PropertyName 'UEFICA2023Error' -DefaultValue '')
            $sbErrorEvent = [string](Get-SafeProperty -InputObject $sv -PropertyName 'UEFICA2023ErrorEvent' -DefaultValue '')
        }
    } catch {
        if ($null -ne $Notes) { $Notes.Add('Secure Boot servicing registry inspection error: ' + $_.Exception.Message) }
    }
    $sbObj = [PSCustomObject]@{
        UEFISecureBootEnabled    = $sbEnabled
        UEFICA2023Status         = $sbStatus
        WindowsUEFICA2023Capable = $sbCapable
        UEFICA2023Error          = $sbError
        UEFICA2023ErrorEvent     = $sbErrorEvent
    }
    if ($ExportFiles -and -not [string]::IsNullOrWhiteSpace($CompDir)) {
        @($sbObj) | Export-Csv -LiteralPath (Join-Path $CompDir 'secure_boot_servicing.csv') -NoTypeInformation -Encoding UTF8
    }
    Write-Host ('  - [OK]   Secure Boot 2023 Servicing   : Enabled=' + $sbEnabled + ', Status=' + $sbStatus + ', Capable=' + $sbCapable) -ForegroundColor Green

    # 7. Crash Dump Inventory (metadata only)
    Set-TerminalProgress -State 1 -Percent 92
    $dumpRows = New-Object System.Collections.Generic.List[object]
    $minidumpDir = Join-Path $env:SystemRoot 'Minidump'
    if (Test-Path -LiteralPath $minidumpDir) {
        try {
            [object[]]$dmps = @(Get-ChildItem -LiteralPath $minidumpDir -Filter '*.dmp' -File -Force -ErrorAction Stop)
            foreach ($f in $dmps) {
                $dumpRows.Add([PSCustomObject]@{
                    DumpType      = 'Minidump'
                    Name          = $f.Name
                    FullPath      = $f.FullName
                    SizeMB        = [math]::Round($f.Length / 1MB, 2)
                    CreationTime  = $f.CreationTime.ToString('yyyy-MM-dd HH:mm:ss')
                    LastWriteTime = $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')
                })
            }
        } catch {
            if ($null -ne $Notes) { $Notes.Add('Minidump enumeration error: ' + $_.Exception.Message) }
        }
    }
    $memDumpPath = Join-Path $env:SystemRoot 'MEMORY.DMP'
    if (Test-Path -LiteralPath $memDumpPath) {
        try {
            $mf = Get-Item -LiteralPath $memDumpPath -Force -ErrorAction Stop
            $dumpRows.Add([PSCustomObject]@{
                DumpType      = 'KernelOrCompleteDump'
                Name          = $mf.Name
                FullPath      = $mf.FullName
                SizeMB        = [math]::Round($mf.Length / 1MB, 2)
                CreationTime  = $mf.CreationTime.ToString('yyyy-MM-dd HH:mm:ss')
                LastWriteTime = $mf.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')
            })
        } catch {
            if ($null -ne $Notes) { $Notes.Add('MEMORY.DMP inspection error: ' + $_.Exception.Message) }
        }
    }
    [object[]]$dumpSorted = @($dumpRows | Sort-Object -Property LastWriteTime -Descending)
    $dumpCount = Get-ItemCount $dumpSorted
    Write-Host ('  - [' + $(if ($dumpCount -gt 0) { 'WARN' } else { 'OK' }) + ']   Crash Dump Inventory         : ' + $dumpCount + ' dump file(s) found (metadata only)') -ForegroundColor $(if ($dumpCount -gt 0) { 'Yellow' } else { 'Green' })
    & $writeCsvOrHeader 'crash_dump_inventory.csv' $dumpSorted '"DumpType","Name","FullPath","SizeMB","CreationTime","LastWriteTime"'

    # 8. CBS.log [SR] tail & dism.log tail
    Set-TerminalProgress -State 1 -Percent 94
    $cbsSrc = Join-Path $env:SystemRoot 'Logs\CBS\CBS.log'
    $cbsDst = $(if ($doWrite) { Join-Path $CompDir 'cbs_sr_tail.txt' } else { '' })
    $cbsRes = Read-SharedLogTail -SourcePath $cbsSrc -DestPath $cbsDst -ContainsFilter '[SR]' -TailLines 500
    if ($cbsRes.Found -and $cbsRes.Note -eq 'OK') {
        Write-Host ('  - [OK]   CBS.log [SR] Tail            : ' + $cbsRes.LinesWritten + ' line(s) captured') -ForegroundColor Green
    } else {
        Write-Host ('  - [INFO] CBS.log [SR] Tail            : ' + $cbsRes.Note) -ForegroundColor DarkGray
        if ($null -ne $Notes) { $Notes.Add('CBS.log tail: ' + $cbsRes.Note) }
    }

    $dismSrc = Join-Path $env:SystemRoot 'Logs\DISM\dism.log'
    $dismDst = $(if ($doWrite) { Join-Path $CompDir 'dism_log_tail.txt' } else { '' })
    $dismRes = Read-SharedLogTail -SourcePath $dismSrc -DestPath $dismDst -ContainsFilter '' -TailLines 500
    if ($dismRes.Found -and $dismRes.Note -eq 'OK') {
        Write-Host ('  - [OK]   dism.log Tail                : ' + $dismRes.LinesWritten + ' line(s) captured') -ForegroundColor Green
    } else {
        Write-Host ('  - [INFO] dism.log Tail                : ' + $dismRes.Note) -ForegroundColor DarkGray
        if ($null -ne $Notes) { $Notes.Add('dism.log tail: ' + $dismRes.Note) }
    }

    # 9. Windows Update Agent COM History (supplements Get-HotFix with CU/Defender/Driver updates)
    Set-TerminalProgress -State 1 -Percent 94
    $wuaRows = New-Object System.Collections.Generic.List[object]
    $wuSess = $null
    $wuSrch = $null
    try {
        $wuSess = New-Object -ComObject Microsoft.Update.Session
        $wuSrch = $wuSess.CreateUpdateSearcher()
        $wuTot = [int]$wuSrch.GetTotalHistoryCount()
        $wuFetch = $(if ($wuTot -gt 200) { 200 } else { $wuTot })
        $wuItems = $(if ($wuFetch -gt 0) { @($wuSrch.QueryHistory(0, $wuFetch)) } else { @() })
        foreach ($wh in $wuItems) {
            if ($null -eq $wh) { continue }
            $rc = Get-SafeProperty -InputObject $wh -PropertyName 'ResultCode' -DefaultValue 0
            $title = [string](Get-SafeProperty -InputObject $wh -PropertyName 'Title' -DefaultValue '')
            if ($rc -ne 2 -or [string]::IsNullOrWhiteSpace($title)) { continue }
            $rawDt = Get-SafeProperty -InputObject $wh -PropertyName 'Date' -DefaultValue $null
            $whDateStr = ''
            if ($null -ne $rawDt) {
                try { $whDateStr = ([datetime]$rawDt).ToString('yyyy-MM-dd HH:mm') } catch { $whDateStr = [string]$rawDt }
            }
            $wuaRows.Add([PSCustomObject]@{ Date = $whDateStr; Title = $title.Trim() })
        }
        Write-Host ('  - [OK]   WUA Update History (COM)     : ' + (Get-ItemCount $wuaRows) + ' installed update(s)') -ForegroundColor Green
    } catch {
        Write-Host ('  - [INFO] WUA Update History (COM)     : Unavailable (' + $_.Exception.Message + ')') -ForegroundColor DarkGray
        if ($null -ne $Notes) { $Notes.Add('WUA COM history note: ' + $_.Exception.Message) }
    } finally {
        if ($null -ne $wuSrch) { try { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($wuSrch) } catch {} }
        if ($null -ne $wuSess) { try { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($wuSess) } catch {} }
    }
    & $writeCsvOrHeader 'wua_update_history.csv' @($wuaRows.ToArray()) '"Date","Title"'

    # 10. Windows Driver Store (pnputil.exe /enum-drivers via Invoke-NativeCommand)
    Set-TerminalProgress -State 1 -Percent 95
    $drvStoreRows = New-Object System.Collections.Generic.List[object]
    $pnpUtilExe = Join-Path $env:SystemRoot 'System32\pnputil.exe'
    if (Test-Path -LiteralPath $pnpUtilExe) {
        $pnpRes = Invoke-NativeCommand -FilePath $pnpUtilExe -Arguments @('/enum-drivers')
        $curDrv = $null
        foreach ($pl in $pnpRes.Output) {
            $t = [string]$pl
            if ($t -match '^\s*Published Name\s*:\s*(.+)$') {
                if ($null -ne $curDrv) { $drvStoreRows.Add([PSCustomObject]$curDrv) }
                $curDrv = [ordered]@{ PublishedName = $Matches[1].Trim(); OriginalName = ''; Provider = ''; Class = ''; Version = ''; Signer = '' }
                continue
            }
            if ($null -eq $curDrv) { continue }
            if ($t -match '^\s*Original Name\s*:\s*(.+)$') { $curDrv['OriginalName'] = $Matches[1].Trim() }
            elseif ($t -match '^\s*Provider Name\s*:\s*(.+)$') { $curDrv['Provider'] = $Matches[1].Trim() }
            elseif ($t -match '^\s*Class Name\s*:\s*(.+)$') { $curDrv['Class'] = $Matches[1].Trim() }
            elseif ($t -match '^\s*Driver Version\s*:\s*(.+)$') { $curDrv['Version'] = $Matches[1].Trim() }
            elseif ($t -match '^\s*Signer Name\s*:\s*(.+)$') { $curDrv['Signer'] = $Matches[1].Trim() }
        }
        if ($null -ne $curDrv) { $drvStoreRows.Add([PSCustomObject]$curDrv) }
        Write-Host ('  - [OK]   Windows Driver Store (OEM)   : ' + (Get-ItemCount $drvStoreRows) + ' driver package(s)') -ForegroundColor Green
    } else {
        Write-Host '  - [INFO] Windows Driver Store (OEM)   : pnputil.exe not present' -ForegroundColor DarkGray
    }
    & $writeCsvOrHeader 'driver_store.csv' @($drvStoreRows.ToArray()) '"PublishedName","OriginalName","Provider","Class","Version","Signer"'

    # 11. Hardware & Signed Driver Versions (Win32_PnPSignedDriver)
    $signedDrvRows = New-Object System.Collections.Generic.List[object]
    try {
        [object[]]$rawSigned = @(Get-CimInstance -ClassName Win32_PnPSignedDriver -ErrorAction Stop | Where-Object { -not [string]::IsNullOrWhiteSpace([string](Get-SafeProperty -InputObject $_ -PropertyName 'DeviceName' -DefaultValue '')) } | Sort-Object -Property DeviceClass, DeviceName)
        foreach ($sd in $rawSigned) {
            $dDate = ''
            $rawDd = Get-SafeProperty -InputObject $sd -PropertyName 'DriverDate' -DefaultValue $null
            if ($null -ne $rawDd) {
                try { $dDate = ([datetime]$rawDd).ToString('yyyy-MM-dd') } catch { $dDate = [string]$rawDd }
            }
            $signedDrvRows.Add([PSCustomObject]@{
                Class        = [string](Get-SafeProperty -InputObject $sd -PropertyName 'DeviceClass' -DefaultValue '')
                DeviceName   = ([string](Get-SafeProperty -InputObject $sd -PropertyName 'DeviceName' -DefaultValue '')).Trim()
                Manufacturer = [string](Get-SafeProperty -InputObject $sd -PropertyName 'Manufacturer' -DefaultValue '')
                Provider     = [string](Get-SafeProperty -InputObject $sd -PropertyName 'DriverProviderName' -DefaultValue '')
                Version      = [string](Get-SafeProperty -InputObject $sd -PropertyName 'DriverVersion' -DefaultValue '')
                DriverDate   = $dDate
                InfName      = [string](Get-SafeProperty -InputObject $sd -PropertyName 'InfName' -DefaultValue '')
                IsSigned     = [string](Get-SafeProperty -InputObject $sd -PropertyName 'IsSigned' -DefaultValue '')
                Signer       = [string](Get-SafeProperty -InputObject $sd -PropertyName 'Signer' -DefaultValue '')
            })
        }
        Write-Host ('  - [OK]   Signed Hardware Drivers      : ' + (Get-ItemCount $signedDrvRows) + ' device(s) catalogued') -ForegroundColor Green
    } catch {
        Write-Host ('  - [INFO] Signed Hardware Drivers      : ' + $_.Exception.Message) -ForegroundColor DarkGray
        if ($null -ne $Notes) { $Notes.Add('Win32_PnPSignedDriver query note: ' + $_.Exception.Message) }
    }
    & $writeCsvOrHeader 'hardware_signed_drivers.csv' @($signedDrvRows.ToArray()) '"Class","DeviceName","Manufacturer","Provider","Version","DriverDate","InfName","IsSigned","Signer"'

    # 12. Installed Programs via Registry Uninstall Keys (NEVER Win32_Product!)
    $progRows = New-Object System.Collections.Generic.List[object]
    $progSeen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($uRoot in @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )) {
        [object[]]$regItems = @()
        try { $regItems = @(Get-ItemProperty -Path $uRoot -ErrorAction SilentlyContinue) } catch { continue }
        foreach ($item in $regItems) {
            $dn = ([string](Get-SafeProperty -InputObject $item -PropertyName 'DisplayName' -DefaultValue '')).Trim()
            if ([string]::IsNullOrWhiteSpace($dn)) { continue }
            $dv = ([string](Get-SafeProperty -InputObject $item -PropertyName 'DisplayVersion' -DefaultValue '')).Trim()
            $pb = ([string](Get-SafeProperty -InputObject $item -PropertyName 'Publisher' -DefaultValue '')).Trim()
            $idRaw = ([string](Get-SafeProperty -InputObject $item -PropertyName 'InstallDate' -DefaultValue '')).Trim()
            if ($idRaw -match '^(\d{4})(\d{2})(\d{2})$') { $idRaw = ($Matches[1] + '-' + $Matches[2] + '-' + $Matches[3]) }
            if (-not $progSeen.Add($dn + '|' + $dv + '|' + $pb)) { continue }
            $progRows.Add([PSCustomObject]@{ Name = $dn; Version = $dv; Publisher = $pb; InstallDate = $idRaw })
        }
    }
    [object[]]$sortedProgs = @($progRows | Sort-Object -Property Name, Version)
    Write-Host ('  - [OK]   Installed Programs (Registry): ' + (Get-ItemCount $sortedProgs) + ' program(s) catalogued') -ForegroundColor Green
    & $writeCsvOrHeader 'installed_programs.csv' $sortedProgs '"Name","Version","Publisher","InstallDate"'
    Write-Host ''

    return [PSCustomObject]@{
        StorageRows       = @($storageRows.ToArray())
        RacRows           = $racSorted
        PnpRows           = @($pnpRows.ToArray())
        HotfixRows        = $hfSorted
        WuaRows           = @($wuaRows.ToArray())
        WinReLines        = @($winreLines.ToArray())
        SecureBoot        = $sbObj
        DumpRows          = $dumpSorted
        CbsResult         = $cbsRes
        DismResult        = $dismRes
        DriverStoreRows   = @($drvStoreRows.ToArray())
        SignedDriverRows  = @($signedDrvRows.ToArray())
        InstalledPrograms = $sortedProgs
    }
}

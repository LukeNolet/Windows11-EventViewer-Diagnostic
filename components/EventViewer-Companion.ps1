# ============================================================================
# Component : EventViewer-Companion
# Version   : 2.14.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Companion diagnostics: storage, reliability, PnP, WinRE, Secure Boot, dumps, drivers, programs.
#             Embedded unchanged into both launchers by tools/sync-components.mjs.
# ============================================================================
# ============================================================================
# MODULE 7: COMPANION DIAGNOSTICS (STORAGE, RELIABILITY, PNP, WINRE, SECURE BOOT, DUMPS, DRIVERS, PROGRAMS)
# ============================================================================
function Read-EvdSharedLogTail {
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
    $queue = [System.Collections.Generic.Queue[string]]::new()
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
        [string[]]$outArr = @(@($queue.ToArray()) | ForEach-Object { Protect-EvdIdentityText -Text ([string]$_) })
        if (-not [string]::IsNullOrWhiteSpace($DestPath)) {
            [System.IO.File]::WriteAllLines($DestPath, $outArr, [System.Text.Encoding]::UTF8)
        }
        return [PSCustomObject]@{ Found = $true; LinesWritten = (Get-ToolkitItemCount $outArr); Note = 'OK'; Lines = $outArr }
    } catch {
        return [PSCustomObject]@{ Found = $true; LinesWritten = 0; Note = $_.Exception.Message; Lines = @() }
    } finally {
        if ($null -ne $sr) { $sr.Dispose() }
        if ($null -ne $fs) { $fs.Dispose() }
    }
}

function Export-EvdCompanionDiagnostics {
    param(
        [Parameter(Mandatory = $false)]
        [string]$CompDir = '',
        [Parameter(Mandatory = $true)]
        [datetime]$Since,
        [Parameter(Mandatory = $true)]
        $HostInfo,
        [Parameter(Mandatory = $false)]
        $UpdateTimeline = $null,
        [Parameter(Mandatory = $false)]
        [bool]$ExportFiles = $true,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]]$Notes
    )
    $doWrite = ($ExportFiles -and (-not [string]::IsNullOrWhiteSpace($CompDir)))
    Enter-EvdStep -Label 'Collecting storage, reliability, device, WinRE, Secure Boot, dump, driver and program data'
    if ($doWrite) { [void](New-Item -ItemType Directory -Path $CompDir -Force) }

    $writeCsvOrHeader = {
        param([string]$FileName, [object[]]$Rows, [string]$HeaderLine)
        if (-not $doWrite) { return }
        $targetPath = Join-Path $CompDir $FileName
        if ((Get-ToolkitItemCount $Rows) -gt 0) {
            $Rows | Export-Csv -LiteralPath $targetPath -NoTypeInformation -Encoding $script:EvdCsvEncoding
        } else {
            [System.IO.File]::WriteAllText($targetPath, ($HeaderLine + [Environment]::NewLine), [System.Text.Encoding]::UTF8)
        }
    }

    # 1. Storage Reliability Counters (with Win32_DiskDrive fallback)
    Write-ToolkitActivityStatus -Text 'Storage Reliability Counters (with Win32_DiskDrive fallback)'
    $storageRows = [System.Collections.Generic.List[object]]::new()
    $storageCollected = $false
    $hasStorageCmdlets = ($null -ne (Get-Command -Name 'Get-PhysicalDisk' -ErrorAction SilentlyContinue)) -and ($null -ne (Get-Command -Name 'Get-StorageReliabilityCounter' -ErrorAction SilentlyContinue))
    if ($hasStorageCmdlets) {
        try {
            [object[]]$disks = @(Get-PhysicalDisk -ErrorAction Stop)
            foreach ($d in $disks) {
                $rc = $null
                $rcStatus = 'OK'
                try { $rc = $d | Get-StorageReliabilityCounter -ErrorAction Stop } catch { $rcStatus = 'UnsupportedOrVirtual' }
                $sizeBytes = [double](Get-ToolkitSafeProperty -InputObject $d -PropertyName 'Size' -DefaultValue 0)
                $storageRows.Add([PSCustomObject]@{
                    DeviceId                = [string](Get-ToolkitSafeProperty -InputObject $d -PropertyName 'DeviceId' -DefaultValue '')
                    FriendlyName            = [string](Get-ToolkitSafeProperty -InputObject $d -PropertyName 'FriendlyName' -DefaultValue '')
                    MediaType               = [string](Get-ToolkitSafeProperty -InputObject $d -PropertyName 'MediaType' -DefaultValue '')
                    BusType                 = [string](Get-ToolkitSafeProperty -InputObject $d -PropertyName 'BusType' -DefaultValue '')
                    HealthStatus            = [string](Get-ToolkitSafeProperty -InputObject $d -PropertyName 'HealthStatus' -DefaultValue '')
                    OperationalStatus       = [string]((Get-ToolkitSafeProperty -InputObject $d -PropertyName 'OperationalStatus' -DefaultValue '') -join ';')
                    SizeGB                  = [math]::Round($sizeBytes / 1GB, 2)
                    CounterStatus           = $rcStatus
                    Temperature             = (Get-ToolkitSafeProperty -InputObject $rc -PropertyName 'Temperature' -DefaultValue '')
                    TemperatureMax          = (Get-ToolkitSafeProperty -InputObject $rc -PropertyName 'TemperatureMax' -DefaultValue '')
                    Wear                    = (Get-ToolkitSafeProperty -InputObject $rc -PropertyName 'Wear' -DefaultValue '')
                    PowerOnHours            = (Get-ToolkitSafeProperty -InputObject $rc -PropertyName 'PowerOnHours' -DefaultValue '')
                    ReadErrorsTotal         = (Get-ToolkitSafeProperty -InputObject $rc -PropertyName 'ReadErrorsTotal' -DefaultValue '')
                    ReadErrorsUncorrected   = (Get-ToolkitSafeProperty -InputObject $rc -PropertyName 'ReadErrorsUncorrected' -DefaultValue '')
                    WriteErrorsTotal        = (Get-ToolkitSafeProperty -InputObject $rc -PropertyName 'WriteErrorsTotal' -DefaultValue '')
                    WriteErrorsUncorrected  = (Get-ToolkitSafeProperty -InputObject $rc -PropertyName 'WriteErrorsUncorrected' -DefaultValue '')
                    ReadLatencyMax          = (Get-ToolkitSafeProperty -InputObject $rc -PropertyName 'ReadLatencyMax' -DefaultValue '')
                    WriteLatencyMax         = (Get-ToolkitSafeProperty -InputObject $rc -PropertyName 'WriteLatencyMax' -DefaultValue '')
                    FlushLatencyMax         = (Get-ToolkitSafeProperty -InputObject $rc -PropertyName 'FlushLatencyMax' -DefaultValue '')
                    StartStopCycleCount     = (Get-ToolkitSafeProperty -InputObject $rc -PropertyName 'StartStopCycleCount' -DefaultValue '')
                    LoadUnloadCycleCount    = (Get-ToolkitSafeProperty -InputObject $rc -PropertyName 'LoadUnloadCycleCount' -DefaultValue '')
                })
            }
            if ((Get-ToolkitItemCount $storageRows) -gt 0) {
                $storageCollected = $true
                Write-Host ('  - [OK]   Storage Reliability Counters : ' + (Get-ToolkitItemCount $storageRows) + ' physical disk(s) inspected') -ForegroundColor Green
            }
        } catch {
            if ($null -ne $Notes) { $Notes.Add('Get-PhysicalDisk / Get-StorageReliabilityCounter fell back to Win32_DiskDrive: ' + $_.Exception.Message) }
        }
    }
    if (-not $storageCollected) {
        try {
            [object[]]$cimDisks = @(Get-CimInstance -ClassName Win32_DiskDrive -ErrorAction Stop)
            foreach ($cd in $cimDisks) {
                $cSize = [double](Get-ToolkitSafeProperty -InputObject $cd -PropertyName 'Size' -DefaultValue 0)
                $storageRows.Add([PSCustomObject]@{
                    DeviceId                = [string](Get-ToolkitSafeProperty -InputObject $cd -PropertyName 'Index' -DefaultValue '')
                    FriendlyName            = [string](Get-ToolkitSafeProperty -InputObject $cd -PropertyName 'Model' -DefaultValue '')
                    MediaType               = [string](Get-ToolkitSafeProperty -InputObject $cd -PropertyName 'MediaType' -DefaultValue '')
                    BusType                 = [string](Get-ToolkitSafeProperty -InputObject $cd -PropertyName 'InterfaceType' -DefaultValue '')
                    HealthStatus            = [string](Get-ToolkitSafeProperty -InputObject $cd -PropertyName 'Status' -DefaultValue '')
                    OperationalStatus       = [string](Get-ToolkitSafeProperty -InputObject $cd -PropertyName 'Status' -DefaultValue '')
                    SizeGB                  = [math]::Round($cSize / 1GB, 2)
                    CounterStatus           = 'CimWin32DiskDriveFallback'
                    Temperature             = ''; TemperatureMax = ''; Wear = ''; PowerOnHours = ''
                    ReadErrorsTotal         = ''; ReadErrorsUncorrected = ''; WriteErrorsTotal = ''; WriteErrorsUncorrected = ''
                    ReadLatencyMax          = ''; WriteLatencyMax = ''; FlushLatencyMax = ''; StartStopCycleCount = ''; LoadUnloadCycleCount = ''
                })
            }
            Write-Host ('  - [INFO] Storage Reliability Counters : ' + (Get-ToolkitItemCount $storageRows) + ' disk(s) via Win32_DiskDrive fallback') -ForegroundColor Cyan
        } catch {
            Write-Host ('  - [WARN] Storage Reliability Counters : ' + $_.Exception.Message) -ForegroundColor Yellow
            if ($null -ne $Notes) { $Notes.Add('Win32_DiskDrive fallback error: ' + $_.Exception.Message) }
        }
    }
    & $writeCsvOrHeader 'storage_reliability_counters.csv' @($storageRows.ToArray()) '"DeviceId","FriendlyName","MediaType","BusType","HealthStatus","OperationalStatus","SizeGB","CounterStatus","Temperature","TemperatureMax","Wear","PowerOnHours","ReadErrorsTotal","ReadErrorsUncorrected","WriteErrorsTotal","WriteErrorsUncorrected","ReadLatencyMax","WriteLatencyMax","FlushLatencyMax","StartStopCycleCount","LoadUnloadCycleCount"'

    # 2. Win32_ReliabilityRecords (Server-safe: RAC is disabled by default on Windows Server)
    Write-ToolkitActivityStatus -Text 'Win32_ReliabilityRecords (Server-safe: RAC is disabled by default on Windows Server)'
    $racRows = [System.Collections.Generic.List[object]]::new()
    try {
        [object[]]$racRaw = @(Get-CimInstance -ClassName Win32_ReliabilityRecords -ErrorAction Stop)
        foreach ($r in $racRaw) {
            $tg = Get-ToolkitSafeProperty -InputObject $r -PropertyName 'TimeGenerated' -DefaultValue $null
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
                SourceName    = [string](Get-ToolkitSafeProperty -InputObject $r -PropertyName 'SourceName' -DefaultValue '')
                ProductName   = [string](Get-ToolkitSafeProperty -InputObject $r -PropertyName 'ProductName' -DefaultValue '')
                EventId       = [string](Get-ToolkitSafeProperty -InputObject $r -PropertyName 'EventIdentifier' -DefaultValue '')
                Message       = (([string](Get-ToolkitSafeProperty -InputObject $r -PropertyName 'Message' -DefaultValue '')) -replace '\r?\n', ' ').Trim()
            })
        }
        if ($HostInfo.IsServer -and (Get-ToolkitItemCount $racRows) -eq 0) {
            Write-Host '  - [INFO] Win32_ReliabilityRecords     : 0 records (RAC disabled by default on Windows Server)' -ForegroundColor DarkGray
            if ($null -ne $Notes) { $Notes.Add('Win32_ReliabilityRecords returned 0 records (normal on Windows Server where RAC is disabled by default).') }
        } else {
            Write-Host ('  - [OK]   Win32_ReliabilityRecords     : ' + (Get-ToolkitItemCount $racRows) + ' record(s) in lookback window') -ForegroundColor Green
        }
    } catch {
        if ($HostInfo.IsServer) {
            Write-Host '  - [INFO] Win32_ReliabilityRecords     : Not populated on Windows Server (normal)' -ForegroundColor DarkGray
            if ($null -ne $Notes) { $Notes.Add('Win32_ReliabilityRecords unavailable on Windows Server (expected unless RAC is enabled).') }
        } else {
            Write-Host ('  - [WARN] Win32_ReliabilityRecords     : ' + $_.Exception.Message) -ForegroundColor Yellow
            if ($null -ne $Notes) { $Notes.Add('Win32_ReliabilityRecords query error: ' + $_.Exception.Message) }
        }
    }
    [object[]]$racSorted = @($racRows | Sort-Object -Property TimeGenerated -Descending)
    & $writeCsvOrHeader 'reliability_records.csv' $racSorted '"TimeGenerated","SourceName","ProductName","EventId","Message"'

    # 3. PnP Device Errors (Get-PnpDevice + Win32_PnPEntity fallback)
    Write-ToolkitActivityStatus -Text 'PnP Device Errors (Get-PnpDevice + Win32_PnPEntity fallback)'
    $pnpRows = [System.Collections.Generic.List[object]]::new()
    $hasPnpCmdlet = ($null -ne (Get-Command -Name 'Get-PnpDevice' -ErrorAction SilentlyContinue))
    $pnpCollected = $false
    if ($hasPnpCmdlet) {
        try {
            [object[]]$pnpErrs = @(Get-PnpDevice -Status @('Error', 'Degraded') -ErrorAction Stop)
            foreach ($dev in $pnpErrs) {
                $pnpRows.Add([PSCustomObject]@{
                    Status       = [string](Get-ToolkitSafeProperty -InputObject $dev -PropertyName 'Status' -DefaultValue '')
                    Class        = [string](Get-ToolkitSafeProperty -InputObject $dev -PropertyName 'Class' -DefaultValue '')
                    FriendlyName = [string](Get-ToolkitSafeProperty -InputObject $dev -PropertyName 'FriendlyName' -DefaultValue '')
                    InstanceId   = [string](Get-ToolkitSafeProperty -InputObject $dev -PropertyName 'InstanceId' -DefaultValue '')
                    ProblemCode  = [string](Get-ToolkitSafeProperty -InputObject $dev -PropertyName 'Problem' -DefaultValue '')
                    Present      = [string](Get-ToolkitSafeProperty -InputObject $dev -PropertyName 'Present' -DefaultValue '')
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
                    Status       = [string](Get-ToolkitSafeProperty -InputObject $dev -PropertyName 'Status' -DefaultValue 'Error')
                    Class        = [string](Get-ToolkitSafeProperty -InputObject $dev -PropertyName 'PNPClass' -DefaultValue '')
                    FriendlyName = [string](Get-ToolkitSafeProperty -InputObject $dev -PropertyName 'Name' -DefaultValue '')
                    InstanceId   = [string](Get-ToolkitSafeProperty -InputObject $dev -PropertyName 'DeviceID' -DefaultValue '')
                    ProblemCode  = [string](Get-ToolkitSafeProperty -InputObject $dev -PropertyName 'ConfigManagerErrorCode' -DefaultValue '')
                    Present      = [string](Get-ToolkitSafeProperty -InputObject $dev -PropertyName 'Present' -DefaultValue '')
                })
            }
        } catch {
            if ($null -ne $Notes) { $Notes.Add('Win32_PnPEntity fallback error: ' + $_.Exception.Message) }
        }
    }
    $pnpCount = Get-ToolkitItemCount $pnpRows
    Write-Host ('  - [' + $(if ($pnpCount -gt 0) { 'WARN' } else { 'OK' }) + ']   PnP Devices in Error/Degraded: ' + $pnpCount) -ForegroundColor $(if ($pnpCount -gt 0) { 'Yellow' } else { 'Green' })
    & $writeCsvOrHeader 'pnp_device_errors.csv' @($pnpRows.ToArray()) '"Status","Class","FriendlyName","InstanceId","ProblemCode","Present"'

    # 4. Windows RE Status (reagentc.exe /info ONLY - zero Wi-Fi credential queries)
    Write-ToolkitActivityStatus -Text 'Windows RE Status (reagentc.exe /info ONLY - zero Wi-Fi credential queries)'
    $reagentc = Join-Path $env:SystemRoot 'System32\reagentc.exe'
    $winreLines = [System.Collections.Generic.List[string]]::new()
    if (Test-Path -LiteralPath $reagentc) {
        $winreLines.Add('=== reagentc.exe /info ===')
        $reInfo = Invoke-ToolkitNativeCommand -FilePath $reagentc -Arguments @('/info')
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

    # 5. Secure Boot 2023 CA Servicing Telemetry
    Write-ToolkitActivityStatus -Text 'Secure Boot 2023 CA Servicing Telemetry'
    $sbState = Get-EvdSecureBootState
    if (-not [string]::IsNullOrEmpty($sbState.ReadError) -and $null -ne $Notes) { $Notes.Add('Secure Boot servicing registry read error: ' + $sbState.ReadError) }
    $sbEnabled = [string]$sbState.Enabled
    $sbStatus = $(if ([string]::IsNullOrEmpty($sbState.Status)) { 'NotPresent' } else { [string]$sbState.Status })
    $sbCapable = [string]$sbState.Capable
    $sbError = [string]$sbState.ErrorCode
    $sbErrorEvent = [string]$sbState.ErrorEvent
    $sbObj = [PSCustomObject]@{
        UEFISecureBootEnabled    = $sbEnabled
        UEFICA2023Status         = $sbStatus
        WindowsUEFICA2023Capable = $sbCapable
        UEFICA2023Error          = $sbError
        UEFICA2023ErrorEvent     = $sbErrorEvent
        Verdict                  = [string]$sbState.Verdict
        Summary                  = [string]$sbState.Summary
    }
    if ($ExportFiles -and -not [string]::IsNullOrWhiteSpace($CompDir)) {
        @($sbObj) | Export-Csv -LiteralPath (Join-Path $CompDir 'secure_boot_servicing.csv') -NoTypeInformation -Encoding $script:EvdCsvEncoding
    }
    $sbTag = $(if ($sbState.NeedsAttention) { '[WARN]' } else { '[OK]  ' })
    $sbColor = $(if ($sbState.NeedsAttention) { 'Yellow' } else { 'Green' })
    Write-Host ('  - ' + $sbTag + ' Secure Boot 2023 Servicing   : ' + $sbState.Verdict + ' (Enabled=' + $sbEnabled + ', Status=' + $sbStatus + ', Capable=' + $sbCapable + ')') -ForegroundColor $sbColor

    # 6. Crash Dump Inventory (metadata only)
    Write-ToolkitActivityStatus -Text 'Crash Dump Inventory (metadata only)'
    $dumpRows = [System.Collections.Generic.List[object]]::new()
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
    $dumpCount = Get-ToolkitItemCount $dumpSorted
    Write-Host ('  - [' + $(if ($dumpCount -gt 0) { 'WARN' } else { 'OK' }) + ']   Crash Dump Inventory         : ' + $dumpCount + ' dump file(s) found (metadata only)') -ForegroundColor $(if ($dumpCount -gt 0) { 'Yellow' } else { 'Green' })
    & $writeCsvOrHeader 'crash_dump_inventory.csv' $dumpSorted '"DumpType","Name","FullPath","SizeMB","CreationTime","LastWriteTime"'

    # 7. CBS.log [SR] tail & dism.log tail
    Write-ToolkitActivityStatus -Text 'CBS.log [SR] tail & dism.log tail'
    $cbsSrc = Join-Path $env:SystemRoot 'Logs\CBS\CBS.log'
    $cbsDst = $(if ($doWrite) { Join-Path $CompDir 'cbs_sr_tail.txt' } else { '' })
    # One sfc /scannow writes several thousand [SR] lines (about 6 per group of 100 components),
    # so 5000 lines keep at least the newest whole run for the SFC verdict in SECTION 12.
    $cbsRes = Read-EvdSharedLogTail -SourcePath $cbsSrc -DestPath $cbsDst -ContainsFilter '[SR]' -TailLines 5000
    if ($cbsRes.Found -and $cbsRes.Note -eq 'OK') {
        Write-Host ('  - [OK]   CBS.log [SR] Tail            : ' + $cbsRes.LinesWritten + ' line(s) captured') -ForegroundColor Green
    } else {
        Write-Host ('  - [INFO] CBS.log [SR] Tail            : ' + $cbsRes.Note) -ForegroundColor DarkGray
        if ($null -ne $Notes) { $Notes.Add('CBS.log tail: ' + $cbsRes.Note) }
    }

    $dismSrc = Join-Path $env:SystemRoot 'Logs\DISM\dism.log'
    $dismDst = $(if ($doWrite) { Join-Path $CompDir 'dism_log_tail.txt' } else { '' })
    $dismRes = Read-EvdSharedLogTail -SourcePath $dismSrc -DestPath $dismDst -ContainsFilter '' -TailLines 500
    if ($dismRes.Found -and $dismRes.Note -eq 'OK') {
        Write-Host ('  - [OK]   dism.log Tail                : ' + $dismRes.LinesWritten + ' line(s) captured') -ForegroundColor Green
    } else {
        Write-Host ('  - [INFO] dism.log Tail                : ' + $dismRes.Note) -ForegroundColor DarkGray
        if ($null -ne $Notes) { $Notes.Add('dism.log tail: ' + $dismRes.Note) }
    }

    # 8. Windows Driver Store, third-party (OEM) packages. Get-WindowsDriver -Online (DISM module)
    #    first: its property names do not depend on the Windows display language. pnputil
    #    /enum-drivers is the fallback; its labels ("Published Name" ...) are translated on
    #    non-English Windows, so a localized listing is reported instead of shown as 0 packages.
    Write-ToolkitActivityStatus -Text 'Windows Driver Store (third-party driver packages)'
    $drvStoreRows = [System.Collections.Generic.List[object]]::new()
    $drvStoreSource = ''
    # Get-WindowsDriver is a Windows PowerShell (DISM module) cmdlet. Under PowerShell 7 it is loaded
    # through the compatibility layer and fails ("Class not registered"), and every failed attempt
    # writes errors into dism.log that the report would then list as ongoing DISM problems. So it is
    # only used under Windows PowerShell 5.x; PowerShell 7 goes straight to pnputil.
    $isWinPs5 = ($PSVersionTable.PSVersion.Major -lt 6)
    if (-not $isWinPs5 -and $null -ne $Notes) { $Notes.Add('Get-WindowsDriver skipped under PowerShell 7 (the DISM module fails there and writes errors to dism.log); using pnputil /enum-drivers.') }
    if ($isWinPs5 -and $null -ne (Get-Command -Name 'Get-WindowsDriver' -ErrorAction SilentlyContinue)) {
        try {
            foreach ($wd in @(Get-WindowsDriver -Online -ErrorAction Stop)) {
                if ($null -eq $wd) { continue }
                $wdDate = Get-ToolkitSafeProperty -InputObject $wd -PropertyName 'Date' -DefaultValue $null
                $wdVer = [string](Get-ToolkitSafeProperty -InputObject $wd -PropertyName 'Version' -DefaultValue '')
                if ($null -ne $wdDate) { try { $wdVer = ([datetime]$wdDate).ToString('MM/dd/yyyy') + ' ' + $wdVer } catch {} }
                $drvStoreRows.Add([PSCustomObject]@{
                    PublishedName = [string](Get-ToolkitSafeProperty -InputObject $wd -PropertyName 'Driver' -DefaultValue '')
                    OriginalName  = [System.IO.Path]::GetFileName([string](Get-ToolkitSafeProperty -InputObject $wd -PropertyName 'OriginalFileName' -DefaultValue ''))
                    Provider      = [string](Get-ToolkitSafeProperty -InputObject $wd -PropertyName 'ProviderName' -DefaultValue '')
                    Class         = [string](Get-ToolkitSafeProperty -InputObject $wd -PropertyName 'ClassName' -DefaultValue '')
                    Version       = $wdVer.Trim()
                    Signer        = [string](Get-ToolkitSafeProperty -InputObject $wd -PropertyName 'DriverSignature' -DefaultValue '')
                })
            }
            $drvStoreSource = 'Get-WindowsDriver -Online'
        } catch {
            $drvStoreRows.Clear()
            if ($null -ne $Notes) { $Notes.Add('Get-WindowsDriver -Online failed, using pnputil /enum-drivers: ' + $_.Exception.Message) }
        }
    }
    $pnpUtilExe = Join-Path $env:SystemRoot 'System32\pnputil.exe'
    if ([string]::IsNullOrEmpty($drvStoreSource) -and (Test-Path -LiteralPath $pnpUtilExe)) {
        $drvStoreSource = 'pnputil /enum-drivers'
        $pnpRes = Invoke-ToolkitNativeCommand -FilePath $pnpUtilExe -Arguments @('/enum-drivers')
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
        $oemInfLines = @($pnpRes.Output | Where-Object { [string]$_ -match '(?i)\boem\d+\.inf\b' }).Count
        if ((Get-ToolkitItemCount $drvStoreRows) -eq 0 -and $oemInfLines -gt 0) {
            $drvStoreSource = 'pnputil /enum-drivers (translated labels, not parsed)'
            if ($null -ne $Notes) { $Notes.Add('pnputil /enum-drivers listed ' + $oemInfLines + ' oem*.inf package(s) with translated labels that could not be parsed; run pnputil /enum-drivers to see them.') }
        }
    }
    if ([string]::IsNullOrEmpty($drvStoreSource)) {
        Write-Host '  - [INFO] Windows Driver Store (OEM)   : Get-WindowsDriver and pnputil.exe not available' -ForegroundColor DarkGray
    } elseif ((Get-ToolkitItemCount $drvStoreRows) -eq 0 -and $drvStoreSource -like '*not parsed*') {
        Write-Host '  - [INFO] Windows Driver Store (OEM)   : pnputil output is translated and could not be read (see notes)' -ForegroundColor DarkGray
    } else {
        Write-Host ('  - [OK]   Windows Driver Store (OEM)   : ' + (Get-ToolkitItemCount $drvStoreRows) + ' driver package(s) via ' + $drvStoreSource) -ForegroundColor Green
    }
    & $writeCsvOrHeader 'driver_store.csv' @($drvStoreRows.ToArray()) '"PublishedName","OriginalName","Provider","Class","Version","Signer"'

    # 9. Hardware & Signed Driver Versions (Win32_PnPSignedDriver)
    $signedDrvRows = [System.Collections.Generic.List[object]]::new()
    try {
        [object[]]$rawSigned = @(Get-CimInstance -ClassName Win32_PnPSignedDriver -ErrorAction Stop | Where-Object { -not [string]::IsNullOrWhiteSpace([string](Get-ToolkitSafeProperty -InputObject $_ -PropertyName 'DeviceName' -DefaultValue '')) } | Sort-Object -Property DeviceClass, DeviceName)
        foreach ($sd in $rawSigned) {
            $dDate = ''
            $rawDd = Get-ToolkitSafeProperty -InputObject $sd -PropertyName 'DriverDate' -DefaultValue $null
            if ($null -ne $rawDd) {
                try { $dDate = ([datetime]$rawDd).ToString('yyyy-MM-dd') } catch { $dDate = [string]$rawDd }
            }
            $signedDrvRows.Add([PSCustomObject]@{
                Class        = [string](Get-ToolkitSafeProperty -InputObject $sd -PropertyName 'DeviceClass' -DefaultValue '')
                DeviceName   = ([string](Get-ToolkitSafeProperty -InputObject $sd -PropertyName 'DeviceName' -DefaultValue '')).Trim()
                Manufacturer = [string](Get-ToolkitSafeProperty -InputObject $sd -PropertyName 'Manufacturer' -DefaultValue '')
                Provider     = [string](Get-ToolkitSafeProperty -InputObject $sd -PropertyName 'DriverProviderName' -DefaultValue '')
                Version      = [string](Get-ToolkitSafeProperty -InputObject $sd -PropertyName 'DriverVersion' -DefaultValue '')
                DriverDate   = $dDate
                InfName      = [string](Get-ToolkitSafeProperty -InputObject $sd -PropertyName 'InfName' -DefaultValue '')
                IsSigned     = [string](Get-ToolkitSafeProperty -InputObject $sd -PropertyName 'IsSigned' -DefaultValue '')
                Signer       = [string](Get-ToolkitSafeProperty -InputObject $sd -PropertyName 'Signer' -DefaultValue '')
            })
        }
        Write-Host ('  - [OK]   Signed Hardware Drivers      : ' + (Get-ToolkitItemCount $signedDrvRows) + ' device(s) catalogued') -ForegroundColor Green
    } catch {
        Write-Host ('  - [INFO] Signed Hardware Drivers      : ' + $_.Exception.Message) -ForegroundColor DarkGray
        if ($null -ne $Notes) { $Notes.Add('Win32_PnPSignedDriver query note: ' + $_.Exception.Message) }
    }
    & $writeCsvOrHeader 'hardware_signed_drivers.csv' @($signedDrvRows.ToArray()) '"Class","DeviceName","Manufacturer","Provider","Version","DriverDate","InfName","IsSigned","Signer"'

    # 10. Installed Programs via Registry Uninstall Keys (NEVER Win32_Product!)
    $progRows = [System.Collections.Generic.List[object]]::new()
    $progSeen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($uRoot in @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )) {
        [object[]]$regItems = @()
        try { $regItems = @(Get-ItemProperty -Path $uRoot -ErrorAction SilentlyContinue) } catch { continue }
        foreach ($item in $regItems) {
            $dn = ([string](Get-ToolkitSafeProperty -InputObject $item -PropertyName 'DisplayName' -DefaultValue '')).Trim()
            if ([string]::IsNullOrWhiteSpace($dn)) { continue }
            $dv = ([string](Get-ToolkitSafeProperty -InputObject $item -PropertyName 'DisplayVersion' -DefaultValue '')).Trim()
            $pb = ([string](Get-ToolkitSafeProperty -InputObject $item -PropertyName 'Publisher' -DefaultValue '')).Trim()
            $idRaw = ([string](Get-ToolkitSafeProperty -InputObject $item -PropertyName 'InstallDate' -DefaultValue '')).Trim()
            if ($idRaw -match '^(\d{4})(\d{2})(\d{2})$') { $idRaw = ($Matches[1] + '-' + $Matches[2] + '-' + $Matches[3]) }
            if (-not $progSeen.Add($dn + '|' + $dv + '|' + $pb)) { continue }
            $progRows.Add([PSCustomObject]@{ Name = $dn; Version = $dv; Publisher = $pb; InstallDate = $idRaw })
        }
    }
    [object[]]$sortedProgs = @($progRows | Sort-Object -Property Name, Version)
    Write-Host ('  - [OK]   Installed Programs (Registry): ' + (Get-ToolkitItemCount $sortedProgs) + ' program(s) catalogued') -ForegroundColor Green
    & $writeCsvOrHeader 'installed_programs.csv' $sortedProgs '"Name","Version","Publisher","InstallDate"'

    # 11. Update & change timeline (collected once in Check 5; written here as spreadsheets)
    if ($null -ne $UpdateTimeline) {
        & $writeCsvOrHeader 'update_history.csv' @($UpdateTimeline.Updates | Select-Object DateText, Kind, KB, Build, Operation, Result, HResult, Source, Title) '"DateText","Kind","KB","Build","Operation","Result","HResult","Source","Title"'
        & $writeCsvOrHeader 'feature_update_history.csv' @($UpdateTimeline.FeatureHistory | Select-Object DateText, Kind, FromVersion, FromBuild, ToVersion, ToBuild, ProductName) '"DateText","Kind","FromVersion","FromBuild","ToVersion","ToBuild","ProductName"'
        & $writeCsvOrHeader 'driver_install_history.csv' @($UpdateTimeline.Drivers | Select-Object DateText, Driver, Version, Provider, Device, Status, Succeeded) '"DateText","Driver","Version","Provider","Device","Status","Succeeded"'
        Write-Host ('  - [OK]   Update & Change Timeline     : ' + (Get-ToolkitItemCount $UpdateTimeline.Updates) + ' update(s), ' + (Get-ToolkitItemCount $UpdateTimeline.FeatureHistory) + ' OS version(s), ' + (Get-ToolkitItemCount $UpdateTimeline.Drivers) + ' driver install(s)') -ForegroundColor Green
    }
    Write-Host ''

    return [PSCustomObject]@{
        StorageRows       = @($storageRows.ToArray())
        RacRows           = $racSorted
        PnpRows           = @($pnpRows.ToArray())
        WinReLines        = @($winreLines.ToArray())
        SecureBoot        = $sbObj
        DumpRows          = $dumpSorted
        CbsResult         = $cbsRes
        DismResult        = $dismRes
        DriverStoreRows   = @($drvStoreRows.ToArray())
        DriverStoreSource = $drvStoreSource
        SignedDriverRows  = @($signedDrvRows.ToArray())
        InstalledPrograms = $sortedProgs
    }
}

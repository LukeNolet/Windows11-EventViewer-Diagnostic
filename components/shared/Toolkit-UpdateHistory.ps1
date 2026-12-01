# ============================================================================
# Component : Toolkit-UpdateHistory
# Version   : 1.0.1
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: core/Toolkit-SafeHelpers.ps1 1.1.0 (Get-ToolkitSafeProperty,
#             Get-ToolkitRegistryItem for the 64-bit CurrentVersion key)
# Purpose   : One dated, read-only list of everything Windows changed: feature
#             updates, quality and preview updates, servicing stack, .NET,
#             Defender (counted, not listed), drivers, packages added by DISM
#             or WUSA, failures and uninstalls. Many "it broke after an update"
#             problems (for example Task Manager showing the base CPU clock
#             after a feature update) leave no error in the event log, so the
#             date a symptom started has to be matched to this list.
#               Get-ToolkitUpdateTimeline -Since <datetime> [-AllTime] [-Notes <List[string]>]
#               Get-ToolkitUpdateKind -Title <update title>
#
#   Sources (all read-only)
#     - HKLM\SYSTEM\Setup\Source OS (Updated on ...) keys and CurrentVersion
#       InstallDate: every feature update or in-place upgrade with its date
#     - Windows Update Agent history (Microsoft.Update.Session COM, up to 1000
#       entries, all result codes). IUpdateHistoryEntry.Date is treated as
#       UTC and converted to local time, as the Event Viewer tool does. The
#       Microsoft Learn get_Date page does not state the time zone; check a
#       known install time against the Setup log if a run looks shifted.
#     - Get-HotFix, falling back to Win32_QuickFixEngineering: KBs installed
#       outside Windows Update (only KBs not already listed)
#     - Setup log, Microsoft-Windows-Servicing event 2: packages added by DISM
#       or WUSA (newest 300)
#     - System log, Microsoft-Windows-UserPnp event 20001: driver installs and
#       updates since -Since (newest 500), EventData fields read from the XML
#
#   Result
#     CurrentOs      {Version, Build 'nnnnn.ubr', ActiveSince, ProductName}
#     FeatureHistory [] {Date, DateText, Kind OriginalInstall|FeatureUpdate|
#                        InPlaceRepairOrReinstall, FromVersion, FromBuild,
#                        ToVersion, ToBuild, ProductName}   newest first
#     Updates        [] {Date, DateText, Kind, KB, Build, Operation Install|
#                        Uninstall, Result, HResult '0x%08X', Source
#                        WindowsUpdate|HotFix|ServicingLog, Title}   newest first
#                       Kind: Defender|FeatureUpdate|ServicingStack|DotNet|
#                       QualityPreview|Quality|MSRT|Edge|Driver|MicrosoftProduct|
#                       Package|Other
#     Drivers        [] {Date, DateText, Driver, Version, Provider, Device,
#                        Status, Succeeded, Message}   newest first
#     LastQuality, LastFeature, LastFeatureWu, FailedInWindow [], Uninstalls [],
#     DefenderCount, DefenderLast
# Source    : Windows11-EventViewer-Diagnostic (Get-UpdateChangeTimeline, PR #3),
#             renamed with the Toolkit- prefix. $script:CurrentAllTime became the
#             -AllTime switch, and the tool's Repair-EvdProductName and
#             Format-EventMessage became small local helpers. Behaviour is unchanged.
# ============================================================================
Set-StrictMode -Version 2.0

function Repair-ToolkitProductName {
    param([string]$Name, [string]$Build)
    $major = 0
    [void][int]::TryParse((([string]$Build -split '\.')[0]), [ref]$major)
    if ($major -ge 22000 -and $Name -match '^Windows 10\b' -and $Name -notmatch 'Server') {
        return ($Name -replace '^Windows 10\b', 'Windows 11')
    }
    return $Name
}

function Get-ToolkitShortEventMessage {
    param($EventRecord, [int]$MaxLength = 300)
    $m = ''
    try { $m = [string]$EventRecord.Message } catch { $m = '' }
    if ([string]::IsNullOrWhiteSpace($m)) { return '' }
    $m = ($m -replace '\s+', ' ').Trim()
    if ($m.Length -gt $MaxLength) { $m = $m.Substring(0, $MaxLength - 3) + '...' }
    return $m
}

function ConvertFrom-ToolkitUnixTime {
    param($Value)
    if ($null -eq $Value) { return $null }
    $secs = [int64]0
    if (-not [int64]::TryParse([string]$Value, [ref]$secs) -or $secs -le 0) { return $null }
    try { return ([datetime]'1970-01-01 00:00:00').AddSeconds($secs).ToLocalTime() } catch { return $null }
}

function Get-ToolkitUpdateKind {
    param([string]$Title)
    $t = [string]$Title
    if ($t -match '(?i)Security Intelligence Update|Definition Update for (Microsoft|Windows) Defender|Defender Antivirus|antimalware platform|Windows Security platform') { return 'Defender' }
    if ($t -match '(?i)Feature update|enablement package') { return 'FeatureUpdate' }
    if ($t -match '(?i)Servicing Stack') { return 'ServicingStack' }
    if ($t -match '(?i)\.NET') { return 'DotNet' }
    if ($t -match '(?i)Cumulative Update Preview|Preview.{0,40}Cumulative') { return 'QualityPreview' }
    if ($t -match '(?i)Cumulative Update|Security Update for Windows|Monthly Quality Rollup|Out-of-band|Hotpatch') { return 'Quality' }
    if ($t -match '(?i)Malicious Software Removal') { return 'MSRT' }
    if ($t -match '(?i)Microsoft Edge|WebView2') { return 'Edge' }
    if ($t -match '(?i)\bdriver\b|firmware|^[^-]{2,80} - [^-]{2,60} - [0-9][0-9.]+') { return 'Driver' }
    if ($t -match '(?i)Microsoft (Office|365)|Visual Studio|SQL Server|Visual C\+\+') { return 'MicrosoftProduct' }
    return 'Other'
}

function Get-ToolkitUpdateTimeline {
    param(
        [Parameter(Mandatory = $true)]
        [datetime]$Since,
        [Parameter(Mandatory = $false)]
        [switch]$AllTime,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]]$Notes
    )
    $updates = [System.Collections.Generic.List[object]]::new()
    $features = [System.Collections.Generic.List[object]]::new()
    $drivers = [System.Collections.Generic.List[object]]::new()
    $kbSeen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $resultNames = @{ 0 = 'NotStarted'; 1 = 'InProgress'; 2 = 'Succeeded'; 3 = 'SucceededWithErrors'; 4 = 'Failed'; 5 = 'Aborted' }

    # 1. Feature update / OS upgrade history (one Source OS key per upgrade, plus the current OS)
    $cvPath = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $current = [PSCustomObject]@{ Version = 'Unknown'; Build = ''; ActiveSince = $null; ProductName = '' }
    try {
        $cv = Get-ToolkitRegistryItem -Path $cvPath
        if ($null -eq $cv) { throw 'CurrentVersion key not found' }
        $ver = [string](Get-ToolkitSafeProperty -InputObject $cv -PropertyName 'DisplayVersion' -DefaultValue '')
        if ([string]::IsNullOrWhiteSpace($ver)) { $ver = [string](Get-ToolkitSafeProperty -InputObject $cv -PropertyName 'ReleaseId' -DefaultValue 'Unknown') }
        $bld = [string](Get-ToolkitSafeProperty -InputObject $cv -PropertyName 'CurrentBuild' -DefaultValue '')
        $ubr = Get-ToolkitSafeProperty -InputObject $cv -PropertyName 'UBR' -DefaultValue $null
        if ($null -ne $ubr) { $bld = $bld + '.' + [string]$ubr }
        $current = [PSCustomObject]@{
            Version     = $ver
            Build       = $bld
            ActiveSince = (ConvertFrom-ToolkitUnixTime (Get-ToolkitSafeProperty -InputObject $cv -PropertyName 'InstallDate' -DefaultValue $null))
            ProductName = (Repair-ToolkitProductName -Name ([string](Get-ToolkitSafeProperty -InputObject $cv -PropertyName 'ProductName' -DefaultValue '')) -Build $bld)
        }
    } catch {
        if ($null -ne $Notes) { $Notes.Add('CurrentVersion registry read failed: ' + $_.Exception.Message) }
    }
    $osRows = [System.Collections.Generic.List[object]]::new()
    try {
        foreach ($key in @(Get-ChildItem -LiteralPath 'HKLM:\SYSTEM\Setup' -ErrorAction Stop | Where-Object { $_.PSChildName -like 'Source OS*' })) {
            $sp = Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction SilentlyContinue
            if ($null -eq $sp) { continue }
            $sVer = [string](Get-ToolkitSafeProperty -InputObject $sp -PropertyName 'DisplayVersion' -DefaultValue '')
            if ([string]::IsNullOrWhiteSpace($sVer)) { $sVer = [string](Get-ToolkitSafeProperty -InputObject $sp -PropertyName 'ReleaseId' -DefaultValue '') }
            $sBld = [string](Get-ToolkitSafeProperty -InputObject $sp -PropertyName 'CurrentBuild' -DefaultValue '')
            $sUbr = Get-ToolkitSafeProperty -InputObject $sp -PropertyName 'UBR' -DefaultValue $null
            if ($null -ne $sUbr) { $sBld = $sBld + '.' + [string]$sUbr }
            $osRows.Add([PSCustomObject]@{
                ActiveSince = (ConvertFrom-ToolkitUnixTime (Get-ToolkitSafeProperty -InputObject $sp -PropertyName 'InstallDate' -DefaultValue $null))
                Version     = $sVer
                Build       = $sBld
                ProductName = (Repair-ToolkitProductName -Name ([string](Get-ToolkitSafeProperty -InputObject $sp -PropertyName 'ProductName' -DefaultValue '')) -Build $sBld)
            })
        }
    } catch {
        if ($null -ne $Notes) { $Notes.Add('Feature update history (HKLM\SYSTEM\Setup\Source OS) not readable: ' + $_.Exception.Message) }
    }
    $osRows.Add([PSCustomObject]@{ ActiveSince = $current.ActiveSince; Version = $current.Version; Build = $current.Build; ProductName = $current.ProductName })
    [object[]]$osSorted = @($osRows | Where-Object { $null -ne $_.ActiveSince } | Sort-Object -Property ActiveSince)
    $prev = $null
    foreach ($os in $osSorted) {
        $kind = 'OriginalInstall'
        if ($null -ne $prev) {
            $prevMajor = ([string]$prev.Build -split '\.')[0]
            $curMajor = ([string]$os.Build -split '\.')[0]
            $kind = $(if ($prevMajor -eq $curMajor -and $prev.Version -eq $os.Version) { 'InPlaceRepairOrReinstall' } else { 'FeatureUpdate' })
        }
        $features.Add([PSCustomObject]@{
            Date        = $os.ActiveSince
            DateText    = $os.ActiveSince.ToString('yyyy-MM-dd HH:mm')
            Kind        = $kind
            FromVersion = $(if ($null -ne $prev) { [string]$prev.Version } else { '' })
            FromBuild   = $(if ($null -ne $prev) { [string]$prev.Build } else { '' })
            ToVersion   = [string]$os.Version
            ToBuild     = [string]$os.Build
            ProductName = [string]$os.ProductName
        })
        $prev = $os
    }

    # 2. Windows Update Agent history (all results, not only successes)
    $wuSess = $null
    $wuSrch = $null
    $defenderCount = 0
    $defenderLast = $null
    try {
        $wuSess = New-Object -ComObject Microsoft.Update.Session
        $wuSrch = $wuSess.CreateUpdateSearcher()
        $wuTot = [int]$wuSrch.GetTotalHistoryCount()
        $wuFetch = [math]::Min($wuTot, 1000)
        $wuItems = $(if ($wuFetch -gt 0) { @($wuSrch.QueryHistory(0, $wuFetch)) } else { @() })
        foreach ($wh in $wuItems) {
            if ($null -eq $wh) { continue }
            $title = ([string](Get-ToolkitSafeProperty -InputObject $wh -PropertyName 'Title' -DefaultValue '')).Trim()
            if ([string]::IsNullOrWhiteSpace($title)) { continue }
            $rawDt = Get-ToolkitSafeProperty -InputObject $wh -PropertyName 'Date' -DefaultValue $null
            $dt = $null
            if ($null -ne $rawDt) {
                try { $dt = [datetime]::SpecifyKind([datetime]$rawDt, [System.DateTimeKind]::Utc).ToLocalTime() } catch { $dt = $null }
            }
            $kind = Get-ToolkitUpdateKind -Title $title
            $rc = [int](Get-ToolkitSafeProperty -InputObject $wh -PropertyName 'ResultCode' -DefaultValue 0)
            if ($kind -eq 'Defender' -and $rc -eq 2) {
                # Daily definition updates would bury everything else; count them instead
                $defenderCount++
                if ($null -ne $dt -and ($null -eq $defenderLast -or $dt -gt $defenderLast)) { $defenderLast = $dt }
                continue
            }
            $op = [int](Get-ToolkitSafeProperty -InputObject $wh -PropertyName 'Operation' -DefaultValue 1)
            $hr = Get-ToolkitSafeProperty -InputObject $wh -PropertyName 'HResult' -DefaultValue 0
            $hrText = ''
            try { if ([int64]$hr -ne 0) { $hrText = '0x' + ([int64]$hr -band [int64]4294967295).ToString('X8') } } catch { $hrText = [string]$hr }
            $kb = $(if ($title -match '(KB\d{6,8})') { $Matches[1].ToUpperInvariant() } else { '' })
            $bld = $(if ($title -match '\((\d{5}\.\d{1,6})\)') { $Matches[1] } else { '' })
            if (-not [string]::IsNullOrEmpty($kb)) { [void]$kbSeen.Add($kb) }
            $updates.Add([PSCustomObject]@{
                Date      = $dt
                DateText  = $(if ($null -ne $dt) { $dt.ToString('yyyy-MM-dd HH:mm') } else { 'Unknown' })
                Kind      = $kind
                KB        = $kb
                Build     = $bld
                Operation = $(if ($op -eq 2) { 'Uninstall' } else { 'Install' })
                Result    = $(if ($resultNames.ContainsKey($rc)) { $resultNames[$rc] } else { [string]$rc })
                HResult   = $hrText
                Source    = 'WindowsUpdate'
                Title     = $title
            })
        }
    } catch {
        if ($null -ne $Notes) { $Notes.Add('Windows Update history (COM) unavailable: ' + $_.Exception.Message) }
    } finally {
        if ($null -ne $wuSrch) { try { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($wuSrch) } catch {} }
        if ($null -ne $wuSess) { try { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($wuSess) } catch {} }
    }

    # 3. KBs installed outside Windows Update (Get-HotFix, CIM fallback); only KBs not already listed
    [object[]]$hotfixes = @()
    try {
        $hotfixes = @(Get-HotFix -ErrorAction Stop)
    } catch {
        try { $hotfixes = @(Get-CimInstance -ClassName Win32_QuickFixEngineering -ErrorAction Stop) } catch {
            if ($null -ne $Notes) { $Notes.Add('Installed hotfix list unavailable: ' + $_.Exception.Message) }
        }
    }
    foreach ($hf in $hotfixes) {
        $kb = ([string](Get-ToolkitSafeProperty -InputObject $hf -PropertyName 'HotFixID' -DefaultValue '')).Trim().ToUpperInvariant()
        if ([string]::IsNullOrEmpty($kb) -or -not $kbSeen.Add($kb)) { continue }
        $dt = $null
        $raw = $null
        try { $raw = Get-ToolkitSafeProperty -InputObject $hf -PropertyName 'InstalledOn' -DefaultValue $null } catch { $raw = $null }
        if ($null -ne $raw -and -not [string]::IsNullOrWhiteSpace([string]$raw)) { try { $dt = [datetime]$raw } catch { $dt = $null } }
        $desc = [string](Get-ToolkitSafeProperty -InputObject $hf -PropertyName 'Description' -DefaultValue '')
        $updates.Add([PSCustomObject]@{
            Date      = $dt
            DateText  = $(if ($null -ne $dt) { $dt.ToString('yyyy-MM-dd') } else { 'Unknown' })
            Kind      = $(if ($desc -match '(?i)Security') { 'Quality' } else { 'Other' })
            KB        = $kb
            Build     = ''
            Operation = 'Install'
            Result    = 'Installed'
            HResult   = ''
            Source    = 'HotFix'
            Title     = ($kb + ' (' + $desc + ')')
        })
    }

    # 4. Packages added by DISM / WUSA / other servicing clients (Setup log, event 2), newest 300
    try {
        [object[]]$svcEvents = @(Get-WinEvent -FilterHashtable @{ LogName = 'Setup'; ProviderName = 'Microsoft-Windows-Servicing'; Id = 2 } -MaxEvents 300 -ErrorAction Stop)
        foreach ($ev in $svcEvents) {
            $msg = [string](Get-ToolkitSafeProperty -InputObject $ev -PropertyName 'Message' -DefaultValue '')
            $kb = ''
            if ($msg -match '(KB\d{6,8})') { $kb = $Matches[1].ToUpperInvariant() }
            if ([string]::IsNullOrEmpty($kb)) {
                foreach ($pv in @(Get-ToolkitSafeProperty -InputObject $ev -PropertyName 'Properties' -DefaultValue @())) {
                    $v = [string](Get-ToolkitSafeProperty -InputObject $pv -PropertyName 'Value' -DefaultValue '')
                    if ($v -match '^(KB\d{6,8})') { $kb = $Matches[1].ToUpperInvariant(); break }
                }
            }
            if ([string]::IsNullOrEmpty($kb) -or -not $kbSeen.Add($kb)) { continue }
            $dt = Get-ToolkitSafeProperty -InputObject $ev -PropertyName 'TimeCreated' -DefaultValue $null
            $updates.Add([PSCustomObject]@{
                Date      = $dt
                DateText  = $(if ($null -ne $dt) { ([datetime]$dt).ToString('yyyy-MM-dd HH:mm') } else { 'Unknown' })
                Kind      = 'Package'
                KB        = $kb
                Build     = ''
                Operation = 'Install'
                Result    = 'Installed'
                HResult   = ''
                Source    = 'ServicingLog'
                Title     = ($kb + ' (package added by a servicing client such as DISM or WUSA)')
            })
        }
    } catch {
        if ([string]$_.FullyQualifiedErrorId -notlike '*NoMatchingEventsFound*' -and $null -ne $Notes) { $Notes.Add('Setup log servicing events unavailable: ' + $_.Exception.Message) }
    }

    # 5. Driver installs / updates (UserPnp 20001); named EventData fields are read from the event XML
    try {
        $drvFilter = @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-UserPnp'; Id = 20001 }
        if (-not $AllTime) { $drvFilter['StartTime'] = $Since }
        [object[]]$drvEvents = @(Get-WinEvent -FilterHashtable $drvFilter -MaxEvents 500 -ErrorAction Stop)
        foreach ($ev in $drvEvents) {
            $data = @{}
            try {
                $xml = [xml]$ev.ToXml()
                foreach ($d in @($xml.Event.EventData.Data)) {
                    if ($null -ne $d -and $null -ne $d.Attributes['Name']) { $data[[string]$d.Attributes['Name'].Value] = [string]$d.InnerText }
                }
            } catch {}
            $dt = Get-ToolkitSafeProperty -InputObject $ev -PropertyName 'TimeCreated' -DefaultValue $null
            $status = $(if ($data.ContainsKey('Status')) { $data['Status'] } else { '' })
            $drivers.Add([PSCustomObject]@{
                Date        = $dt
                DateText    = $(if ($null -ne $dt) { ([datetime]$dt).ToString('yyyy-MM-dd HH:mm') } else { 'Unknown' })
                Driver      = $(if ($data.ContainsKey('DriverName')) { $data['DriverName'] } else { '' })
                Version     = $(if ($data.ContainsKey('DriverVersion')) { $data['DriverVersion'] } else { '' })
                Provider    = $(if ($data.ContainsKey('DriverProvider')) { $data['DriverProvider'] } else { '' })
                Device      = $(if ($data.ContainsKey('DeviceInstanceID')) { $data['DeviceInstanceID'] } else { '' })
                Status      = $status
                Succeeded   = ([string]::IsNullOrEmpty($status) -or $status -match '^(0|0x0+)$')
                Message     = (Get-ToolkitShortEventMessage -EventRecord $ev -MaxLength 300)
            })
        }
    } catch {
        if ([string]$_.FullyQualifiedErrorId -notlike '*NoMatchingEventsFound*' -and $null -ne $Notes) { $Notes.Add('Driver install events (UserPnp 20001) unavailable: ' + $_.Exception.Message) }
    }

    [object[]]$updSorted = @($updates | Sort-Object -Property @{ Expression = { if ($null -eq $_.Date) { [datetime]::MinValue } else { [datetime]$_.Date } }; Descending = $true })
    [object[]]$featSorted = @($features | Sort-Object -Property Date -Descending)
    [object[]]$drvSorted = @($drivers | Sort-Object -Property Date -Descending)

    $lastQuality = $updSorted | Where-Object { $_.Kind -in @('Quality', 'QualityPreview') -and $_.Operation -eq 'Install' -and $_.Result -in @('Succeeded', 'SucceededWithErrors', 'Installed') } | Select-Object -First 1
    $lastFeature = $featSorted | Where-Object { $_.Kind -eq 'FeatureUpdate' } | Select-Object -First 1
    $lastFeatureWu = $updSorted | Where-Object { $_.Kind -eq 'FeatureUpdate' -and $_.Result -in @('Succeeded', 'SucceededWithErrors') } | Select-Object -First 1
    [object[]]$failedInWindow = @($updSorted | Where-Object { $_.Result -in @('Failed', 'Aborted') -and $null -ne $_.Date -and ($AllTime -or [datetime]$_.Date -ge $Since) })
    [object[]]$uninstalls = @($updSorted | Where-Object { $_.Operation -eq 'Uninstall' })

    return [PSCustomObject]@{
        CurrentOs          = $current
        FeatureHistory     = $featSorted
        Updates            = $updSorted
        Drivers            = $drvSorted
        LastQuality        = $lastQuality
        LastFeature        = $lastFeature
        LastFeatureWu      = $lastFeatureWu
        FailedInWindow     = $failedInWindow
        Uninstalls         = $uninstalls
        DefenderCount      = $defenderCount
        DefenderLast       = $defenderLast
    }
}


# ============================================================================
# tests/Test-EventViewerPayload.ps1 - offline tests for the Event Viewer payload
# Runs on Windows PowerShell 5.1 and PowerShell 7 (Windows or Linux). Reads only
# the function definitions from the .cmd payload (nothing above "# MAIN ENTRYPOINT"
# is executed as a tool), then checks the pure logic with made-up data:
#   - update title classification (Get-ToolkitUpdateKind, shared Toolkit-UpdateHistory)
#   - change correlation (Get-ChangeCorrelation)
#   - the AI report: quick facts, instructions and all 17 sections are written
#   - recency labels (Get-EvdRecency, Get-EvdLogLineTimes): ONGOING / RECENT / QUIET /
#     HISTORICAL in SECTION 4 and SECTION 12, and the repair gate in the instructions
#   - changes after a signature stopped (Get-EvdChangeList, Get-EvdChangesAfter)
#   - the end-of-run scorecard, old crash dumps (info only), the BitLocker summary line
#     and the CSV encoding (Excel needs a BOM, PowerShell 7 must ask for utf8BOM)
# Usage: powershell -NoProfile -File tests\Test-EventViewerPayload.ps1
# ============================================================================
param(
    [string]$ScriptPath = (Join-Path (Split-Path -Parent $PSScriptRoot) 'Invoke-EventViewerDiagnostics.cmd')
)
$ErrorActionPreference = 'Stop'
$script:Failures = 0
function Assert-True([bool]$Condition, [string]$Message) {
    if ($Condition) { Write-Host ('[ OK ] ' + $Message) -ForegroundColor Green }
    else { $script:Failures++; Write-Host ('[FAIL] ' + $Message) -ForegroundColor Red }
}

$lines = [System.IO.File]::ReadAllLines($ScriptPath, [System.Text.Encoding]::ASCII)
$idx = [Array]::IndexOf($lines, '#===PS1_START===')
$code = ($lines[($idx + 1)..($lines.Length - 1)] -join [Environment]::NewLine)
$cut = $code.IndexOf('# MAIN ENTRYPOINT')
Assert-True ($idx -ge 0 -and $cut -gt 0) 'payload marker and MAIN ENTRYPOINT found'
. ([ScriptBlock]::Create($code.Substring(0, $cut)))
Set-StrictMode -Version 2.0

# 1. Update title classification
$kinds = @(
    @('2025-05 Cumulative Update for Windows 11, version 24H2 for x64-based Systems (KB5058411) (26100.4061)', 'Quality'),
    @('2025-04 Cumulative Update Preview for Windows 11, version 24H2 for x64-based Systems (KB5055627)', 'QualityPreview'),
    @('Feature update to Windows 11, version 24H2', 'FeatureUpdate'),
    @('2025-05 Cumulative Update for .NET Framework 3.5 and 4.8.1 for Windows 11 (KB5054979)', 'DotNet'),
    @('Security Intelligence Update for Microsoft Defender Antivirus - KB2267602 (Version 1.429.1)', 'Defender'),
    @('Windows Malicious Software Removal Tool x64 - v5.133 (KB890830)', 'MSRT'),
    @('Intel Corporation - Display - 31.0.101.5590', 'Driver'),
    @('Servicing Stack Update for Windows 10 Version 22H2 (KB5031539)', 'ServicingStack')
)
foreach ($k in $kinds) {
    $got = Get-ToolkitUpdateKind -Title $k[0]
    Assert-True ($got -eq $k[1]) ('Get-ToolkitUpdateKind "' + $k[0].Substring(0, [Math]::Min(50, $k[0].Length)) + '..." = ' + $got)
}

# 1b. Registry ProductName correction (the registry says Windows 10 on Windows 11)
Assert-True ((Repair-ToolkitProductName -Name 'Windows 10 Pro' -Build '26200.7171') -eq 'Windows 11 Pro') 'ProductName corrected on build 26200'
Assert-True ((Repair-ToolkitProductName -Name 'Windows 10 Pro' -Build '19045') -eq 'Windows 10 Pro') 'ProductName kept on build 19045'
Assert-True ((Repair-ToolkitProductName -Name 'Windows 10 Server 2025 Datacenter' -Build '26100') -like '*Server*') 'Server product name is never relabelled Windows 11'

# 2. Change correlation with made-up events and updates
$now = Get-Date
$since = $now.AddHours(-336)
function New-TestEvent([double]$HoursAgo, [string]$Provider, [int]$Id, [string]$Level, [int]$Score, [string]$Rating) {
    [PSCustomObject]@{
        Category = 'Test'; ImportanceRating = $Rating; ImportanceScore = $Score; ImportanceTier = 'T'
        TimeCreated = $now.AddHours(-$HoursAgo).ToString('yyyy-MM-dd HH:mm:ss'); LogName = 'System'
        EventId = $Id; ProviderName = $Provider; Level = $Level; RecordId = [string](Get-Random); Message = ('test ' + $Provider)
    }
}
$events = [System.Collections.Generic.List[object]]::new()
foreach ($h in @(10, 20, 30, 40)) { $events.Add((New-TestEvent $h 'Display' 4101 'Warning' 4 '4/5 [HIGH-P1]')) }
foreach ($h in @(330, 200)) { $events.Add((New-TestEvent $h 'disk' 7 'Error' 5 '5/5 [CRITICAL-P0]')) }
$lcu = [PSCustomObject]@{ Date = $now.AddHours(-45); DateText = 'lcu'; Kind = 'Quality'; KB = 'KB5099999'; Build = '26200.7171'; Operation = 'Install'; Result = 'Succeeded'; HResult = ''; Source = 'WindowsUpdate'; Title = 'Test Cumulative Update (KB5099999) (26200.7171)' }
$bad = [PSCustomObject]@{ Date = $now.AddHours(-100); DateText = 'bad'; Kind = 'Quality'; KB = 'KB5000001'; Build = ''; Operation = 'Install'; Result = 'Failed'; HResult = '0x800F0922'; Source = 'WindowsUpdate'; Title = 'Failed update (KB5000001)' }
$feature = [PSCustomObject]@{ Date = $now.AddDays(-60); DateText = 'feat'; Kind = 'FeatureUpdate'; FromVersion = '24H2'; FromBuild = '26100.1'; ToVersion = '25H2'; ToBuild = '26200.1'; ProductName = 'Windows 11 Pro' }
$driver = [PSCustomObject]@{ Date = $now.AddHours(-41); DateText = 'drv'; Driver = 'test.inf'; Version = '1.2'; Provider = 'Vendor'; Device = 'PCI\TEST'; Status = '0x0'; Succeeded = $true; Message = 'm' }
$timeline = [PSCustomObject]@{
    CurrentOs = [PSCustomObject]@{ Version = '25H2'; Build = '26200.7171'; ActiveSince = $now.AddDays(-60); ProductName = 'Windows 11 Pro' }
    FeatureHistory = @($feature); Updates = @($lcu, $bad); Drivers = @($driver)
    LastQuality = $lcu; LastFeature = $feature; LastFeatureWu = $null; FailedInWindow = @($bad); Uninstalls = @()
    DefenderCount = 3; DefenderLast = $now
}
$corr = Get-ChangeCorrelation -Events @($events.ToArray()) -Timeline $timeline -Since $since
Assert-True ((Get-ToolkitItemCount $corr.Linked) -eq 1) 'one signature linked to a recent change'
Assert-True (@($corr.Linked)[0].Signature -like '*Display*4101*') 'the linked signature is the one that started after the change'
Assert-True ((@(@($corr.Linked)[0].NearbyChanges)[0].Kind) -eq 'DriverInstall') 'nearest change is the driver installed 1h before'
Assert-True ((Get-ToolkitItemCount $corr.Rates) -eq 1) 'before/after rate computed for the update inside the window'

# 2b. Recency labels: old or one-off entries are history, repeated recent ones are current
$rNow = Get-Date '2026-06-15 12:00:00'
$rBoot = $rNow.AddHours(-30)
$rec = Get-EvdRecency -Times @('2026-06-15 10:00:00', '2026-06-14 09:00:00', '2026-06-14 08:00:00') -Now $rNow -LastBoot $rBoot
Assert-True ($rec.Status -eq 'ONGOING' -and $rec.ActiveDays -eq 2 -and $rec.SinceLastBoot -eq 3 -and $rec.Pattern -eq 'recurring on 2 days') ('repeated recent events are ONGOING: ' + $rec.Label)
$rec = Get-EvdRecency -Times @('2026-06-15 11:00:00') -Now $rNow -LastBoot $rBoot
Assert-True ($rec.Status -eq 'RECENT' -and $rec.Pattern -eq 'one-off') ('a single recent event is RECENT: ' + $rec.Label)
$rec = Get-EvdRecency -Times @('2026-06-11 11:00:00', '2026-06-11 11:05:00') -Now $rNow -LastBoot $rBoot
Assert-True ($rec.Status -eq 'QUIET' -and $rec.Pattern -eq 'single day' -and $rec.SinceLastBoot -eq 0) ('events 4 days ago are QUIET: ' + $rec.Label)
$rec = Get-EvdRecency -Times @('2026-04-01 11:00:00', '2026-04-03 11:00:00', '2026-04-05 11:00:00') -Now $rNow -LastBoot $null
Assert-True ($rec.Status -eq 'HISTORICAL' -and $rec.SinceLastBoot -eq -1 -and $rec.Label -like '*SinceLastBoot=unknown*') ('events months ago are HISTORICAL: ' + $rec.Label)
$rec = Get-EvdRecency -Times @() -Now $rNow
Assert-True ($rec.Status -eq 'UNKNOWN') 'no timestamps gives UNKNOWN'
[object[]]$lt = @(Get-EvdLogLineTimes -Lines @('2026-04-01 10:22:33, Info CSI 00000008 [SR] Repairing 1 components', 'no stamp here', '', '2026-04-02 08:00:00, Error DISM failed'))
Assert-True ((Get-ToolkitItemCount $lt) -eq 2 -and ([datetime]$lt[1]).Day -eq 2) 'CBS / DISM line timestamps are parsed and undated lines skipped'

# 2c. Changes after a signature stopped: updates, drivers and programs, name match in the event text
$progs = @(
    [PSCustomObject]@{ Name = 'Contoso Photo Studio'; Version = '5.1'; Publisher = 'Contoso'; InstallDate = $now.AddDays(-2).ToString('yyyy-MM-dd') },
    [PSCustomObject]@{ Name = 'Fabrikam Notes'; Version = '1.0'; Publisher = 'Fabrikam'; InstallDate = $now.AddDays(-300).ToString('yyyy-MM-dd') },
    [PSCustomObject]@{ Name = 'No Date App'; Version = '1.0'; Publisher = 'X'; InstallDate = '' }
)
[object[]]$chg = @(Get-EvdChangeList -Timeline $timeline -Programs $progs -SkipDefender)
Assert-True ((Get-ToolkitItemCount @($chg | Where-Object { $_.Kind -eq 'Program' })) -eq 2) 'programs with an install date join the change list, undated ones are skipped'
Assert-True ((Get-ToolkitItemCount @($chg | Where-Object { $_.Label -like '*KB5000001*' })) -eq 0) 'failed updates are not counted as changes'
$aft = Get-EvdChangesAfter -Changes $chg -LastSeen $now.AddDays(-5) -EventText @('Faulting application name: photostudio.exe, Contoso module')
Assert-True ($aft.Count -eq 3 -and $aft.NamedCount -eq 1) ('update, driver and program after it stopped are listed: ' + $aft.Label)
Assert-True ($aft.Label -like 'AfterLastSeen  : 3 change(s) since it stopped: *Contoso Photo Studio*[named in event text]*') 'the program named in the event text is listed first and marked'
$aft = Get-EvdChangesAfter -Changes $chg -LastSeen $now.AddHours(-1) -EventText @('x')
Assert-True ($aft.Count -eq 0 -and $aft.Label -like '*no update, driver or program change recorded since it stopped') ('nothing after it stopped: ' + $aft.Label)

# 3. Full AI report from made-up data
$script:DetailLevel = 2
$script:CurrentAllTime = $false
$env:EVD_EDITION = 'Main-25H2Plus'; $env:EVD_VERSION = 'test'; $env:PS_ENGINE = 'Test'
$triage = [PSCustomObject]@{ Events = $events; Stats = [ordered]@{ CrashPowerEvents = 0; DriverInstallsInWindow = 1 }; TopProviders = @(); SuppressedNoiseCount = 0; UpdateTimeline = $timeline; Correlation = $corr }
$hostInfo = [PSCustomObject]@{ Caption = 'Windows 11 Pro'; ReleaseDisplay = '25H2'; Version = '10.0.26200'; BuildNumber = '26200'; BuildInt = 26200; FullBuild = '26200.7171'; Architecture = '64-bit'; ProductType = 1; IsServer = $false; IsServerCore = $false; InstallationType = 'Client'; LastBootUpTime = $now; UptimeHours = 5; PowerShellVersion = $PSVersionTable.PSVersion.ToString(); PowerShellEdition = 'Test'; HostTerminal = 'Test'; ContextSource = 'Test' }
$profileObj = [PSCustomObject]@{ Manufacturer = 'Maker'; Model = 'Model'; SystemSKU = ''; BiosVersion = '1.0'; BiosDate = ''; CpuSummary = 'CPU'; CpuClockSample = 'Base=3000 MHz'; PowerPlan = 'Balanced'; FastStartup = 'On'; TotalRamGB = 16; FreeRamGB = 8; RamFreePct = 50; BitLockerStatus = 'Test'; LogicalDisks = @(); GpuAdapters = @(); PendingReboot = $false; PendingReasons = @(); PendingFileRenames = 0; StoppedAutoServices = @() }
$comp = [PSCustomObject]@{ StorageRows = @(); RacRows = @(); PnpRows = @(); WinReLines = @('test'); SecureBoot = [PSCustomObject]@{ UEFISecureBootEnabled = '1'; UEFICA2023Status = 'Updated'; WindowsUEFICA2023Capable = '2'; UEFICA2023Error = ''; UEFICA2023ErrorEvent = '' }; DumpRows = @(); CbsResult = [PSCustomObject]@{ Lines = @(); Note = 'none' }; DismResult = [PSCustomObject]@{ Lines = @(); Note = 'none' }; DriverStoreRows = @(); SignedDriverRows = @(); InstalledPrograms = @() }
$notes = [System.Collections.Generic.List[string]]::new()
$outFile = Join-Path ([System.IO.Path]::GetTempPath()) ('evd_test_report_' + [Guid]::NewGuid().ToString('N') + '.txt')
try {
    $r = Write-UnifiedAiDiagnosticReport -Triage $triage -HostInfo $hostInfo -SystemProfile $profileObj -CompanionData $comp -Since $since -LookbackHours 336 -Notes $notes -PrimaryOutputPath $outFile
    $report = [System.IO.File]::ReadAllText($outFile)
    Assert-True ($report.Contains('[QUICK FACTS]')) 'report has [QUICK FACTS]'
    Assert-True ($report.Contains('[AI_INSTRUCTIONS]')) 'report has [AI_INSTRUCTIONS]'
    foreach ($n in 0..16) { Assert-True ($report.Contains('[SECTION ' + $n + ':')) ('report has SECTION ' + $n) }
    Assert-True ($report.Contains('11-E. Change correlation')) 'SECTION 11 has the change correlation part'
    Assert-True ($report.Contains('2. CURRENT OR HISTORICAL?') -and $report.Contains('REPAIR GATE')) 'instructions tell the AI to weigh recency before recommending repairs'
    Assert-True ($report -match 'EventID=4101 \|[^\r\n]*\r?\nTimeSpan[^\r\n]*\r?\nRecency: Status=ONGOING') 'recurring recent signature is labelled ONGOING in SECTION 4'
    Assert-True ($report -match 'EventID=7 \|[^\r\n]*\r?\nTimeSpan[^\r\n]*\r?\nRecency: Status=HISTORICAL') 'old disk signature is labelled HISTORICAL in SECTION 4'
    Assert-True ($report -match 'Recency: Status=HISTORICAL[^\r\n]*\r?\nAfterLastSeen  : 2 change\(s\) since it stopped: [^\r\n]*KB5099999') 'old disk signature lists the update and driver installed after it stopped'
    Assert-True ($report.Contains('RESOLVED BY A LATER CHANGE')) 'instructions tell the AI to check later updates, drivers and programs before any fix'
    Assert-True (-not ($report -match 'Recency: Status=ONGOING[^\r\n]*\r?\nAfterLastSeen')) 'ongoing signatures get no AfterLastSeen line'
    Assert-True ($report.Contains('KB5000001')) 'failed update is listed'
    Assert-True ($r.WarnFlags -ge 1) 'failed update raises a warning flag'
    $nonAscii = @($report.ToCharArray() | Where-Object { [int]$_ -gt 127 }).Count
    Assert-True ($nonAscii -eq 0) 'report text is plain ASCII'
    Assert-True ((Get-ToolkitItemCount $r.Scorecard) -eq 11) 'report result carries the 11 scorecard lines for the console summary'
    Assert-True ($null -ne $r.Suspects) 'report result carries the suspects list'
    $comp.CbsResult = [PSCustomObject]@{ Lines = @(($now.AddDays(-40).ToString('yyyy-MM-dd HH:mm:ss') + ', Info CSI 00000008 [SR] Repairing 1 components'), ($now.AddDays(-40).ToString('yyyy-MM-dd HH:mm:ss') + ', Info CSI 00000009 [SR] Repaired file')); Note = 'OK' }
    $rCbs = Write-UnifiedAiDiagnosticReport -Triage $triage -HostInfo $hostInfo -SystemProfile $profileObj -CompanionData $comp -Since $since -LookbackHours 336 -Notes $notes -PrimaryOutputPath $outFile
    $reportCbs = [System.IO.File]::ReadAllText($outFile)
    Assert-True ($reportCbs -match 'Highlights Recency: Status=HISTORICAL[^\r\n]*Repaired lines=1 \| Cannot repair lines=0') 'old CBS repair lines are dated HISTORICAL in SECTION 12'
    $comp.CbsResult = [PSCustomObject]@{ Lines = @(); Note = 'none' }
    Show-EvdRunSummary -AiResult $r -TriagedCount 6
    Assert-True $true 'end-of-run scorecard prints without error'

    # An old crash dump is listed but does not raise a flag; a dump inside the window does
    $oldDump = [PSCustomObject]@{ DumpType = 'Minidump'; Name = 'old.dmp'; FullPath = 'C:\Windows\Minidump\old.dmp'; SizeMB = 1; CreationTime = $now.AddDays(-200).ToString('yyyy-MM-dd HH:mm:ss'); LastWriteTime = $now.AddDays(-200).ToString('yyyy-MM-dd HH:mm:ss') }
    $comp.DumpRows = @($oldDump)
    $r2 = Write-UnifiedAiDiagnosticReport -Triage $triage -HostInfo $hostInfo -SystemProfile $profileObj -CompanionData $comp -Since $since -LookbackHours 336 -Notes $notes -PrimaryOutputPath $outFile
    Assert-True ($r2.WarnFlags -eq $r.WarnFlags -and (@($r2.Scorecard)[1] -like '*[INFO]*older dump*')) ('old dump is information only: ' + @($r2.Scorecard)[1])
    $newDump = [PSCustomObject]@{ DumpType = 'Minidump'; Name = 'new.dmp'; FullPath = 'C:\Windows\Minidump\new.dmp'; SizeMB = 1; CreationTime = $now.AddDays(-1).ToString('yyyy-MM-dd HH:mm:ss'); LastWriteTime = $now.AddDays(-1).ToString('yyyy-MM-dd HH:mm:ss') }
    $comp.DumpRows = @($newDump, $oldDump)
    $r3 = Write-UnifiedAiDiagnosticReport -Triage $triage -HostInfo $hostInfo -SystemProfile $profileObj -CompanionData $comp -Since $since -LookbackHours 336 -Notes $notes -PrimaryOutputPath $outFile
    Assert-True ($r3.WarnFlags -eq ($r.WarnFlags + 1) -and (@($r3.Scorecard)[1] -like '*[WARN]*1 dump file(s) in window (+1 older)*')) ('dump inside the window warns: ' + @($r3.Scorecard)[1])
} catch {
    Assert-True $false ('report generation threw: ' + $_.Exception.Message + ' ' + $_.ScriptStackTrace)
} finally {
    if (Test-Path -LiteralPath $outFile) { Remove-Item -LiteralPath $outFile -Force }
}

# 4. BitLocker summary line (shared Toolkit-BitLockerStatus result, no manage-bde text)
$bl = [PSCustomObject]@{ MountPoint = 'C:'; Found = $true; ProtectionOn = $false; Protection = 'Suspended'; ConversionStatus = 'FullyEncrypted'; EncryptionPercent = 100; SuspendCount = 1; KeyProtectors = @('TPM', 'RecoveryPassword'); HasRecoveryPassword = $true; HasPreBootPin = $false; RequiresBootInput = $false; Source = 'Win32_EncryptableVolume'; Error = '' }
$blText = Format-EvdBitLockerSummary -State $bl
Assert-True ($blText -like 'C: Protection=Suspended | FullyEncrypted 100% | KeyProtectors=TPM, RecoveryPassword | ResumesAfter=1 restart(s)*') ('BitLocker summary: ' + $blText)
$blText = Format-EvdBitLockerSummary -State ([PSCustomObject]@{ Found = $false; Error = 'Access denied' })
Assert-True ($blText -like 'Unknown*Access denied*') ('BitLocker summary when not readable: ' + $blText)

# 5. CSV encoding: Excel needs a UTF-8 BOM
$csvPath = Join-Path ([System.IO.Path]::GetTempPath()) ('evd_test_' + [Guid]::NewGuid().ToString('N') + '.csv')
try {
    $one = [System.Collections.Generic.List[object]]::new()
    $one.Add([PSCustomObject]@{ Category = 'T'; Message = ('Fehler ' + [char]0x00FC + 'ber') })
    Save-TriageCsv -Events $one -Path $csvPath
    $b = [System.IO.File]::ReadAllBytes($csvPath)
    Assert-True ($b.Length -gt 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF) ('triage CSV starts with a UTF-8 BOM (encoding ' + $script:EvdCsvEncoding + ')')
} finally {
    if (Test-Path -LiteralPath $csvPath) { Remove-Item -LiteralPath $csvPath -Force }
}

Write-Host ''
if ($script:Failures -gt 0) { Write-Host ('Test-EventViewerPayload: ' + $script:Failures + ' failure(s) on PowerShell ' + $PSVersionTable.PSVersion) -ForegroundColor Red; exit 1 }
Write-Host ('Test-EventViewerPayload: all tests passed on PowerShell ' + $PSVersionTable.PSVersion) -ForegroundColor Green
exit 0

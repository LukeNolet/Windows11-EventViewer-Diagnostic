@echo off
setlocal EnableExtensions EnableDelayedExpansion
:: Version: 1.2.0

:: ============================================================================
::  0. RESOLVE 64-BIT SYSTEM PATHS & PROMPTED UAC ELEVATION (Y/N)
:: ============================================================================
set "SYS_DIR=%WINDIR%\System32"
if defined PROCESSOR_ARCHITEW6432 set "SYS_DIR=%WINDIR%\Sysnative"
set "PS_EXE=%SYS_DIR%\WindowsPowerShell\v1.0\powershell.exe"
set "SCRIPT_DIR=%~dp0"

net session >nul 2>&1
if %errorlevel% neq 0 (
    echo [WARNING] This script was NOT launched as Administrator.
    echo           Administrator privileges are required to query the Security log,
    echo           inspect Kernel-Power / BugCheck events, and read WER crash dumps.
    echo.
    choice /C YN /T 60 /D N /N /M "Elevate to Administrator via User Account Control (UAC) now? [Y/N]: "
    if errorlevel 2 (
        echo.
        echo [ABORTED] Elevation declined or timed out. Right-click the script and select
        echo           "Run as administrator" when ready.
        pause
        exit /b 1
    )
    set "SCRIPT_PATH=%~f0"
    "%PS_EXE%" -NoProfile -ExecutionPolicy Bypass -Command ^
      "Set-StrictMode -Version 2.0; try { $wd = Split-Path -Parent $env:SCRIPT_PATH; Start-Process -FilePath $env:SCRIPT_PATH -WorkingDirectory $wd -Verb RunAs } catch { exit 1 }"
    if %errorlevel% neq 0 (
        echo [ERROR] UAC elevation prompt was cancelled or failed.
        pause
        exit /b 1
    )
    exit /b 0
)

title Windows 11 Event Viewer Diagnostic & Triage Utility
echo ============================================================================
echo  Windows 11 Event Viewer Diagnostic, Crash Triage ^& Health Audit (PS 5.1)
echo ============================================================================
echo.

:: ============================================================================
::  1. INTERACTIVE LOOKBACK WINDOW & OPTIONAL CSV EXPORT SELECTION
:: ============================================================================
set "HOURS=24"
echo Select Event Log lookback window:
echo   [1] Last 24 Hours (Default)
echo   [2] Last 72 Hours (3 Days)
echo   [3] Last 168 Hours (7 Days)
echo   [4] Last 720 Hours (30 Days)
choice /C 1234 /T 30 /D 1 /N /M "Choose lookback window [1-4] (Defaults to 1 in 30s): "
if errorlevel 4 set "HOURS=720"
if errorlevel 3 if not errorlevel 4 set "HOURS=168"
if errorlevel 2 if not errorlevel 3 set "HOURS=72"
if errorlevel 1 if not errorlevel 2 set "HOURS=24"

set "EXPORT_CSV=0"
choice /C YN /T 30 /D N /N /M "Export matching events to timestamped CSV beside script? [Y/N] (Defaults to No in 30s): "
if not errorlevel 2 set "EXPORT_CSV=1"

echo.
echo [INFO] Running diagnostic audit across the past %HOURS% hour(s)...
echo.

:: ============================================================================
::  2. EMBEDDED POWERSHELL 5.1 EVENT LOG TRIAGE ENGINE (STRICTMODE 2.0)
:: ============================================================================
"%PS_EXE%" -NoProfile -ExecutionPolicy Bypass -Command ^
  "Set-StrictMode -Version 2.0; " ^
  "$ErrorActionPreference = 'Stop'; " ^
  "$hours = [int]$env:HOURS; " ^
  "$exportCsv = ($env:EXPORT_CSV -eq '1'); " ^
  "$since = (Get-Date).AddHours(-$hours); " ^
  "$exportedEvents = New-Object System.Collections.Generic.List[object]; " ^
  "" ^
  "Write-Host '[CHECK 1/6] Verifying Windows Event Log service (EventLog)...' -ForegroundColor Cyan; " ^
  "$svc = Get-Service -Name 'EventLog' -ErrorAction SilentlyContinue; " ^
  "if ($null -eq $svc -or $svc.Status -ne 'Running') { " ^
  "  Write-Host '[BLOCKED] Windows Event Log service is not running.' -ForegroundColor Red; exit 2 " ^
  "}; " ^
  "$os = Get-CimInstance -ClassName Win32_OperatingSystem; " ^
  "$uptime = (Get-Date) - $os.LastBootUpTime; " ^
  "Write-Host ('[PASS] EventLog running | OS: ' + $os.Caption + ' (Build ' + $os.BuildNumber + ') | Uptime: ' + [math]::Round($uptime.TotalHours, 1) + 'h') -ForegroundColor Green; " ^
  "Write-Host ''; " ^
  "" ^
  "Write-Host '[CHECK 2/6] Auditing Unexpected Shutdowns, BSODs & Hardware Faults...' -ForegroundColor Cyan; " ^
  "$critIds = @(41, 1001, 6008); " ^
  "$sysCrit = @(Get-WinEvent -FilterHashtable @{LogName='System'; Id=$critIds; StartTime=$since} -ErrorAction SilentlyContinue); " ^
  "if ($sysCrit.Count -gt 0) { " ^
  "  Write-Host ('[ALERT] Found ' + $sysCrit.Count + ' critical reboot/crash event(s):') -ForegroundColor Red; " ^
  "  foreach ($e in ($sysCrit | Select-Object -First 15)) { " ^
  "    $msg = ($e.Message -replace '\r?\n', ' ').Trim(); " ^
  "    if ($msg.Length -gt 140) { $msg = $msg.Substring(0, 140) + '...' }; " ^
  "    Write-Host ('  - [' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm') + '] ID ' + $e.Id + ' (' + $e.ProviderName + '): ' + $msg) -ForegroundColor Yellow; " ^
  "    if ($exportCsv) { $exportedEvents.Add([PSCustomObject]@{Category='Crash/Power'; Time=$e.TimeCreated; Log='System'; Id=$e.Id; Provider=$e.ProviderName; Level=$e.LevelDisplayName; Message=$msg}) } " ^
  "  } " ^
  "} else { " ^
  "  Write-Host '[PASS] Zero Kernel-Power (41), BugCheck (1001), or Dirty Shutdown (6008) events.' -ForegroundColor Green " ^
  "}; " ^
  "$whea = @(Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='Microsoft-Windows-WHEA-Logger'; StartTime=$since} -ErrorAction SilentlyContinue); " ^
  "if ($whea.Count -gt 0) { " ^
  "  Write-Host ('[WARN] WHEA Hardware Error Logger recorded ' + $whea.Count + ' event(s) (CPU/PCIe/RAM/NVMe).') -ForegroundColor Yellow " ^
  "}; " ^
  "Write-Host ''; " ^
  "" ^
  "Write-Host '[CHECK 3/6] Auditing Storage, NTFS & Disk Controller Health...' -ForegroundColor Cyan; " ^
  "$diskProviders = @('disk','ntfs','stornvme','storahci','volmgr','partmgr'); " ^
  "$diskEvents = @(Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName=$diskProviders; Level=1,2,3; StartTime=$since} -ErrorAction SilentlyContinue); " ^
  "if ($diskEvents.Count -gt 0) { " ^
  "  Write-Host ('[WARN] Found ' + $diskEvents.Count + ' storage/filesystem warning or error event(s):') -ForegroundColor Yellow; " ^
  "  foreach ($e in ($diskEvents | Select-Object -First 10)) { " ^
  "    $msg = ($e.Message -replace '\r?\n', ' ').Trim(); " ^
  "    if ($msg.Length -gt 140) { $msg = $msg.Substring(0, 140) + '...' }; " ^
  "    Write-Host ('  - [' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm') + '] ID ' + $e.Id + ' (' + $e.ProviderName + '): ' + $msg) -ForegroundColor Gray; " ^
  "    if ($exportCsv) { $exportedEvents.Add([PSCustomObject]@{Category='Storage'; Time=$e.TimeCreated; Log='System'; Id=$e.Id; Provider=$e.ProviderName; Level=$e.LevelDisplayName; Message=$msg}) } " ^
  "  } " ^
  "} else { " ^
  "  Write-Host '[PASS] Zero disk, NTFS, or NVMe controller warnings/errors.' -ForegroundColor Green " ^
  "}; " ^
  "Write-Host ''; " ^
  "" ^
  "Write-Host '[CHECK 4/6] Auditing Application Crashes & Hangs (WER / Event 1000 & 1002)...' -ForegroundColor Cyan; " ^
  "$appErrs = @(Get-WinEvent -FilterHashtable @{LogName='Application'; Id=1000,1001,1002; StartTime=$since} -ErrorAction SilentlyContinue); " ^
  "if ($appErrs.Count -gt 0) { " ^
  "  Write-Host ('[WARN] Found ' + $appErrs.Count + ' application fault/hang event(s):') -ForegroundColor Yellow; " ^
  "  foreach ($e in ($appErrs | Select-Object -First 12)) { " ^
  "    $msg = ($e.Message -replace '\r?\n', ' ').Trim(); " ^
  "    if ($msg.Length -gt 140) { $msg = $msg.Substring(0, 140) + '...' }; " ^
  "    Write-Host ('  - [' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm') + '] ID ' + $e.Id + ': ' + $msg) -ForegroundColor Gray; " ^
  "    if ($exportCsv) { $exportedEvents.Add([PSCustomObject]@{Category='AppCrash'; Time=$e.TimeCreated; Log='Application'; Id=$e.Id; Provider=$e.ProviderName; Level=$e.LevelDisplayName; Message=$msg}) } " ^
  "  } " ^
  "} else { " ^
  "  Write-Host '[PASS] Zero Application Error (1000) or Hang (1002) events.' -ForegroundColor Green " ^
  "}; " ^
  "Write-Host ''; " ^
  "" ^
  "Write-Host '[CHECK 5/6] Auditing Windows Update, Servicing & TPM/Secure Boot Telemetry...' -ForegroundColor Cyan; " ^
  "$wuEvents = @(Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='Microsoft-Windows-WindowsUpdateClient'; Level=1,2,3; StartTime=$since} -ErrorAction SilentlyContinue); " ^
  "$tpmEvents = @(Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='Microsoft-Windows-TPM-WMI'; StartTime=$since} -ErrorAction SilentlyContinue); " ^
  "Write-Host ('      - Windows Update Client Errors/Warnings : ' + $wuEvents.Count) -ForegroundColor $(if ($wuEvents.Count -gt 0) {'Yellow'} else {'Green'}); " ^
  "Write-Host ('      - TPM-WMI / Secure Boot Firmware Events : ' + $tpmEvents.Count) -ForegroundColor Cyan; " ^
  "foreach ($e in ($wuEvents | Select-Object -First 8)) { " ^
  "  $msg = ($e.Message -replace '\r?\n', ' ').Trim(); " ^
  "  if ($msg.Length -gt 140) { $msg = $msg.Substring(0, 140) + '...' }; " ^
  "  Write-Host ('  - [' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm') + '] WU ID ' + $e.Id + ': ' + $msg) -ForegroundColor Gray; " ^
  "  if ($exportCsv) { $exportedEvents.Add([PSCustomObject]@{Category='WindowsUpdate'; Time=$e.TimeCreated; Log='System'; Id=$e.Id; Provider=$e.ProviderName; Level=$e.LevelDisplayName; Message=$msg}) } " ^
  "}; " ^
  "foreach ($e in ($tpmEvents | Select-Object -First 8)) { " ^
  "  $msg = ($e.Message -replace '\r?\n', ' ').Trim(); " ^
  "  if ($msg.Length -gt 140) { $msg = $msg.Substring(0, 140) + '...' }; " ^
  "  Write-Host ('  - [' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm') + '] TPM-WMI ID ' + $e.Id + ': ' + $msg) -ForegroundColor Gray; " ^
  "  if ($exportCsv) { $exportedEvents.Add([PSCustomObject]@{Category='TPM-WMI'; Time=$e.TimeCreated; Log='System'; Id=$e.Id; Provider=$e.ProviderName; Level=$e.LevelDisplayName; Message=$msg}) } " ^
  "}; " ^
  "Write-Host ''; " ^
  "" ^
  "Write-Host '[CHECK 6/6] Summarizing Top Recurring System & Application Error Sources...' -ForegroundColor Cyan; " ^
  "$topSys = @(Get-WinEvent -FilterHashtable @{LogName='System'; Level=1,2; StartTime=$since} -ErrorAction SilentlyContinue | Group-Object ProviderName | Sort-Object Count -Descending | Select-Object -First 5); " ^
  "if ($topSys.Count -gt 0) { " ^
  "  Write-Host '      Top System Critical/Error Providers:' -ForegroundColor White; " ^
  "  foreach ($g in $topSys) { Write-Host ('        * ' + $g.Name + ' : ' + $g.Count + ' event(s)') -ForegroundColor Yellow } " ^
  "} else { " ^
  "  Write-Host '      Top System Critical/Error Providers: None' -ForegroundColor Green " ^
  "}; " ^
  "$topApp = @(Get-WinEvent -FilterHashtable @{LogName='Application'; Level=1,2; StartTime=$since} -ErrorAction SilentlyContinue | Group-Object ProviderName | Sort-Object Count -Descending | Select-Object -First 5); " ^
  "if ($topApp.Count -gt 0) { " ^
  "  Write-Host '      Top Application Critical/Error Providers:' -ForegroundColor White; " ^
  "  foreach ($g in $topApp) { Write-Host ('        * ' + $g.Name + ' : ' + $g.Count + ' event(s)') -ForegroundColor Yellow } " ^
  "} else { " ^
  "  Write-Host '      Top Application Critical/Error Providers: None' -ForegroundColor Green " ^
  "}; " ^
  "" ^
  "if ($exportCsv) { " ^
  "  $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'; " ^
  "  $outCsv = Join-Path $env:SCRIPT_DIR ('EventViewer_Triage_' + $stamp + '.csv'); " ^
  "  $exportedEvents | Export-Csv -Path $outCsv -NoTypeInformation -Encoding UTF8; " ^
  "  Write-Host ''; " ^
  "  Write-Host ('[EXPORT] Saved ' + $exportedEvents.Count + ' triaged event(s) to: ' + $outCsv) -ForegroundColor Cyan " ^
  "}; " ^
  "exit 0"

echo.
echo ============================================================================
echo  Diagnostic triage complete.
echo ============================================================================
pause

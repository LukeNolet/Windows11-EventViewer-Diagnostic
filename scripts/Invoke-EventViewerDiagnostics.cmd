@echo off
setlocal EnableExtensions EnableDelayedExpansion
:: Version: 1.1.0

set "SYS_DIR=%WINDIR%\System32"
if defined PROCESSOR_ARCHITEW6432 set "SYS_DIR=%WINDIR%\Sysnative"
set "PS_EXE=%SYS_DIR%\WindowsPowerShell\v1.0\powershell.exe"
set "SCRIPT_DIR=%~dp0"

net session >nul 2>&1
if %errorlevel% neq 0 (
    set "SCRIPT_PATH=%~f0"
    "%PS_EXE%" -NoProfile -ExecutionPolicy Bypass -Command ^
      "Set-StrictMode -Version 2.0; try { $wd = Split-Path -Parent $env:SCRIPT_PATH; Start-Process -FilePath $env:SCRIPT_PATH -WorkingDirectory $wd -Verb RunAs } catch { exit 1 }"
    exit /b 0
)

set "HOURS=24"
choice /C 1234 /T 30 /D 1 /N /M "Choose lookback window [1=24h, 2=72h, 3=7d, 4=30d]: "
if errorlevel 4 set "HOURS=720"
if errorlevel 3 if not errorlevel 4 set "HOURS=168"
if errorlevel 2 if not errorlevel 3 set "HOURS=72"
if errorlevel 1 if not errorlevel 2 set "HOURS=24"

"%PS_EXE%" -NoProfile -ExecutionPolicy Bypass -Command ^
  "Set-StrictMode -Version 2.0; " ^
  "$since = (Get-Date).AddHours(-[int]$env:HOURS); " ^
  "$sysCrit = @(Get-WinEvent -FilterHashtable @{LogName='System'; Id=@(41,1001,6008); StartTime=$since} -ErrorAction SilentlyContinue); " ^
  "$diskEvents = @(Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName=@('disk','ntfs','stornvme','storahci','volmgr','partmgr'); Level=1,2,3; StartTime=$since} -ErrorAction SilentlyContinue); " ^
  "$appErrs = @(Get-WinEvent -FilterHashtable @{LogName='Application'; Id=@(1000,1001,1002); StartTime=$since} -ErrorAction SilentlyContinue); " ^
  "Write-Host ('Crash/Power: ' + $sysCrit.Count + ' | Storage: ' + $diskEvents.Count + ' | App Faults: ' + $appErrs.Count)"
pause

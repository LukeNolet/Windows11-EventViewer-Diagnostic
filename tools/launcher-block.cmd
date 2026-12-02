:: >>> LAUNCHER v1 - shared toolkit launcher. Do not edit by hand.
:: Source: github.com/LukeNolet/Powershell-sub-components- launcher/launcher-block.cmd
:: Sync  : node tools/sync-launcher.mjs <file.cmd>   Check: node tools/verify-toolkit.mjs
:: ----------------------------------------------------------------------------
:: Inputs (set above this block): TOOL_NAME TOOL_VERSION TOOL_TITLE
::   TOOL_ADMIN_REASON TOOL_ADMIN_REASON2 TOOL_UAC_DEFAULT(Y/N) TOOL_SWITCHES
::   TOOL_ALLOW_POSITIONAL(0/1) TOOL_PS5_ONLY(0/1) TOOL_DEFAULT_EXIT(0/1)
:: Exit codes: 0 OK or warnings only | 1 script error, not admin, cancelled
::             2 blocked or critical finding | 3+ tool-specific (see README)
:: ----------------------------------------------------------------------------
set "SCRIPT_PATH=%~f0"
set "SCRIPT_DIR=%~dp0"
set "SYS_DIR=%SystemRoot%\System32"
if defined PROCESSOR_ARCHITEW6432 if exist "%SystemRoot%\Sysnative\cmd.exe" set "SYS_DIR=%SystemRoot%\Sysnative"
set "PS5_EXE=%SYS_DIR%\WindowsPowerShell\v1.0\powershell.exe"
set "PF64=%ProgramFiles%"
if defined ProgramW6432 set "PF64=%ProgramW6432%"
if not defined TOOL_UAC_DEFAULT set "TOOL_UAC_DEFAULT=Y"
if not defined TOOL_DEFAULT_EXIT set "TOOL_DEFAULT_EXIT=0"
set "TOOLKIT_LAUNCHER_VERSION=1"
set "TOOLKIT_FORCE_PS5=0"
set "TOOLKIT_NONINTERACTIVE=0"
set "TOOLKIT_SKIP_WT_PROMPT=0"
set "TOOLKIT_ALLOW_PREVIEW=0"
set "TOOLKIT_NO_LOG=0"
set "TOOLKIT_ALLOW_SCROLL=0"
set "TOOLKIT_TOOL_ARGS="
set "TOOLKIT_POSITIONAL1="
set "TOOLKIT_POSITIONAL_REST="
for %%S in (%TOOL_SWITCHES%) do set "TOOLKIT_SW_%%S="
set "TOOLKIT_PAUSED_FLAG=%TEMP%\tk_paused_%RANDOM%%RANDOM%_%RANDOM%.tmp"
set "TOOLKIT_REPLAY_FILE=%TEMP%\tk_replay_%RANDOM%%RANDOM%_%RANDOM%.txt"
if exist "%TOOLKIT_PAUSED_FLAG%" del /f /q "%TOOLKIT_PAUSED_FLAG%" >nul 2>&1
if exist "%TOOLKIT_REPLAY_FILE%" del /f /q "%TOOLKIT_REPLAY_FILE%" >nul 2>&1

:TK_PARSE
if "%~1"=="" goto TK_PARSE_DONE
set "TK_ARG=%~1"
if /I "%~1"=="/?" goto TK_HELP
if /I "%~1"=="-?" goto TK_HELP
if /I "%~1"=="/Help" goto TK_HELP
if /I "%~1"=="-Help" goto TK_HELP
if /I "%~1"=="/ForcePS5" (set "TOOLKIT_FORCE_PS5=1" & shift & goto TK_PARSE)
if /I "%~1"=="-ForcePS5" (set "TOOLKIT_FORCE_PS5=1" & shift & goto TK_PARSE)
if /I "%~1"=="/NonInteractive" (set "TOOLKIT_NONINTERACTIVE=1" & shift & goto TK_PARSE)
if /I "%~1"=="-NonInteractive" (set "TOOLKIT_NONINTERACTIVE=1" & shift & goto TK_PARSE)
if /I "%~1"=="/NoWT" (set "TOOLKIT_SKIP_WT_PROMPT=1" & shift & goto TK_PARSE)
if /I "%~1"=="-NoWT" (set "TOOLKIT_SKIP_WT_PROMPT=1" & shift & goto TK_PARSE)
if /I "%~1"=="/AllowPreview" (set "TOOLKIT_ALLOW_PREVIEW=1" & shift & goto TK_PARSE)
if /I "%~1"=="-AllowPreview" (set "TOOLKIT_ALLOW_PREVIEW=1" & shift & goto TK_PARSE)
if /I "%~1"=="/NoLog" (set "TOOLKIT_NO_LOG=1" & shift & goto TK_PARSE)
if /I "%~1"=="-NoLog" (set "TOOLKIT_NO_LOG=1" & shift & goto TK_PARSE)
if /I "%~1"=="/AllowScroll" (set "TOOLKIT_ALLOW_SCROLL=1" & shift & goto TK_PARSE)
if /I "%~1"=="-AllowScroll" (set "TOOLKIT_ALLOW_SCROLL=1" & shift & goto TK_PARSE)
if /I "%~1"=="/NoScroll" (shift & goto TK_PARSE)
if /I "%~1"=="-NoScroll" (shift & goto TK_PARSE)
set "TK_HIT="
for %%S in (%TOOL_SWITCHES%) do if /I "%~1"=="/%%S" set "TK_HIT=%%S"
for %%S in (%TOOL_SWITCHES%) do if /I "%~1"=="-%%S" set "TK_HIT=%%S"
if defined TK_HIT set "TOOLKIT_SW_%TK_HIT%=1"
if defined TK_HIT set "TOOLKIT_TOOL_ARGS=%TOOLKIT_TOOL_ARGS% /%TK_HIT%"
if defined TK_HIT (shift & goto TK_PARSE)
if "%TK_ARG:~0,1%"=="/" goto TK_UNKNOWN
if "%TK_ARG:~0,1%"=="-" goto TK_UNKNOWN
if not "%TOOL_ALLOW_POSITIONAL%"=="1" goto TK_UNKNOWN
set "TOOLKIT_POSITIONAL1=%~f1"
shift
:TK_POS_LOOP
if "%~1"=="" goto TK_PARSE_DONE
set "TOOLKIT_POSITIONAL_REST=%TOOLKIT_POSITIONAL_REST% %1"
shift
goto TK_POS_LOOP
:TK_UNKNOWN
echo [WARN] Unknown argument ignored: %1   ^(run with /? for the list^)
shift
goto TK_PARSE

:TK_HELP
echo %TOOL_NAME% v%TOOL_VERSION%
echo.
echo Usage: "%~nx0" [standard switches] [tool switches]
echo.
echo Standard switches (all toolkit scripts):
echo   /ForcePS5        Use Windows PowerShell 5.1 even if PowerShell 7 is installed
echo   /NonInteractive  No prompts or pauses; abort instead of asking for UAC
echo   /NoWT            Stay in this console; do not reopen in Windows Terminal
echo   /AllowPreview    Use PowerShell 7 PREVIEW (pre-release) without asking when no stable PowerShell 7 exists
echo   /NoLog           Do not write a log file
echo   /AllowScroll     Keep normal scrollback during the run (no-scroll screen off)
echo(  /?               Show this help
echo.
if defined TOOL_SWITCHES echo Tool switches: %TOOL_SWITCHES%  (prefix each with /)
if defined TOOL_SWITCHES echo.
echo Exit codes: 0 OK or warnings only, 1 error / not admin / cancelled,
echo             2 blocked or critical finding, 3+ tool-specific (see README).
exit /b 0

:TK_PARSE_DONE
set "TK_ARG="
set "TK_HIT="
set "PS_EXE=%PS5_EXE%"
set "TOOLKIT_PS_ENGINE=WindowsPowerShell5.1"
if "%TOOL_PS5_ONLY%"=="1" set "TOOLKIT_FORCE_PS5=1"
set "TK_PS7_EXE="
set "TK_PS7_TRUST="
:: PowerShell 7 search order: 1 MSI install, 2 Microsoft Store / MSIX execution alias, 3 the alias found by where.exe
:: (some Windows builds hide the alias from "if exist"), 4 the Store package folder (needs rights to list WindowsApps),
:: 5 PowerShell PREVIEW (MSI or Store alias), only when no stable build exists. Whatever is found is verified as
:: published by Microsoft, and a preview needs consent, before it is used (section 2b below).
if not "%TOOLKIT_FORCE_PS5%"=="1" if exist "%PF64%\PowerShell\7\pwsh.exe" set "TK_PS7_EXE=%PF64%\PowerShell\7\pwsh.exe"
if not "%TOOLKIT_FORCE_PS5%"=="1" if not defined TK_PS7_EXE if exist "%LOCALAPPDATA%\Microsoft\WindowsApps\pwsh.exe" set "TK_PS7_EXE=%LOCALAPPDATA%\Microsoft\WindowsApps\pwsh.exe"
if not "%TOOLKIT_FORCE_PS5%"=="1" if not defined TK_PS7_EXE for /f "delims=" %%P in ('"%SYS_DIR%\where.exe" "%LOCALAPPDATA%\Microsoft\WindowsApps:pwsh.exe" 2^>nul') do if not defined TK_PS7_EXE set "TK_PS7_EXE=%%P" & set "TK_PS7_TRUST=1"
if not "%TOOLKIT_FORCE_PS5%"=="1" if not defined TK_PS7_EXE for /f "delims=" %%P in ('dir /b /ad /o:n "%PF64%\WindowsApps\Microsoft.PowerShell_*__8wekyb3d8bbwe" 2^>nul') do if exist "%PF64%\WindowsApps\%%P\pwsh.exe" set "TK_PS7_EXE=%PF64%\WindowsApps\%%P\pwsh.exe"
if not "%TOOLKIT_FORCE_PS5%"=="1" if not defined TK_PS7_EXE if exist "%PF64%\PowerShell\7-preview\pwsh.exe" set "TK_PS7_EXE=%PF64%\PowerShell\7-preview\pwsh.exe"
if not "%TOOLKIT_FORCE_PS5%"=="1" if not defined TK_PS7_EXE if exist "%LOCALAPPDATA%\Microsoft\WindowsApps\pwsh-preview.exe" set "TK_PS7_EXE=%LOCALAPPDATA%\Microsoft\WindowsApps\pwsh-preview.exe"
if defined TK_PS7_EXE set "TOOLKIT_PS_ENGINE=PowerShell7"
if defined TK_PS7_EXE set "PS_EXE=%TK_PS7_EXE%"
set "TK_FWD="
if "%TOOLKIT_FORCE_PS5%"=="1" set "TK_FWD=%TK_FWD% /ForcePS5"
if "%TOOLKIT_ALLOW_PREVIEW%"=="1" set "TK_FWD=%TK_FWD% /AllowPreview"
if "%TOOLKIT_NO_LOG%"=="1" set "TK_FWD=%TK_FWD% /NoLog"
if "%TOOLKIT_ALLOW_SCROLL%"=="1" set "TK_FWD=%TK_FWD% /AllowScroll"
set "TK_FWD=%TK_FWD%%TOOLKIT_TOOL_ARGS%"

:: Lock PATH and working directory to System32 (no CWD / PATH binary hijacking)
set "PATH=%SYS_DIR%;%SystemRoot%\System32;%SystemRoot%;%SystemRoot%\System32\Wbem;%SystemRoot%\System32\WindowsPowerShell\v1.0"
cd /d "%SystemRoot%\System32" >nul 2>&1

if not exist "%PS5_EXE%" (
    echo [ERROR] Windows PowerShell was not found at: %PS5_EXE%
    if not "%TOOLKIT_NONINTERACTIVE%"=="1" pause
    exit /b 1
)

:: 0. FIND WINDOWS TERMINAL ONCE (the elevation below and the handoff after it both use it;
:: /NoWT and /NonInteractive never look for it)
set "TK_WT_EXE="
if "%TOOLKIT_SKIP_WT_PROMPT%"=="1" goto TK_WT_FOUND
if "%TOOLKIT_NONINTERACTIVE%"=="1" goto TK_WT_FOUND
if exist "%LOCALAPPDATA%\Microsoft\WindowsApps\wt.exe" set "TK_WT_EXE=%LOCALAPPDATA%\Microsoft\WindowsApps\wt.exe"
if not defined TK_WT_EXE if exist "%PF64%\Windows Terminal\wt.exe" set "TK_WT_EXE=%PF64%\Windows Terminal\wt.exe"
if not defined TK_WT_EXE if exist "%LOCALAPPDATA%\Programs\Windows Terminal\wt.exe" set "TK_WT_EXE=%LOCALAPPDATA%\Programs\Windows Terminal\wt.exe"
if not defined TK_WT_EXE for /f "delims=" %%P in ('"%SYS_DIR%\where.exe" "%LOCALAPPDATA%\Microsoft\WindowsApps:wt.exe" 2^>nul') do if not defined TK_WT_EXE set "TK_WT_EXE=%%P"
if not defined TK_WT_EXE for /f "delims=" %%P in ('dir /b /ad /o:n "%PF64%\WindowsApps\Microsoft.WindowsTerminal_*__8wekyb3d8bbwe" 2^>nul') do if exist "%PF64%\WindowsApps\%%P\wt.exe" set "TK_WT_EXE=%PF64%\WindowsApps\%%P\wt.exe"
:: Use Windows Terminal only when wt.exe is verified as published by Microsoft (signature, or the Microsoft Store package for the alias)
if defined TK_WT_EXE "%PS5_EXE%" -NoProfile -ExecutionPolicy Bypass -Command "$p = $env:TK_WT_EXE; $ms = '^CN=Microsoft Corporation(,|$)'; $ok = $false; try { $s = Get-AuthenticodeSignature -LiteralPath $p -ErrorAction Stop; if ($s.Status -eq 'Valid' -and $s.SignerCertificate.Subject -match $ms) { $ok = $true } } catch {}; if (-not $ok -and $p -like '*\WindowsApps\*') { try { $k = @(Get-AppxPackage -Name 'Microsoft.WindowsTerminal' -ErrorAction Stop | Where-Object { $_.PublisherId -eq '8wekyb3d8bbwe' -and $_.Publisher -match $ms }); if ($k.Count -gt 0) { $ok = $true } } catch {} }; if ($ok) { exit 0 } else { exit 20 }" >nul 2>&1
if defined TK_WT_EXE if "%ERRORLEVEL%"=="20" set "TK_WT_EXE="
:TK_WT_FOUND

:: 1. ADMINISTRATOR CHECK (fltmc, then High / System integrity SID)
set "IS_ADMIN=0"
"%SYS_DIR%\fltmc.exe" >nul 2>&1
if "%ERRORLEVEL%"=="0" set "IS_ADMIN=1"
if "%IS_ADMIN%"=="1" goto TK_ADMIN_OK
"%SYS_DIR%\whoami.exe" /groups 2>nul | "%SYS_DIR%\findstr.exe" /C:"S-1-16-12288" /C:"S-1-16-16384" >nul 2>&1
if "%ERRORLEVEL%"=="0" set "IS_ADMIN=1"
if "%IS_ADMIN%"=="1" goto TK_ADMIN_OK

if not "%TOOLKIT_NONINTERACTIVE%"=="1" goto TK_NOADMIN_ASK
:: Non-interactive: nobody can answer a UAC question. Write a short log (logs folder next to the
:: script, else %TEMP%) and show one line that points to it. Single-line ifs on purpose: a path
:: with a closing parenthesis would break a parenthesised block.
set "TK_ABORT_WHY=Not running as Administrator (non-interactive session, no elevation offered)."
call :TK_NOADMIN_LOG
if defined TK_LOGDIR echo [ABORTED] Not running as Administrator. Log: %TK_LOGDIR%\Launcher_Debug.log
if not defined TK_LOGDIR echo [ABORTED] Not running as Administrator. No log could be written.
exit /b 1
:TK_NOADMIN_ASK
echo [WARNING] This script was NOT launched as Administrator.
if defined TOOL_ADMIN_REASON echo           %TOOL_ADMIN_REASON%
if defined TOOL_ADMIN_REASON2 echo           %TOOL_ADMIN_REASON2%
echo.
if /I "%TOOL_UAC_DEFAULT%"=="N" (
    "%SYS_DIR%\choice.exe" /C YN /T 60 /D N /N /M "Elevate to Administrator via User Account Control (UAC) now? [Y/N] (Defaults to No in 60s): "
) else (
    "%SYS_DIR%\choice.exe" /C YN /T 60 /D Y /N /M "Elevate to Administrator via User Account Control (UAC) now? [Y/N] (Defaults to Yes in 60s): "
)
if not "%ERRORLEVEL%"=="1" (
    set "TK_ABORT_WHY=Elevation declined or timed out at the UAC question."
    call :TK_NOADMIN_LOG
    echo.
    echo [ABORTED] Elevation declined or timed out. Right-click the script and
    echo           select "Run as administrator" ^(or launch from an elevated prompt^).
    pause
    exit /b 1
)
:: Inline elevation of signed System32\cmd.exe: no temp files, args passed via env
"%PS5_EXE%" -NoProfile -ExecutionPolicy Bypass -Command ^
  "Set-StrictMode -Version 2.0; $sp = $env:SCRIPT_PATH; if ([string]::IsNullOrWhiteSpace($sp) -or -not (Test-Path -LiteralPath $sp) -or $sp.IndexOf([char]34) -ge 0) { exit 1 }; $q = [char]34; $inner = $q + $sp + $q + $env:TK_FWD;" ^
  "if ($env:TOOLKIT_SKIP_WT_PROMPT -eq '1') { $inner += ' /NoWT' }; if (-not [string]::IsNullOrEmpty($env:TOOLKIT_POSITIONAL1)) { $inner += ' ' + $q + $env:TOOLKIT_POSITIONAL1 + $q + $env:TOOLKIT_POSITIONAL_REST };" ^
  "$cmdExe = Join-Path ([Environment]::SystemDirectory) 'cmd.exe'; $wt = [string]$env:TK_WT_EXE;" ^
  "if ($wt.Length -gt 0) { try { $tt = [string]$env:TOOL_TITLE; if ([string]::IsNullOrWhiteSpace($tt)) { $tt = 'Toolkit' }; $rest = [string]$env:TK_FWD + ' ' + [string]$env:TOOLKIT_POSITIONAL1 + [string]$env:TOOLKIT_POSITIONAL_REST;" ^
  "$same = @([Security.Principal.WindowsIdentity]::GetCurrent().Groups | Where-Object { $_.Value -eq 'S-1-5-32-544' }).Count -gt 0;" ^
  "if ($same -and $sp -notmatch '[;\x5E&|<>\x25!\x22]' -and $rest -notmatch '[;\x5E&|<>\x25!]' -and $tt -notmatch '[;\x22]') { $a = ' /NoWT' + $env:TK_FWD; if (-not [string]::IsNullOrEmpty($env:TOOLKIT_POSITIONAL1)) { $a += ' ' + $q + $env:TOOLKIT_POSITIONAL1 + $q + $env:TOOLKIT_POSITIONAL_REST };" ^
  "$argStr = '-w new new-tab --title ' + $q + $tt + $q + ' -- ' + $q + $cmdExe + $q + ' /d /c call ' + $q + $sp + $q + $a;" ^
  "Start-Process -FilePath $wt -ArgumentList $argStr -WorkingDirectory ([Environment]::SystemDirectory) -Verb RunAs -ErrorAction Stop; Write-Host '[INFO] Opened an elevated Windows Terminal window. This window can be closed.'; exit 0 } } catch { $w = $_.Exception; if (($w -is [System.ComponentModel.Win32Exception]) -and $w.NativeErrorCode -eq 1223) { exit 1223 } } };" ^
  "try { $p = Start-Process -FilePath $cmdExe -ArgumentList ('/d /c ' + $q + $inner + $q) -WorkingDirectory ([Environment]::SystemDirectory) -Verb RunAs -PassThru -ErrorAction Stop } catch { exit 1223 };" ^
  "if ($null -eq $p) { exit 0 }; try { $null = $p.Handle; Write-Host '[INFO] Running in the elevated window. This window closes when it finishes.'; $p.WaitForExit(); $c = $p.ExitCode } catch { $c = 0 }; if ($null -eq $c -or [int]$c -eq 1223) { $c = 1 }; exit [int]$c"
set "TK_ELEV_EXIT=%ERRORLEVEL%"
if "%TK_ELEV_EXIT%"=="1223" (
    echo [ERROR] UAC elevation was cancelled, unavailable, or failed.
    pause
    exit /b 1
)
:: The elevated window's exit code (0 when it handed off to Windows Terminal; see README)
if "%TK_ELEV_EXIT%"=="-1073741510" set "TK_ELEV_EXIT=1"
exit /b %TK_ELEV_EXIT%
:: Writes logs\Launcher_Debug.log (one file, overwritten each time) before the payload exists.
:: Falls back to %TEMP%. Sets TK_LOGDIR to the folder used, or clears it when nothing was writable.
:: Records no computer, user or path names.
:TK_NOADMIN_LOG
set "TK_LOGDIR=%SCRIPT_DIR%logs"
if not exist "%TK_LOGDIR%\" md "%TK_LOGDIR%" >nul 2>&1
copy /y nul "%TK_LOGDIR%\Launcher_Debug.log" >nul 2>&1
if errorlevel 1 set "TK_LOGDIR=%TEMP%"
copy /y nul "%TK_LOGDIR%\Launcher_Debug.log" >nul 2>&1
if errorlevel 1 set "TK_LOGDIR="
if not defined TK_LOGDIR exit /b 1
>>"%TK_LOGDIR%\Launcher_Debug.log" echo Launcher log : written before the PowerShell payload started
>>"%TK_LOGDIR%\Launcher_Debug.log" echo Time         : %DATE% %TIME%
>>"%TK_LOGDIR%\Launcher_Debug.log" echo Tool         : %TOOL_NAME% v%TOOL_VERSION%
>>"%TK_LOGDIR%\Launcher_Debug.log" echo Result       : ABORTED, exit code 1
>>"%TK_LOGDIR%\Launcher_Debug.log" echo Reason       : %TK_ABORT_WHY%
if defined TOOL_ADMIN_REASON >>"%TK_LOGDIR%\Launcher_Debug.log" echo Needs admin   : %TOOL_ADMIN_REASON%
if defined TOOL_ADMIN_REASON2 >>"%TK_LOGDIR%\Launcher_Debug.log" echo Needs admin   : %TOOL_ADMIN_REASON2%
>>"%TK_LOGDIR%\Launcher_Debug.log" echo Next step    : run this script from an elevated window, or accept the UAC question.
exit /b 0

:TK_ADMIN_OK
:: 2. WINDOWS TERMINAL HANDOFF (keeps elevation; /NoWT or /NonInteractive skip it)
if defined WT_SESSION goto TK_WT_DONE
if "%TOOLKIT_SKIP_WT_PROMPT%"=="1" goto TK_WT_DONE
if "%TOOLKIT_NONINTERACTIVE%"=="1" goto TK_WT_DONE
if not defined TK_WT_EXE goto TK_WT_DONE
:: Always System32\cmd.exe inside 64-bit wt.exe, '--' separator, refuse wt/cmd metacharacters
"%PS5_EXE%" -NoProfile -ExecutionPolicy Bypass -Command ^
  "Set-StrictMode -Version 2.0; $sp = $env:SCRIPT_PATH; $tt = [string]$env:TOOL_TITLE; $rest = [string]$env:TK_FWD + ' ' + [string]$env:TOOLKIT_POSITIONAL1 + [string]$env:TOOLKIT_POSITIONAL_REST;" ^
  "if ([string]::IsNullOrWhiteSpace($sp) -or -not (Test-Path -LiteralPath $sp) -or $sp -match '[;\x5E&|<>\x25!\x22]' -or $rest -match '[;\x5E&|<>\x25!]' -or $tt -match '[;\x22]') { exit 2 }; $q = [char]34;" ^
  "$a = ' /NoWT' + $env:TK_FWD; if (-not [string]::IsNullOrEmpty($env:TOOLKIT_POSITIONAL1)) { $a += ' ' + $q + $env:TOOLKIT_POSITIONAL1 + $q + $env:TOOLKIT_POSITIONAL_REST };" ^
  "if ([string]::IsNullOrWhiteSpace($tt)) { $tt = 'Toolkit' }; $cmdExe = Join-Path ([Environment]::SystemDirectory) 'cmd.exe';" ^
  "$argStr = '-w new new-tab --title ' + $q + $tt + $q + ' -- ' + $q + $cmdExe + $q + ' /d /c call ' + $q + $sp + $q + $a;" ^
  "try { Start-Process -FilePath $env:TK_WT_EXE -ArgumentList $argStr -WorkingDirectory ([Environment]::SystemDirectory) -ErrorAction Stop } catch { exit 3 }" >nul 2>&1
if "%ERRORLEVEL%"=="0" exit /b 0
echo [INFO] Unable to launch Windows Terminal; continuing in the current console.

:TK_WT_DONE
:: 2b. VERIFY THE POWERSHELL 7 FOUND ABOVE (runs only in the instance that will run the payload, so a UAC
:: relaunch or the Windows Terminal handoff does not ask twice). Exit 0 = Microsoft stable, 10 = Microsoft
:: PREVIEW, 20 = could not be verified as published by Microsoft.
if not defined TK_PS7_EXE goto TK_PS7_CHECKED
"%PS5_EXE%" -NoProfile -ExecutionPolicy Bypass -Command "$p = $env:TK_PS7_EXE; $ms = '^CN=Microsoft Corporation(,|$)'; $ok = $false; $pre = ($p -match '\\7-preview\\|pwsh-preview\.exe'); try { $s = Get-AuthenticodeSignature -LiteralPath $p -ErrorAction Stop; if ($s.Status -eq 'Valid' -and $s.SignerCertificate.Subject -match $ms) { $ok = $true } } catch {}; if (-not $ok -and $p -like '*\WindowsApps\*') { try { $k = @(Get-AppxPackage -Name 'Microsoft.PowerShell*' -ErrorAction Stop | Where-Object { $_.PublisherId -eq '8wekyb3d8bbwe' -and $_.Publisher -match $ms }); if ($k.Count -gt 0) { $ok = $true } } catch {} }; if ($ok -and -not $pre) { try { $v = (Get-Item -LiteralPath $p -ErrorAction Stop).VersionInfo.ProductVersion; if ($v -match '-(preview|rc)') { $pre = $true } } catch {} }; if (-not $ok) { exit 20 }; if ($pre) { exit 10 }; exit 0" >nul 2>&1
set "TK_PS7_RC=%ERRORLEVEL%"
if "%TK_PS7_RC%"=="0" goto TK_PS7_CHECKED
if "%TK_PS7_RC%"=="10" goto TK_PS7_PREVIEW
echo [WARN] A PowerShell 7 was found but could not be verified as published by Microsoft, so it is not used.
echo        Falling back to Windows PowerShell 5.1.
goto TK_PS7_FALLBACK
:TK_PS7_PREVIEW
echo [WARN] Only PowerShell 7 PREVIEW was found. Preview builds are pre-release and may be unstable.
if "%TOOLKIT_ALLOW_PREVIEW%"=="1" goto TK_PS7_CHECKED
if "%TOOLKIT_NONINTERACTIVE%"=="1" (
    echo        Falling back to Windows PowerShell 5.1 ^(use /AllowPreview to run on the preview^).
    goto TK_PS7_FALLBACK
)
"%SYS_DIR%\choice.exe" /C YN /T 20 /D N /N /M "Use the preview anyway? [Y/N] (Defaults to No in 20s: Windows PowerShell 5.1 is used): "
if "%ERRORLEVEL%"=="1" goto TK_PS7_CHECKED
echo        Falling back to Windows PowerShell 5.1.
:TK_PS7_FALLBACK
set "TK_PS7_EXE="
set "TK_PS7_TRUST="
set "TOOLKIT_PS_ENGINE=WindowsPowerShell5.1"
set "PS_EXE=%PS5_EXE%"
:TK_PS7_CHECKED

:: 3. TOOL ADAPTER (maps TOOLKIT_* to the payload's own names), then the payload
call :TOOL_ADAPTER
if not exist "%PS_EXE%" if not defined TK_PS7_TRUST set "PS_EXE=%PS5_EXE%"
"%PS_EXE%" -NoProfile -ExecutionPolicy Bypass -Command ^
  "if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') { Write-Host ('[ERROR] PowerShell is running in ' + $ExecutionContext.SessionState.LanguageMode + ' mode (an AppLocker or Windows Defender Application Control policy). This tool needs FullLanguage mode; ask the administrator of this PC to allow it.') -ForegroundColor Red; exit 1 };" ^
  "try { $tp = [System.IO.Path]::GetTempPath(); $old = [DateTime]::Now.AddDays(-1); foreach ($pat in @('tk_paused_*.tmp', 'tk_replay_*.txt', 'tk_proc_*.out', 'tk_proc_*.err')) { foreach ($f in [System.IO.Directory]::GetFiles($tp, $pat)) { if ([System.IO.File]::GetLastWriteTime($f) -lt $old) { try { [System.IO.File]::Delete($f) } catch {} } } } } catch {};" ^
  "$global:TOOLKIT_EXIT_CODE = $null; try { if (-not [string]::IsNullOrWhiteSpace($env:TOOL_TITLE)) { $Host.UI.RawUI.WindowTitle = $env:TOOL_TITLE } } catch {}; $p = $env:SCRIPT_PATH;" ^
  "$lines = [System.IO.File]::ReadAllLines($p, [System.Text.Encoding]::ASCII); $m = '#' + '===PS1_START==='; $idx = [Array]::IndexOf($lines, $m);" ^
  "if ($idx -lt 0) { [Console]::Error.WriteLine('[ERROR] Embedded payload marker not found.'); exit 1 }; $code = ($lines[($idx + 1)..($lines.Length - 1)] -join [Environment]::NewLine);" ^
  "try { & ([ScriptBlock]::Create($code)) } catch { Write-Host ('[ERROR] ' + $_.Exception.Message) -ForegroundColor Red; exit 1 }; if ($null -ne $global:TOOLKIT_EXIT_CODE) { exit [int]$global:TOOLKIT_EXIT_CODE };" ^
  "exit [int]$env:TOOL_DEFAULT_EXIT"
set "PS_EXIT=%ERRORLEVEL%"
:: Ctrl+C / Ctrl+Break end PowerShell with STATUS_CONTROL_C_EXIT (0xC000013A): report it as 1 (cancelled)
if "%PS_EXIT%"=="-1073741510" set "PS_EXIT=1"

:: 4. SAFETY NET: PowerShell ended while the no-scroll screen was still active
:: (crash or forced exit). Leave the alternate buffer, then replay the output
:: into the normal buffer so it can be scrolled and copied.
if not exist "%TOOLKIT_REPLAY_FILE%" goto TK_REPLAY_DONE
"%PS5_EXE%" -NoProfile -ExecutionPolicy Bypass -Command "try { [Console]::Write([string][char]27 + '[?1049l') } catch {}"
echo.
echo [INFO] The run ended before the screen was restored. Its output is repeated
echo        below so you can scroll back and copy it.
echo ----------------------------------------------------------------------------
:: The file is UTF-8 (event messages on non-English Windows are not ASCII); "type" would print
:: it in the OEM code page, so PowerShell prints it and "type" is only the fallback.
"%PS5_EXE%" -NoProfile -ExecutionPolicy Bypass -Command "try { Write-Host ([System.IO.File]::ReadAllText($env:TOOLKIT_REPLAY_FILE, [System.Text.Encoding]::UTF8)) } catch { exit 1 }"
if errorlevel 1 type "%TOOLKIT_REPLAY_FILE%"
echo ----------------------------------------------------------------------------
del /f /q "%TOOLKIT_REPLAY_FILE%" >nul 2>&1
:TK_REPLAY_DONE

if not "%PS_EXIT%"=="0" (
    echo.
    echo [WARN] Script exited with code %PS_EXIT%.
)
if exist "%TOOLKIT_PAUSED_FLAG%" (
    del /f /q "%TOOLKIT_PAUSED_FLAG%" >nul 2>&1
) else (
    if not "%TOOLKIT_NONINTERACTIVE%"=="1" (
        echo.
        echo Press any key to close this window...
        pause >nul
    )
)
exit /b %PS_EXIT%
:: <<< LAUNCHER v1

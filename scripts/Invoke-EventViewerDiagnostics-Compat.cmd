@echo off
setlocal EnableExtensions DisableDelayedExpansion
:: ============================================================================
:: Windows Event Viewer & System Diagnostics Toolkit (Compat - 24H2 & Older)
:: File    : Invoke-EventViewerDiagnostics-Compat.cmd
:: Version : 2.5.0
:: Target  : Windows 10 (1507-22H2), Windows 11 (21H2-24H2 & LTSC 2024),
::           Windows Server 2016-2025 Desktop Experience & Server Core
::           (OS Build <= 26100)
:: Note    : For Windows 11 25H2 and newer (Build 26200+), use
::           Invoke-EventViewerDiagnostics.cmd
:: Runtime : PowerShell 7.x (pwsh.exe) Auto-Detect -> Windows PowerShell 5.0/5.1
::           Set-StrictMode -Version 2.0 | Pass /ForcePS5 for Windows PowerShell 5.x
:: Help    : Invoke-EventViewerDiagnostics-Compat.cmd /?
:: ============================================================================
:: ---- TOOL CONFIG (read by the shared launcher block below) ---------------
set "TOOL_NAME=Windows Event Viewer and System Diagnostics Toolkit - Compat, 24H2 and older"
set "TOOL_VERSION=2.5.0"
set "TOOL_TITLE=Windows Event Viewer Diagnostics (Compat <=24H2)"
set "TOOL_ADMIN_REASON=Administrator privileges are required to export .evtx logs, read Kernel-Power, BugCheck,"
set "TOOL_ADMIN_REASON2=WHEA, storage, Secure Boot, crash dump, BitLocker and CBS / DISM servicing data."
set "TOOL_UAC_DEFAULT=Y"
set "TOOL_SWITCHES=AllTime Level1 Level2 Level3"
set "TOOL_ALLOW_POSITIONAL=0"
set "TOOL_PS5_ONLY=0"
set "TOOL_DEFAULT_EXIT=0"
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
if not "%TOOLKIT_FORCE_PS5%"=="1" if exist "%PF64%\PowerShell\7\pwsh.exe" set "TOOLKIT_PS_ENGINE=PowerShell7"
if "%TOOLKIT_PS_ENGINE%"=="PowerShell7" set "PS_EXE=%PF64%\PowerShell\7\pwsh.exe"
set "TK_FWD="
if "%TOOLKIT_FORCE_PS5%"=="1" set "TK_FWD=%TK_FWD% /ForcePS5"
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

:: 1. ADMINISTRATOR CHECK (fltmc, then High / System integrity SID)
set "IS_ADMIN=0"
"%SYS_DIR%\fltmc.exe" >nul 2>&1
if "%ERRORLEVEL%"=="0" set "IS_ADMIN=1"
if "%IS_ADMIN%"=="1" goto TK_ADMIN_OK
"%SYS_DIR%\whoami.exe" /groups 2>nul | "%SYS_DIR%\findstr.exe" /C:"S-1-16-12288" /C:"S-1-16-16384" >nul 2>&1
if "%ERRORLEVEL%"=="0" set "IS_ADMIN=1"
if "%IS_ADMIN%"=="1" goto TK_ADMIN_OK

echo [WARNING] This script was NOT launched as Administrator.
if defined TOOL_ADMIN_REASON echo           %TOOL_ADMIN_REASON%
if defined TOOL_ADMIN_REASON2 echo           %TOOL_ADMIN_REASON2%
echo.
if "%TOOLKIT_NONINTERACTIVE%"=="1" (
    echo [ABORTED] Non-interactive session lacks Administrator privileges.
    exit /b 1
)
if /I "%TOOL_UAC_DEFAULT%"=="N" (
    "%SYS_DIR%\choice.exe" /C YN /T 60 /D N /N /M "Elevate to Administrator via User Account Control (UAC) now? [Y/N] (Defaults to No in 60s): "
) else (
    "%SYS_DIR%\choice.exe" /C YN /T 60 /D Y /N /M "Elevate to Administrator via User Account Control (UAC) now? [Y/N] (Defaults to Yes in 60s): "
)
if not "%ERRORLEVEL%"=="1" (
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
  "$cmdExe = Join-Path ([Environment]::SystemDirectory) 'cmd.exe';" ^
  "try { Start-Process -FilePath $cmdExe -ArgumentList ('/d /c ' + $q + $inner + $q) -WorkingDirectory ([Environment]::SystemDirectory) -Verb RunAs -ErrorAction Stop } catch { exit 1 }"
if not "%ERRORLEVEL%"=="0" (
    echo [ERROR] UAC elevation was cancelled, unavailable, or failed.
    pause
    exit /b 1
)
exit /b 0

:TK_ADMIN_OK
:: 2. WINDOWS TERMINAL HANDOFF (keeps elevation; /NoWT or /NonInteractive skip it)
if defined WT_SESSION goto TK_WT_DONE
if "%TOOLKIT_SKIP_WT_PROMPT%"=="1" goto TK_WT_DONE
if "%TOOLKIT_NONINTERACTIVE%"=="1" goto TK_WT_DONE
set "TK_WT_EXE="
if exist "%LOCALAPPDATA%\Microsoft\WindowsApps\wt.exe" set "TK_WT_EXE=%LOCALAPPDATA%\Microsoft\WindowsApps\wt.exe"
if not defined TK_WT_EXE if exist "%PF64%\Windows Terminal\wt.exe" set "TK_WT_EXE=%PF64%\Windows Terminal\wt.exe"
if not defined TK_WT_EXE if exist "%LOCALAPPDATA%\Programs\Windows Terminal\wt.exe" set "TK_WT_EXE=%LOCALAPPDATA%\Programs\Windows Terminal\wt.exe"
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
:: 3. TOOL ADAPTER (maps TOOLKIT_* to the payload's own names), then the payload
call :TOOL_ADAPTER
if not exist "%PS_EXE%" set "PS_EXE=%PS5_EXE%"
"%PS_EXE%" -NoProfile -ExecutionPolicy Bypass -Command ^
  "$global:TOOLKIT_EXIT_CODE = $null; try { if (-not [string]::IsNullOrWhiteSpace($env:TOOL_TITLE)) { $Host.UI.RawUI.WindowTitle = $env:TOOL_TITLE } } catch {}; $p = $env:SCRIPT_PATH;" ^
  "$lines = [System.IO.File]::ReadAllLines($p, [System.Text.Encoding]::ASCII); $m = '#' + '===PS1_START==='; $idx = [Array]::IndexOf($lines, $m);" ^
  "if ($idx -lt 0) { [Console]::Error.WriteLine('[ERROR] Embedded payload marker not found.'); exit 1 }; $code = ($lines[($idx + 1)..($lines.Length - 1)] -join [Environment]::NewLine);" ^
  "try { & ([ScriptBlock]::Create($code)) } catch { Write-Host ('[ERROR] ' + $_.Exception.Message) -ForegroundColor Red; exit 1 }; if ($null -ne $global:TOOLKIT_EXIT_CODE) { exit [int]$global:TOOLKIT_EXIT_CODE };" ^
  "exit [int]$env:TOOL_DEFAULT_EXIT"
set "PS_EXIT=%ERRORLEVEL%"

:: 4. SAFETY NET: PowerShell ended while the no-scroll screen was still active
:: (crash or forced exit). Leave the alternate buffer, then replay the output
:: into the normal buffer so it can be scrolled and copied.
if not exist "%TOOLKIT_REPLAY_FILE%" goto TK_REPLAY_DONE
"%PS5_EXE%" -NoProfile -ExecutionPolicy Bypass -Command "try { [Console]::Write([string][char]27 + '[?1049l') } catch {}"
echo.
echo [INFO] The run ended before the screen was restored. Its output is repeated
echo        below so you can scroll back and copy it.
echo ----------------------------------------------------------------------------
type "%TOOLKIT_REPLAY_FILE%"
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

:TOOL_ADAPTER
:: Map the shared TOOLKIT_* variables to the names this payload reads.
set "EVD_VERSION=%TOOL_VERSION%"
set "EVD_EDITION=Compat-24H2AndOlder"
set "PS_ENGINE=%TOOLKIT_PS_ENGINE%"
set "FORCE_PS5=%TOOLKIT_FORCE_PS5%"
set "EVD_NONINTERACTIVE=%TOOLKIT_NONINTERACTIVE%"
set "EVD_SKIP_WT=%TOOLKIT_SKIP_WT_PROMPT%"
set "EVD_NO_LOG=%TOOLKIT_NO_LOG%"
set "EVD_ALLOW_SCROLL=%TOOLKIT_ALLOW_SCROLL%"
set "EVD_ALL_TIME=0"
if "%TOOLKIT_SW_AllTime%"=="1" set "EVD_ALL_TIME=1"
set "EVD_DETAIL_LEVEL="
if "%TOOLKIT_SW_Level1%"=="1" set "EVD_DETAIL_LEVEL=1"
if "%TOOLKIT_SW_Level2%"=="1" set "EVD_DETAIL_LEVEL=2"
if "%TOOLKIT_SW_Level3%"=="1" set "EVD_DETAIL_LEVEL=3"
goto :eof

#===PS1_START===
Set-StrictMode -Version 2.0
$global:ProgressPreference = 'SilentlyContinue'
$VerbosePreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'

# >>> COMPONENT Toolkit-ScrollbackReplay (verbatim copy of LukeNolet/Powershell-sub-components-/components/console/Toolkit-ScrollbackReplay - do not edit here)
# ============================================================================
# Component : Toolkit-ScrollbackReplay
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: nothing (self-contained)
# Purpose   : Run the tool inside the VT alternate screen buffer ("no-scroll",
#             so the window never scrolls into empty black space), then at
#             finish / error / Ctrl+C return to the normal buffer and REPLAY
#             everything that was printed, so the operator can scroll back and
#             copy/paste the full session text.
#
# How it works
#   1. Enter-ToolkitAltBuffer switches to the alternate buffer and turns on
#      capture. While capture is on, the Write-Host proxy below records every
#      Write-Host call (text, colors, -NoNewline) in memory and, when the
#      launcher provides $env:TOOLKIT_REPLAY_FILE, appends the plain text to
#      that file as a crash-safe copy.
#   2. Exit-ToolkitAltBuffer switches back to the normal buffer and re-prints
#      the captured output (with its colors) between two banner lines, then
#      deletes TOOLKIT_REPLAY_FILE. Call it from the outermost finally block.
#   3. Wait-ToolkitExitKey shows the close prompt in the normal buffer, after
#      QuickEdit has been restored, so text can be selected and copied.
#   4. Launcher contract (crash safety): if PowerShell dies before step 2,
#      TOOLKIT_REPLAY_FILE still exists. The .cmd launcher then emits
#      ESC[?1049l, types the file and pauses. See launcher/ in this repo.
#
# Recommended finally-block order
#   Stop-Transcript (if used) -> restore console input mode (QuickEdit) ->
#   Exit-ToolkitAltBuffer -> Wait-ToolkitExitKey -> other cleanup.
#
# Notes
#   - Only Write-Host output is captured. Output written with
#     [Console]::Write, native tools printing straight to the console, and
#     prompt text typed by choice.exe / Read-Host are not captured.
#   - The proxy is transparent: it forwards the exact bound parameters to
#     Microsoft.PowerShell.Utility\Write-Host, so Start-Transcript still
#     records the output as before.
#   - Capture is capped (default 20000 records); the oldest records are
#     dropped first and the replay banner says how many were dropped.
# ============================================================================
Set-StrictMode -Version 2.0

$script:ToolkitCaptureEnabled  = $false
$script:ToolkitCaptureMax      = 20000
$script:ToolkitCaptureDropped  = 0
$script:ToolkitCaptureBuffer   = New-Object System.Collections.Generic.List[object]
$script:ToolkitAltBufferActive = $false
$script:ToolkitReplayFileOk    = $false

function Write-Host {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $false, Position = 0, ValueFromPipeline = $true)]
        [AllowNull()]
        [object]$Object,
        [Parameter(Mandatory = $false)]
        [switch]$NoNewline,
        [Parameter(Mandatory = $false)]
        [object]$Separator,
        [Parameter(Mandatory = $false)]
        [System.ConsoleColor]$ForegroundColor,
        [Parameter(Mandatory = $false)]
        [System.ConsoleColor]$BackgroundColor
    )
    process {
        if ($script:ToolkitCaptureEnabled) {
            try { Add-ToolkitCaptureRecord -BoundParameters $PSBoundParameters } catch {}
        }
        Microsoft.PowerShell.Utility\Write-Host @PSBoundParameters
    }
}

function Add-ToolkitCaptureRecord {
    param(
        [Parameter(Mandatory = $true)]
        [System.Collections.IDictionary]$BoundParameters
    )
    $text = ''
    if ($BoundParameters.Contains('Object') -and $null -ne $BoundParameters['Object']) {
        $obj = $BoundParameters['Object']
        if (($obj -is [System.Collections.IEnumerable]) -and -not ($obj -is [string])) {
            $sep = ' '
            if ($BoundParameters.Contains('Separator') -and $null -ne $BoundParameters['Separator']) {
                $sep = [string]$BoundParameters['Separator']
            }
            $parts = New-Object System.Collections.Generic.List[string]
            foreach ($item in $obj) { $parts.Add([string]$item) }
            $text = ($parts.ToArray() -join $sep)
        } else {
            $text = [string]$obj
        }
    }
    $noNl = $false
    if ($BoundParameters.Contains('NoNewline')) { $noNl = [bool]$BoundParameters['NoNewline'] }
    $fg = ''
    if ($BoundParameters.Contains('ForegroundColor')) { $fg = [string]$BoundParameters['ForegroundColor'] }
    $bg = ''
    if ($BoundParameters.Contains('BackgroundColor')) { $bg = [string]$BoundParameters['BackgroundColor'] }

    if ($script:ToolkitCaptureBuffer.Count -ge $script:ToolkitCaptureMax) {
        $script:ToolkitCaptureBuffer.RemoveAt(0)
        $script:ToolkitCaptureDropped++
    }
    $script:ToolkitCaptureBuffer.Add([PSCustomObject]@{
        Text      = $text
        NoNewline = $noNl
        Fg        = $fg
        Bg        = $bg
    })

    if ($script:ToolkitReplayFileOk) {
        try {
            $line = $text
            if (-not $noNl) { $line = $line + [Environment]::NewLine }
            [System.IO.File]::AppendAllText($env:TOOLKIT_REPLAY_FILE, $line, (New-Object System.Text.UTF8Encoding($false)))
        } catch {
            $script:ToolkitReplayFileOk = $false
        }
    }
}

function Enter-ToolkitAltBuffer {
    if ($script:ToolkitAltBufferActive) { return $true }
    try {
        $esc = [char]27
        [Console]::Write(($esc + '[?1049h' + $esc + '[2J' + $esc + '[H'))
    } catch {
        return $false
    }
    $script:ToolkitAltBufferActive = $true
    $script:ToolkitCaptureBuffer.Clear()
    $script:ToolkitCaptureDropped = 0
    $script:ToolkitReplayFileOk = $false
    if (-not [string]::IsNullOrWhiteSpace($env:TOOLKIT_REPLAY_FILE)) {
        try {
            [System.IO.File]::WriteAllText($env:TOOLKIT_REPLAY_FILE, '', (New-Object System.Text.UTF8Encoding($false)))
            $script:ToolkitReplayFileOk = $true
        } catch {
            $script:ToolkitReplayFileOk = $false
        }
    }
    $script:ToolkitCaptureEnabled = $true
    return $true
}

function Invoke-ToolkitCaptureReplay {
    $count = $script:ToolkitCaptureBuffer.Count
    if ($count -eq 0) { return }
    $rule = '----------------------------------------------------------------------------'
    Microsoft.PowerShell.Utility\Write-Host ''
    Microsoft.PowerShell.Utility\Write-Host $rule -ForegroundColor DarkGray
    Microsoft.PowerShell.Utility\Write-Host ' SESSION OUTPUT (scrollback restored - scroll up, select and copy as needed)' -ForegroundColor DarkGray
    if ($script:ToolkitCaptureDropped -gt 0) {
        Microsoft.PowerShell.Utility\Write-Host (' Note: the first ' + $script:ToolkitCaptureDropped + ' line(s) were dropped from this replay; see the log file for the full text.') -ForegroundColor DarkGray
    }
    Microsoft.PowerShell.Utility\Write-Host $rule -ForegroundColor DarkGray
    foreach ($rec in $script:ToolkitCaptureBuffer) {
        $p = @{ Object = $rec.Text }
        if ($rec.NoNewline) { $p['NoNewline'] = $true }
        if (-not [string]::IsNullOrEmpty($rec.Fg)) { $p['ForegroundColor'] = $rec.Fg }
        if (-not [string]::IsNullOrEmpty($rec.Bg)) { $p['BackgroundColor'] = $rec.Bg }
        try {
            Microsoft.PowerShell.Utility\Write-Host @p
        } catch {
            try { [Console]::WriteLine($rec.Text) } catch {}
        }
    }
    Microsoft.PowerShell.Utility\Write-Host ''
    Microsoft.PowerShell.Utility\Write-Host $rule -ForegroundColor DarkGray
    Microsoft.PowerShell.Utility\Write-Host ' END OF SESSION OUTPUT' -ForegroundColor DarkGray
    Microsoft.PowerShell.Utility\Write-Host $rule -ForegroundColor DarkGray
}

function Exit-ToolkitAltBuffer {
    param(
        [Parameter(Mandatory = $false)]
        [switch]$NoReplay
    )
    if (-not $script:ToolkitAltBufferActive) { return }
    $script:ToolkitCaptureEnabled = $false
    try { [Console]::Write(([char]27 + '[?1049l')) } catch {}
    $script:ToolkitAltBufferActive = $false
    if (-not $NoReplay) {
        try { Invoke-ToolkitCaptureReplay } catch {}
    }
    $script:ToolkitCaptureBuffer.Clear()
    if (-not [string]::IsNullOrWhiteSpace($env:TOOLKIT_REPLAY_FILE)) {
        try {
            if (Test-Path -LiteralPath $env:TOOLKIT_REPLAY_FILE) {
                Remove-Item -LiteralPath $env:TOOLKIT_REPLAY_FILE -Force -ErrorAction SilentlyContinue
            }
        } catch {}
    }
    $script:ToolkitReplayFileOk = $false
}

function Wait-ToolkitExitKey {
    param(
        [Parameter(Mandatory = $false)]
        [string]$PausedFlagPath = '',
        [Parameter(Mandatory = $false)]
        [string]$Message = 'Press ENTER or ESC to close this window...'
    )
    $prevCtrlC = $false
    $ctrlCSet = $false
    try {
        Microsoft.PowerShell.Utility\Write-Host ''
        Microsoft.PowerShell.Utility\Write-Host '============================================================================' -ForegroundColor DarkGray
        Microsoft.PowerShell.Utility\Write-Host 'Tip: select text with the mouse and press Ctrl+C or ENTER to copy it.' -ForegroundColor DarkGray
        Microsoft.PowerShell.Utility\Write-Host $Message -ForegroundColor White -NoNewline
        try {
            $prevCtrlC = [Console]::TreatControlCAsInput
            [Console]::TreatControlCAsInput = $true
            $ctrlCSet = $true
        } catch {}
        Start-Sleep -Milliseconds 250
        while ([Console]::KeyAvailable) { [void][Console]::ReadKey($true) }
        while ($true) {
            $k = [Console]::ReadKey($true)
            if ($k.Key -eq [ConsoleKey]::Enter -or $k.Key -eq [ConsoleKey]::Escape) { break }
        }
        Microsoft.PowerShell.Utility\Write-Host ''
    } catch {
        try { [void](Read-Host '') } catch {}
    } finally {
        if ($ctrlCSet) {
            try { [Console]::TreatControlCAsInput = $prevCtrlC } catch {}
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($PausedFlagPath)) {
        try { [System.IO.File]::WriteAllText($PausedFlagPath, '1', [System.Text.Encoding]::ASCII) } catch {}
    }
}
# <<< COMPONENT Toolkit-ScrollbackReplay

# >>> COMPONENT Toolkit-SecureBootStatus (verbatim copy of LukeNolet/Powershell-sub-components-/components/secureboot/Toolkit-SecureBootStatus - do not edit here)
# ============================================================================
# Component : Toolkit-SecureBootStatus
# Version   : 1.0.1
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: nothing (read-only registry access)
# Purpose   : One shared, read-only interpretation of the Windows UEFI CA 2023
#             (Secure Boot certificate) servicing state, so every tool reports
#             the same verdict. Matches the logic of
#             Windows11-SecureBoot2023-Audit-Enroll v3.1.0 (Check-SecureBoot2023):
#               UEFICA2023Status  Updated                -> OK
#                                 InProgress / PendingReboot -> Staged (info)
#                                 NotStarted / not set   -> NotStarted (info:
#                                                           Windows services it
#                                                           automatically)
#               WindowsUEFICA2023Capable 0 / 1 / 2       -> informational
#               UEFICA2023Error   non-zero               -> Attention
#               UEFICA2023Status  Failed                 -> Attention (1.0.1)
#               UEFISecureBootEnabled 0                  -> Attention
#             Only a disabled Secure Boot or a recorded servicing error is
#             "needs attention". A PC that simply has not received the 2023
#             certificates yet is NOT a fault (earlier Event Viewer builds
#             flagged it, which produced false "ATTENTION NEEDED" banners).
# ============================================================================
Set-StrictMode -Version 2.0

function Get-ToolkitSecureBootState {
    $result = [ordered]@{
        Enabled        = 'Unknown'
        Status         = ''
        Capable        = ''
        ErrorCode      = ''
        ErrorEvent     = ''
        Verdict        = 'Unknown'
        NeedsAttention = $false
        Summary        = ''
        ReadError      = ''
    }
    try {
        $statePath = 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State'
        if (Test-Path -LiteralPath $statePath) {
            $st = Get-ItemProperty -LiteralPath $statePath -ErrorAction Stop
            $p = $st.PSObject.Properties['UEFISecureBootEnabled']
            if ($null -ne $p -and $null -ne $p.Value) { $result.Enabled = [string]$p.Value }
        } else {
            $result.Enabled = 'NotSupported'
        }
        $svcPath = 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\Servicing'
        if (Test-Path -LiteralPath $svcPath) {
            $sv = Get-ItemProperty -LiteralPath $svcPath -ErrorAction Stop
            foreach ($pair in @(@('Status', 'UEFICA2023Status'), @('Capable', 'WindowsUEFICA2023Capable'), @('ErrorCode', 'UEFICA2023Error'), @('ErrorEvent', 'UEFICA2023ErrorEvent'))) {
                $p = $sv.PSObject.Properties[$pair[1]]
                if ($null -ne $p -and $null -ne $p.Value) { $result[$pair[0]] = [string]$p.Value }
            }
        }
    } catch {
        $result.ReadError = $_.Exception.Message
    }

    $errInt = [int64]0
    $hasErr = $false
    if (-not [string]::IsNullOrWhiteSpace($result.ErrorCode)) {
        if ([int64]::TryParse($result.ErrorCode, [ref]$errInt)) { $hasErr = ($errInt -ne 0) } else { $hasErr = $true }
    }

    if ($result.Enabled -eq '0') {
        $result.Verdict = 'SecureBootDisabled'
        $result.NeedsAttention = $true
        $result.Summary = 'Secure Boot is disabled in firmware.'
    } elseif ($hasErr -or $result.Status -eq 'Failed') {
        $result.Verdict = 'ServicingError'
        $result.NeedsAttention = $true
        if ($hasErr) {
            $result.Summary = 'Secure Boot 2023 certificate servicing recorded error ' + $result.ErrorCode + $(if ($result.ErrorEvent) { ' (event ' + $result.ErrorEvent + ')' } else { '' }) + '.'
        } else {
            $result.Summary = 'Secure Boot 2023 certificate servicing reported status Failed' + $(if ($result.ErrorEvent) { ' (event ' + $result.ErrorEvent + ')' } else { '' }) + '.'
        }
    } elseif ($result.Status -eq 'Updated') {
        $result.Verdict = 'Updated'
        $result.Summary = 'Windows UEFI CA 2023 certificates are applied.'
    } elseif ($result.Status -eq 'InProgress' -or $result.Status -eq 'PendingReboot') {
        $result.Verdict = 'Staged'
        $result.Summary = 'Secure Boot 2023 certificate update is staged (' + $result.Status + '); it completes over the next reboot(s).'
    } elseif ($result.Enabled -eq 'NotSupported') {
        $result.Verdict = 'NotSupported'
        $result.Summary = 'Secure Boot state key not present (legacy BIOS or unsupported VM).'
    } else {
        $result.Verdict = 'NotStarted'
        $result.Summary = 'Secure Boot 2023 certificate update has not started yet; Windows Update services it automatically.'
    }
    return [PSCustomObject]$result
}
# <<< COMPONENT Toolkit-SecureBootStatus

# ============================================================================
# MODULE 1: SESSION-ONLY WIN32 GUARDS, ALTERNATE BUFFER & TERMINAL PROGRESS
# ============================================================================
$script:Win32Loaded = $false
$script:HasConsoleMode = $false
$script:ConsoleInputHandle = [IntPtr]::Zero
$script:OriginalConsoleMode = [uint32]0
$script:HasOutputConsoleMode = $false
$script:ConsoleOutputHandle = [IntPtr]::Zero
$script:OriginalOutputConsoleMode = [uint32]0
$script:SleepGuardActive = $false
$script:AltBufferActive = $false
$script:IsWindowsTerminal = (-not [string]::IsNullOrEmpty($env:WT_SESSION))
$script:DetailLevel = 2
$script:CurrentAllTime = $false

function Initialize-Win32Interop {
    if ($script:Win32Loaded) { return }
    $typeName = 'Win32ConsoleGuard'
    if ($null -ne ($typeName -as [type])) {
        $script:Win32Loaded = $true
        return
    }
    $csCode = @'
using System;
using System.Runtime.InteropServices;

public static class Win32ConsoleGuard {
    public const int STD_INPUT_HANDLE = -10;
    public const int STD_OUTPUT_HANDLE = -11;
    public const uint ENABLE_VIRTUAL_TERMINAL_PROCESSING = 0x0004;
    public const uint ENABLE_QUICK_EDIT_MODE = 0x0040;
    public const uint ENABLE_EXTENDED_FLAGS = 0x0080;
    public const uint ES_CONTINUOUS = 0x80000000;
    public const uint ES_SYSTEM_REQUIRED = 0x00000001;

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern uint SetThreadExecutionState(uint esFlags);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern IntPtr GetStdHandle(int nStdHandle);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool GetConsoleMode(IntPtr hConsoleHandle, out uint lpMode);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool SetConsoleMode(IntPtr hConsoleHandle, uint dwMode);
}
'@
    try {
        Add-Type -TypeDefinition $csCode -Language CSharp -ErrorAction Stop
        $script:Win32Loaded = $true
    } catch {
        $script:Win32Loaded = $false
    }
}

function Set-TerminalProgress {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateRange(0, 4)]
        [int]$State,
        [Parameter(Mandatory = $false)]
        [ValidateRange(0, 100)]
        [int]$Percent = 0
    )
    if (-not $script:IsWindowsTerminal) { return }
    try {
        $esc = [char]27
        $bel = [char]7
        [Console]::Write(("{0}]9;4;{1};{2}{3}" -f $esc, $State, $Percent, $bel))
    } catch {
        # Ignore console stream errors in non-interactive hosts
    }
}

function Enter-SessionGuards {
    Initialize-Win32Interop
    $invalidHandle = New-Object System.IntPtr(-1)

    # 1. Idle sleep guard + console QuickEdit/VT mode guards (session-only, restored in Exit-SessionGuards)
    $vtOutputReady = $script:IsWindowsTerminal
    if ($script:Win32Loaded) {
        try {
            $flags = [uint32]([Win32ConsoleGuard]::ES_CONTINUOUS -bor [Win32ConsoleGuard]::ES_SYSTEM_REQUIRED)
            $script:SleepGuardActive = ([Win32ConsoleGuard]::SetThreadExecutionState($flags) -ne 0)
        } catch {
            $script:SleepGuardActive = $false
        }

        try {
            $hIn = [Win32ConsoleGuard]::GetStdHandle([Win32ConsoleGuard]::STD_INPUT_HANDLE)
            $mode = [uint32]0
            $validIn = ($hIn -ne [IntPtr]::Zero -and $hIn -ne $invalidHandle -and [Win32ConsoleGuard]::GetConsoleMode($hIn, [ref]$mode))
            if ($validIn) {
                $script:ConsoleInputHandle = $hIn
                $script:OriginalConsoleMode = $mode
                $clearQuickEditMask = [uint32]([uint32]::MaxValue -bxor [Win32ConsoleGuard]::ENABLE_QUICK_EDIT_MODE)
                $newMode = [uint32](([uint32]$mode -band $clearQuickEditMask) -bor [Win32ConsoleGuard]::ENABLE_EXTENDED_FLAGS)
                $script:HasConsoleMode = [Win32ConsoleGuard]::SetConsoleMode($hIn, $newMode)
            }
        } catch {
            $script:HasConsoleMode = $false
        }
    }

    # Enable VT processing on conhost.exe so CSI ?1049h works without printing raw escape codes
    if ($script:Win32Loaded -and (-not $vtOutputReady)) {
        try {
            $hOut = [Win32ConsoleGuard]::GetStdHandle([Win32ConsoleGuard]::STD_OUTPUT_HANDLE)
            $outMode = [uint32]0
            $validOut = ($hOut -ne [IntPtr]::Zero -and $hOut -ne $invalidHandle -and [Win32ConsoleGuard]::GetConsoleMode($hOut, [ref]$outMode))
            $vtBit = [Win32ConsoleGuard]::ENABLE_VIRTUAL_TERMINAL_PROCESSING
            if ($validOut -and (([uint32]$outMode -band $vtBit) -ne 0)) {
                $vtOutputReady = $true
            } elseif ($validOut -and [Win32ConsoleGuard]::SetConsoleMode($hOut, [uint32]([uint32]$outMode -bor $vtBit))) {
                $script:ConsoleOutputHandle = $hOut
                $script:OriginalOutputConsoleMode = $outMode
                $script:HasOutputConsoleMode = $true
                $vtOutputReady = $true
            }
        } catch {
            $script:HasOutputConsoleMode = $false
        }
    }

    # 2. Universal No-Scroll default (VT alternate screen buffer) when interactive & VT-capable; /AllowScroll opts out
    $interactiveOut = ($env:EVD_NONINTERACTIVE -ne '1') -and [Environment]::UserInteractive -and (-not [Console]::IsOutputRedirected)
    $wantNoScroll = ($env:EVD_ALLOW_SCROLL -ne '1') -and ($interactiveOut -and $vtOutputReady)
    if ($wantNoScroll) {
        # Shared component (Toolkit-ScrollbackReplay): enters the alternate buffer and starts capturing
        # Write-Host output so it can be replayed into the normal scrollback at exit
        $script:AltBufferActive = [bool](Enter-ToolkitAltBuffer)
    }

    $qe = $(if ($script:HasConsoleMode) { 'OFF' } else { 'Default' })
    $sl = $(if ($script:SleepGuardActive) { 'ON' } else { 'OFF' })
    $ns = $(if ($script:AltBufferActive) { 'ON (scrollback restored at exit; /AllowScroll to disable)' } else { 'OFF' })
    $wt = $(if ($script:IsWindowsTerminal) { 'Windows Terminal' } else { 'Console Host' })
    Write-Host ("[SHIELD] Guards: Host=$wt | QuickEdit=$qe | SleepGuard=$sl | NoScroll=$ns") -ForegroundColor DarkCyan
}

function Exit-SessionGuards {
    # Restore order matters:
    #   1. QuickEdit (input mode) first, so the replayed text can be selected with the mouse right away.
    #   2. Leave the alternate buffer and replay the captured session output into the normal scrollback.
    #      This must happen BEFORE the output mode is restored, because on conhost.exe the ESC[?1049l
    #      sequence only works while ENABLE_VIRTUAL_TERMINAL_PROCESSING is still on.
    #   3. Output console mode, then the idle sleep guard.
    Set-TerminalProgress -State 0 -Percent 0
    if ($script:Win32Loaded -and $script:HasConsoleMode) {
        try {
            $restoreMode = [uint32]([uint32]$script:OriginalConsoleMode -bor [Win32ConsoleGuard]::ENABLE_EXTENDED_FLAGS)
            [void][Win32ConsoleGuard]::SetConsoleMode($script:ConsoleInputHandle, $restoreMode)
        } catch {}
        $script:HasConsoleMode = $false
    }

    if ($script:AltBufferActive) {
        try { Exit-ToolkitAltBuffer } catch { try { [Console]::Write(([char]27 + '[?1049l')) } catch {} }
        $script:AltBufferActive = $false
    }
    if (-not $script:Win32Loaded) { return }

    if ($script:HasOutputConsoleMode) {
        try { [void][Win32ConsoleGuard]::SetConsoleMode($script:ConsoleOutputHandle, $script:OriginalOutputConsoleMode) } catch {}
        $script:HasOutputConsoleMode = $false
    }

    if ($script:SleepGuardActive) {
        try { [void][Win32ConsoleGuard]::SetThreadExecutionState([Win32ConsoleGuard]::ES_CONTINUOUS) } catch {}
        $script:SleepGuardActive = $false
    }
}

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

# ============================================================================
# MODULE 3: EVENT RATING, NOISE FILTERING & SAFE GET-WINEVENT HELPERS
# ============================================================================
$script:CommonErrorTranslations = @{
    '41'         = 'Kernel-Power 41: System rebooted without clean shutdown (power loss, crash, or hard power button).'
    '6008'       = 'EventLog 6008: Previous system shutdown was unexpected.'
    '1001'       = 'BugCheck / WER 1001: Windows Error Reporting or BugCheck crash event recorded.'
    '1000'       = 'Application Error 1000: Application process crashed with an unhandled exception.'
    '1002'       = 'Application Hang 1002: Application stopped responding to Windows UI/message loop.'
    '7'          = 'Disk ID 7: Bad block detected on storage device.'
    '11'         = 'Disk / Controller ID 11: Driver detected a storage controller error.'
    '51'         = 'Disk / NTFS ID 51: Paging/I/O operation error or retry on storage device.'
    '129'        = 'Storage Controller ID 129: Reset to device was issued (NVMe/SATA/RAID timeout or stall).'
    '153'        = 'Disk ID 153: The IO operation at logical block address was retried.'
    '18'         = 'WHEA-Logger 18: Fatal hardware error reported by processor core (Machine Check Exception).'
    '19'         = 'WHEA-Logger 19: Corrected hardware error (CPU cache/bus/memory ECC).'
    '7000'       = 'Service Control Manager 7000: A Windows service failed to start.'
    '7031'       = 'Service Control Manager 7031: A Windows service terminated unexpectedly.'
    '0x80070005' = '0x80070005 (E_ACCESSDENIED): Access denied to file, registry key, or servicing resource.'
    '0x80070002' = '0x80070002 (ERROR_FILE_NOT_FOUND): Required file or payload path was not found.'
    '0x800F081F' = '0x800F081F (CBS_E_SOURCE_MISSING): Repair source files could not be found.'
    '0x800F0831' = '0x800F0831 (CBS_E_STORE_CORRUPTION): Component store manifest/package corruption detected.'
    '0x800F0906' = '0x800F0906 (CBS_E_DOWNLOAD_FAILURE): Failed to download repair files from Windows Update.'
    '0x800F0915' = '0x800F0915 (CBS_E_REPAIR_FAILED): DISM could not repair component store corruption.'
    '0x800F0954' = '0x800F0954 (WSUS_REPAIR_SOURCE_BLOCKED): WSUS policy blocked direct repair payload retrieval.'
}

# Provider regex each numeric Event ID translation applies to (IDs repeat across providers)
$script:ErrorTranslationProviders = @{
    '41'   = '(?i)Kernel-Power'
    '6008' = '(?i)^EventLog$'
    '1001' = '(?i)WER-SystemErrorReporting|BugCheck|Windows Error Reporting'
    '1000' = '(?i)^Application Error$'
    '1002' = '(?i)^Application Hang$'
    '7'    = '(?i)^(disk|stornvme|storahci|storvsc)$'
    '11'   = '(?i)^(disk|stornvme|storahci|storvsc|iaStor\w*)$'
    '51'   = '(?i)^(disk|ntfs|Microsoft-Windows-Ntfs)$'
    '129'  = '(?i)^(disk|stornvme|storahci|storvsc|iaStor\w*)$'
    '153'  = '(?i)^(disk|stornvme|storahci|storvsc)$'
    '18'   = '(?i)WHEA-Logger'
    '19'   = '(?i)WHEA-Logger'
    '7000' = '(?i)^Service Control Manager$'
    '7031' = '(?i)^Service Control Manager$'
}

function Get-EventImportanceRating {
    param(
        [string]$ProviderName = '',
        [string]$LogName = '',
        [int]$EventId = 0,
        [int]$Level = 4,
        [string]$Message = ''
    )
    $prov = [string]$ProviderName
    $msg = [string]$Message
    $isBugCheck1001 = ($EventId -eq 1001 -and ($LogName -eq 'System' -or $prov -match '(?i)WER-SystemErrorReporting|BugCheck'))
    # Event IDs are only unique per provider, so each CRITICAL ID is matched together with its provider
    $isCriticalId = (
        ($EventId -eq 41 -and $prov -match '(?i)Kernel-Power') -or
        ($EventId -eq 6008 -and $prov -match '(?i)^EventLog$') -or
        ($EventId -eq 18 -and $prov -match '(?i)WHEA-Logger') -or
        ($EventId -in @(7, 51, 129, 153) -and $prov -match '(?i)^(disk|stornvme|storahci|storvsc|iaStor\w*|nvme\w*)$') -or
        ($EventId -in @(55, 98) -and $prov -match '(?i)Ntfs') -or
        ($EventId -eq 1102 -and $prov -match '(?i)Eventlog') -or
        ($EventId -eq 1801 -and $prov -match '(?i)TPM-WMI')
    )

    if ($isCriticalId -or $isBugCheck1001 -or ($Level -eq 1) -or
        ($prov -match '(?i)WER-SystemErrorReporting|BugCheck|BitLocker') -or
        ($msg -match '(?i)bugcheck|machine check|unrecoverable|bad block|reset to device')) {
        return [PSCustomObject]@{ Score = 5; Tier = 'CRITICAL'; PriorityTag = '[CRITICAL-P0]'; Label = '5/5 [CRITICAL-P0]' }
    }
    if ($EventId -in @(11, 17, 19, 20, 47, 1000, 1001, 1002, 104, 1795, 1796, 4101, 4625, 4719, 4740, 7000, 7001, 7023, 7031, 7034, 1116, 1117, 24620) -or
        ($prov -match '(?i)Kernel-PnP|Display|nvlddmkm|amdkmdag|igfx|Netwtw|DriverFrameworks|WHEA-Logger')) {
        return [PSCustomObject]@{ Score = 4; Tier = 'HIGH'; PriorityTag = '[HIGH-P1]'; Label = '4/5 [HIGH-P1]' }
    }
    if ($EventId -in @(1074, 1808) -or ($Level -in @(2, 3))) {
        return [PSCustomObject]@{ Score = 3; Tier = 'MEDIUM'; PriorityTag = '[MEDIUM-P2]'; Label = '3/5 [MEDIUM-P2]' }
    }
    return [PSCustomObject]@{ Score = 2; Tier = 'LOW'; PriorityTag = '[LOW-P3]'; Label = '2/5 [LOW-P3]' }
}

function Test-IsBenignEventNoise {
    param(
        [string]$ProviderName = '',
        [string]$LogName = '',
        [int]$EventId = 0,
        [int]$Level = 4,
        [string]$Message = ''
    )
    $prov = [string]$ProviderName
    $msg = [string]$Message
    if ($prov -eq 'Microsoft-Windows-DistributedCOM' -and $EventId -eq 10016 -and $Level -ge 2) { return $true }
    if ($msg -match '(?i)application-specific permission settings do not grant Local Activation') { return $true }
    if ($prov -eq 'Microsoft-Windows-DeviceSetupManager' -and $EventId -in @(131, 200, 201, 202) -and $Level -ge 3) { return $true }
    # Only Check 6 calls this filter, and Check 6 queries Levels 1-2 only, so Information-level (Level 4)
    # rules could never match and were removed. The SPP rule below still matches its known benign IDs.
    if ($prov -eq 'Microsoft-Windows-Security-SPP' -and ($Level -ge 3 -or $EventId -in @(16384, 16394))) { return $true }
    if ($prov -eq 'Microsoft-Windows-Time-Service' -and $EventId -in @(129, 134) -and $Level -ge 3) { return $true }
    return $false
}

function Show-TerminalOnlyErrorTranslations {
    param(
        [Parameter(Mandatory = $false)]
        [object[]]$Events = @()
    )
    if ((Get-ItemCount $Events) -eq 0) { return }
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($ev in @($Events)) {
        if ($null -eq $ev) { continue }
        $eid = ([string](Get-SafeProperty -InputObject $ev -PropertyName 'EventId' -DefaultValue '')).Trim()
        $msg = [string](Get-SafeProperty -InputObject $ev -PropertyName 'Message' -DefaultValue '')
        $evProv = [string](Get-SafeProperty -InputObject $ev -PropertyName 'ProviderName' -DefaultValue '')
        # Only translate an ID when the event comes from the provider the translation describes
        $provOk = $true
        if ($script:ErrorTranslationProviders.ContainsKey($eid)) {
            $provOk = ($evProv -match $script:ErrorTranslationProviders[$eid])
        }
        if (-not [string]::IsNullOrEmpty($eid) -and $provOk -and $script:CommonErrorTranslations.ContainsKey($eid)) {
            $val = $script:CommonErrorTranslations[$eid]
            if ($seen.Add($val)) { $lines.Add($val) }
        }
        foreach ($m in @([regex]::Matches($msg, '(?i)0x[0-9a-f]{8}'))) {
            $hx = '0x' + $m.Value.Substring(2).ToUpperInvariant()
            if (-not $script:CommonErrorTranslations.ContainsKey($hx)) { continue }
            $val = $script:CommonErrorTranslations[$hx]
            if ($seen.Add($val)) { $lines.Add($val) }
        }
    }
    if ((Get-ItemCount $lines) -eq 0) { return }
    Write-Host '[INFO] Terminal-Only Error Reference (not added to raw CSV):' -ForegroundColor DarkCyan
    foreach ($ln in $lines) {
        Write-Host ('  -> ' + $ln) -ForegroundColor Cyan
    }
    Write-Host ''
}

function Get-LogProviderLookup {
    param(
        [Parameter(Mandatory = $true)]
        [string]$LogName
    )
    $set = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    try {
        $logCfg = Get-WinEvent -ListLog $LogName -ErrorAction Stop
        $provNames = @(Get-SafeProperty -InputObject $logCfg -PropertyName 'ProviderNames' -DefaultValue @())
        foreach ($name in $provNames) {
            if (-not [string]::IsNullOrEmpty([string]$name)) { [void]$set.Add([string]$name) }
        }
    } catch {}
    return $set
}

function Select-RegisteredProviders {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$CandidateNames,
        [Parameter(Mandatory = $true)]
        [System.Collections.Generic.HashSet[string]]$ProviderLookup
    )
    $matched = New-Object System.Collections.Generic.List[string]
    foreach ($name in $CandidateNames) {
        if ($ProviderLookup.Count -eq 0 -or $ProviderLookup.Contains($name)) {
            $matched.Add($name)
        }
    }
    return @($matched.ToArray())
}

function Write-ProviderSkip {
    param(
        [Parameter(Mandatory = $true)]
        [string]$What,
        [Parameter(Mandatory = $true)]
        [string]$LogName,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]]$Notes
    )
    # A check whose event provider is not registered was not run, so it must never print [PASS]
    Write-Host ('[SKIP] ' + $What + ': provider not registered in the ' + $LogName + ' log on this host (check not run).') -ForegroundColor DarkGray
    if ($null -ne $Notes) { $Notes.Add($What + ' check skipped: provider not registered in the ' + $LogName + ' log.') }
}

function Invoke-SafeWinEventQuery {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$FilterHashtable,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]]$Notes
    )
    $effectiveFilter = @{}
    foreach ($k in $FilterHashtable.Keys) {
        if ($script:CurrentAllTime -and $k -eq 'StartTime') { continue }
        $effectiveFilter[$k] = $FilterHashtable[$k]
    }
    try {
        return @(Get-WinEvent -FilterHashtable $effectiveFilter -ErrorAction Stop)
    } catch {
        $fqid = [string]$_.FullyQualifiedErrorId
        $msg = [string]$_.Exception.Message
    }

    if ($fqid -like '*NoMatchingEventsFound*' -or $msg -like '*No events were found*') {
        return @()
    }

    $isOverlapErr = ($fqid -like '*LogsAndProvidersDontOverlap*' -or $msg -like '*do not write events*')
    [object[]]$provList = $(if ($effectiveFilter.ContainsKey('ProviderName')) { @($effectiveFilter['ProviderName']) } else { @() })
    if (-not $isOverlapErr -or (Get-ItemCount $provList) -le 1) {
        if ($null -ne $Notes) {
            $logLabel = $(if ($effectiveFilter.ContainsKey('LogName')) { [string]$effectiveFilter['LogName'] } else { 'Unknown' })
            $Notes.Add("Get-WinEvent query note ($logLabel): $msg")
        }
        return @()
    }

    $merged = New-Object System.Collections.Generic.List[object]
    foreach ($singleProv in $provList) {
        $subFilter = $effectiveFilter.Clone()
        $subFilter['ProviderName'] = [string]$singleProv
        try {
            foreach ($ev in @(Get-WinEvent -FilterHashtable $subFilter -ErrorAction Stop)) { $merged.Add($ev) }
        } catch {}
    }
    return @($merged.ToArray())
}

function Get-SafeEventTimestamp {
    param($EventRecord)
    $tc = Get-SafeProperty -InputObject $EventRecord -PropertyName 'TimeCreated' -DefaultValue $null
    if ($null -eq $tc) { return 'Unknown' }
    try {
        return ([datetime]$tc).ToString('yyyy-MM-dd HH:mm:ss')
    } catch {
        return [string]$tc
    }
}

function Get-SafeEventId {
    param($EventRecord)
    $idVal = Get-SafeProperty -InputObject $EventRecord -PropertyName 'Id' -DefaultValue $null
    if ($null -ne $idVal) {
        $parsedId = 0
        if ([int]::TryParse([string]$idVal, [ref]$parsedId)) { return $parsedId }
    }
    $legacyId = Get-SafeProperty -InputObject $EventRecord -PropertyName 'EventIdentifier' -DefaultValue 0
    $parsedLegacy = 0
    if ([int]::TryParse([string]$legacyId, [ref]$parsedLegacy)) { return $parsedLegacy }
    return 0
}

function Get-SafeProviderName {
    param($EventRecord)
    $pn = [string](Get-SafeProperty -InputObject $EventRecord -PropertyName 'ProviderName' -DefaultValue '')
    if (-not [string]::IsNullOrWhiteSpace($pn)) { return $pn }
    return [string](Get-SafeProperty -InputObject $EventRecord -PropertyName 'Source' -DefaultValue 'UnknownProvider')
}

function Format-EventMessage {
    param(
        $EventRecord,
        [int]$MaxLength = 0
    )
    $raw = Get-SafeProperty -InputObject $EventRecord -PropertyName 'Message' -DefaultValue $null
    $text = ''
    if (-not [string]::IsNullOrWhiteSpace([string]$raw)) {
        $text = ([string]$raw -replace '\r?\n', ' ' -replace '\s{2,}', ' ').Trim()
    } else {
        $props = @(Get-SafeProperty -InputObject $EventRecord -PropertyName 'Properties' -DefaultValue @())
        $vals = New-Object System.Collections.Generic.List[string]
        foreach ($pr in $props) {
            $v = Get-SafeProperty -InputObject $pr -PropertyName 'Value' -DefaultValue $null
            if ($null -ne $v -and -not [string]::IsNullOrWhiteSpace([string]$v)) {
                $vals.Add(([string]$v -replace '\r?\n', ' ').Trim())
            }
        }
        if ((Get-ItemCount $vals) -gt 0) {
            $text = '[RawProperties] ' + ($vals -join ' | ')
        } else {
            $text = '(Event description unavailable on this host)'
        }
    }
    if ($MaxLength -gt 3 -and $text.Length -gt $MaxLength) {
        return ($text.Substring(0, $MaxLength - 3) + '...')
    }
    return $text
}

function Add-TriagedEvent {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[object]]$TargetList,
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.HashSet[string]]$DedupKeys,
        [Parameter(Mandatory = $true)]
        [string]$Category,
        [Parameter(Mandatory = $true)]
        $EventRecord
    )
    if ($null -eq $EventRecord) { return }
    $logName = [string](Get-SafeProperty -InputObject $EventRecord -PropertyName 'LogName' -DefaultValue '')
    $recId = [string](Get-SafeProperty -InputObject $EventRecord -PropertyName 'RecordId' -DefaultValue '')
    # Deduplicate by LogName|RecordId across categories so general Check 6 never duplicates Check 2-5 rows
    $key = "$logName|$recId"
    if (-not [string]::IsNullOrEmpty($recId) -and (-not $DedupKeys.Add($key))) {
        return
    }
    # Derive the level name from the numeric Level (LevelDisplayName is localized, so on non-English
    # Windows it never matched the English Critical/Error/Warning names used by the report tallies)
    $levelDisplay = ''
    $levelNumRaw = Get-SafeProperty -InputObject $EventRecord -PropertyName 'Level' -DefaultValue 4
    $lvlNum = 4
    try { $lvlNum = [int](@($levelNumRaw) | Select-Object -Last 1) } catch { $lvlNum = 4 }
    if ([string]::IsNullOrEmpty($levelDisplay)) {
        switch ($lvlNum) {
            1 { $levelDisplay = 'Critical' }
            2 { $levelDisplay = 'Error' }
            3 { $levelDisplay = 'Warning' }
            4 { $levelDisplay = 'Information' }
            default { $levelDisplay = "Level $lvlNum" }
        }
    }
    $evIdVal = Get-SafeEventId -EventRecord $EventRecord
    $provNameVal = Get-SafeProviderName -EventRecord $EventRecord
    $msgVal = Format-EventMessage -EventRecord $EventRecord -MaxLength 0
    $imp = Get-EventImportanceRating -ProviderName $provNameVal -LogName $logName -EventId $evIdVal -Level $lvlNum -Message $msgVal

    $TargetList.Add([PSCustomObject]@{
        Category         = $Category
        ImportanceRating = $imp.Label
        ImportanceScore  = $imp.Score
        ImportanceTier   = $imp.Tier
        TimeCreated      = (Get-SafeEventTimestamp -EventRecord $EventRecord)
        LogName          = $logName
        EventId          = $evIdVal
        ProviderName     = $provNameVal
        Level            = $levelDisplay
        RecordId         = $recId
        Message          = $msgVal
    })
}

function Save-TriageCsv {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[object]]$Events,
        [Parameter(Mandatory = $true)]
        [string]$Path
    )
    if ((Get-ItemCount $Events) -gt 0) {
        $Events | Export-Csv -LiteralPath $Path -NoTypeInformation -Encoding UTF8
    } else {
        $header = '"Category","ImportanceRating","ImportanceScore","ImportanceTier","TimeCreated","LogName","EventId","ProviderName","Level","RecordId","Message"'
        [System.IO.File]::WriteAllText($Path, ($header + [Environment]::NewLine), [System.Text.Encoding]::UTF8)
    }
}

# ============================================================================
# MODULE 4: SIX-STAGE EVENT VIEWER TRIAGE ENGINE (COMPAT <=24H2 / WIN10 / SERVER)
# ============================================================================
function Invoke-EventTriagePipeline {
    param(
        [Parameter(Mandatory = $true)]
        [datetime]$Since,
        [Parameter(Mandatory = $true)]
        [int]$LookbackHours,
        [Parameter(Mandatory = $true)]
        $HostInfo,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]]$Notes
    )
    $exportedEvents = New-Object System.Collections.Generic.List[object]
    $dedupKeys = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $summaryStats = [ordered]@{}
    $consoleMsgMax = $(if ($script:DetailLevel -eq 3) { 0 } elseif ($script:DetailLevel -eq 1) { 90 } else { 180 })

    Set-TerminalProgress -State 1 -Percent 10
    Write-Host '[CHECK 1/6] Verifying Windows Event Log service (EventLog) & OS context...' -ForegroundColor Cyan
    $svc = Get-Service -Name 'EventLog' -ErrorAction SilentlyContinue
    if ($null -eq $svc -or $svc.Status -ne 'Running') {
        Write-Host '[BLOCKED] Windows Event Log service (EventLog) is not running.' -ForegroundColor Red
        Set-TerminalProgress -State 2 -Percent 100
        return [PSCustomObject]@{ Blocked = $true; ExitCode = 2; Events = $exportedEvents; Stats = $summaryStats; TopProviders = @(); SuppressedNoiseCount = 0 }
    }
    $relText = $(if ($HostInfo.ReleaseDisplay -ne 'Unknown') { (' ' + $HostInfo.ReleaseDisplay) } else { '' })
    $coreTag = $(if ($HostInfo.IsServerCore) { ' [Server Core]' } else { '' })
    $lbLabel = $(if ($script:CurrentAllTime) { 'AllTime' } else { ($LookbackHours.ToString() + 'h') })
    Write-Host ('[PASS] EventLog Running | ' + $HostInfo.Caption + $relText + $coreTag + ' (Build ' + $HostInfo.FullBuild + ')') -ForegroundColor Green
    Write-Host ('       Engine: ' + $env:PS_ENGINE + ' (' + $HostInfo.PowerShellVersion + ') | Host: ' + $HostInfo.HostTerminal + ' | Uptime: ' + $HostInfo.UptimeHours + 'h | Lookback: ' + $lbLabel + ' | Detail: Level ' + $script:DetailLevel) -ForegroundColor Gray
    Write-Host ''

    $sysProviderLookup = Get-LogProviderLookup -LogName 'System'
    $appProviderLookup = Get-LogProviderLookup -LogName 'Application'

    # CHECK 2/6: Unexpected Shutdowns, BugChecks & WHEA
    Set-TerminalProgress -State 1 -Percent 22
    Write-Host '[CHECK 2/6] Auditing Unexpected Shutdowns (41/6008), BugChecks (1001) & WHEA Faults (17/18/19/20/47)...' -ForegroundColor Cyan
    $critList = New-Object System.Collections.Generic.List[object]

    $kpProviders = Select-RegisteredProviders -CandidateNames @('Microsoft-Windows-Kernel-Power') -ProviderLookup $sysProviderLookup
    if ((Get-ItemCount $kpProviders) -gt 0) {
        foreach ($ev in (Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $kpProviders; Id = 41; StartTime = $Since } -Notes $Notes)) {
            if ($null -ne $ev) { $critList.Add($ev) }
        }
    }
    $bcProviders = Select-RegisteredProviders -CandidateNames @('Microsoft-Windows-WER-SystemErrorReporting', 'BugCheck') -ProviderLookup $sysProviderLookup
    if ((Get-ItemCount $bcProviders) -gt 0) {
        foreach ($ev in (Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $bcProviders; Id = 1001; StartTime = $Since } -Notes $Notes)) {
            if ($null -ne $ev) { $critList.Add($ev) }
        }
    }
    $elProviders = Select-RegisteredProviders -CandidateNames @('EventLog') -ProviderLookup $sysProviderLookup
    if ((Get-ItemCount $elProviders) -gt 0) {
        foreach ($ev in (Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $elProviders; Id = 6008; StartTime = $Since } -Notes $Notes)) {
            if ($null -ne $ev) { $critList.Add($ev) }
        }
    }

    [object[]]$sysCrit = @($critList | Sort-Object -Property TimeCreated -Descending)
    $sysCritCount = Get-ItemCount $sysCrit
    $summaryStats['CrashPowerEvents'] = $sysCritCount
    if ($sysCritCount -gt 0) {
        Write-Host ('[ALERT] Found ' + $sysCritCount + ' critical power/reboot/BugCheck event(s):') -ForegroundColor Red
        foreach ($e in $sysCrit) {
            Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'Crash/Power' -EventRecord $e
        }
        [object[]]$sysCritTop = @($sysCrit | Select-Object -First $(if ($script:DetailLevel -eq 1) { 5 } elseif ($script:DetailLevel -eq 3) { 40 } else { 15 }))
        foreach ($e in $sysCritTop) {
            if ($null -eq $e) { continue }
            $ts = Get-SafeEventTimestamp -EventRecord $e
            $eid = Get-SafeEventId -EventRecord $e
            $pname = Get-SafeProviderName -EventRecord $e
            $msg = Format-EventMessage -EventRecord $e -MaxLength $consoleMsgMax
            Write-Host ('  - [' + $ts + '] ID ' + $eid + ' (' + $pname + '): ' + $msg) -ForegroundColor Yellow
        }
    } elseif ((Get-ItemCount $kpProviders) -eq 0 -and (Get-ItemCount $bcProviders) -eq 0 -and (Get-ItemCount $elProviders) -eq 0) {
        Write-ProviderSkip -What 'Kernel-Power / BugCheck / EventLog 6008' -LogName 'System' -Notes $Notes
    } else {
        Write-Host '[PASS] Zero Kernel-Power (41), BugCheck (1001), or Dirty Shutdown (6008) events.' -ForegroundColor Green
    }

    $wheaProviders = Select-RegisteredProviders -CandidateNames @('Microsoft-Windows-WHEA-Logger') -ProviderLookup $sysProviderLookup
    [object[]]$wheaPriority = @()
    [object[]]$wheaAll = @()
    if ((Get-ItemCount $wheaProviders) -gt 0) {
        $wheaPriority = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $wheaProviders; Id = @(17, 18, 19, 20, 47); StartTime = $Since } -Notes $Notes)
        $wheaAll = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $wheaProviders; Level = @(1, 2, 3); StartTime = $Since } -Notes $Notes)
    }
    foreach ($e in $wheaPriority) {
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'WHEA-Hardware' -EventRecord $e
    }
    foreach ($e in $wheaAll) {
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'WHEA-Hardware' -EventRecord $e
    }
    $wheaPrioCount = Get-ItemCount $wheaPriority
    $wheaAllCount = Get-ItemCount $wheaAll
    $summaryStats['WheaPriorityEvents'] = $wheaPrioCount
    $summaryStats['WheaAllWarningErrorEvents'] = $wheaAllCount
    if ($wheaPrioCount -gt 0 -or $wheaAllCount -gt 0) {
        Write-Host ('[WARN] WHEA-Logger recorded ' + $wheaPrioCount + ' priority fault(s) (IDs 17/18/19/20/47) and ' + $wheaAllCount + ' total Warning/Error event(s).') -ForegroundColor Yellow
        [object[]]$wheaTop = @($wheaPriority | Sort-Object -Property TimeCreated -Descending | Select-Object -First $(if ($script:DetailLevel -eq 1) { 3 } elseif ($script:DetailLevel -eq 3) { 25 } else { 8 }))
        foreach ($e in $wheaTop) {
            if ($null -eq $e) { continue }
            $ts = Get-SafeEventTimestamp -EventRecord $e
            $eid = Get-SafeEventId -EventRecord $e
            $msg = Format-EventMessage -EventRecord $e -MaxLength $consoleMsgMax
            Write-Host ('  - [' + $ts + '] WHEA ID ' + $eid + ': ' + $msg) -ForegroundColor Yellow
        }
    } elseif ((Get-ItemCount $wheaProviders) -eq 0) {
        Write-ProviderSkip -What 'WHEA-Logger hardware faults' -LogName 'System' -Notes $Notes
    } else {
        Write-Host '[PASS] Zero WHEA-Logger hardware fault events.' -ForegroundColor Green
    }
    Write-Host ''

    # CHECK 3/6: Storage, NTFS & Disk/NVMe Controller Health
    Set-TerminalProgress -State 1 -Percent 34
    Write-Host '[CHECK 3/6] Auditing Storage, NTFS & Disk/NVMe Controller Health (IDs 7/11/51/129/153 + Warnings/Errors)...' -ForegroundColor Cyan
    $diskCandidates = @('disk', 'ntfs', 'Microsoft-Windows-Ntfs', 'stornvme', 'storahci', 'storvsc', 'volmgr', 'partmgr', 'storsvc', 'vmbus')
    $diskProviders = Select-RegisteredProviders -CandidateNames $diskCandidates -ProviderLookup $sysProviderLookup

    [object[]]$diskPriority = @()
    [object[]]$diskWarnErr = @()
    if ((Get-ItemCount $diskProviders) -gt 0) {
        $diskPriority = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $diskProviders; Id = @(7, 11, 51, 129, 153); StartTime = $Since } -Notes $Notes)
        $diskWarnErr = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $diskProviders; Level = @(1, 2, 3); StartTime = $Since } -Notes $Notes)
    }

    $diskSeen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $diskCombined = New-Object System.Collections.Generic.List[object]
    foreach ($e in $diskPriority) {
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'Storage-Priority' -EventRecord $e
        $rk = [string](Get-SafeProperty -InputObject $e -PropertyName 'RecordId' -DefaultValue '')
        if ([string]::IsNullOrEmpty($rk) -or $diskSeen.Add($rk)) { if ($null -ne $e) { $diskCombined.Add($e) } }
    }
    foreach ($e in $diskWarnErr) {
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'Storage-Health' -EventRecord $e
        $rk = [string](Get-SafeProperty -InputObject $e -PropertyName 'RecordId' -DefaultValue '')
        if ([string]::IsNullOrEmpty($rk) -or $diskSeen.Add($rk)) { if ($null -ne $e) { $diskCombined.Add($e) } }
    }

    [object[]]$diskSorted = @($diskCombined | Sort-Object -Property TimeCreated -Descending)
    $diskPrioCount = Get-ItemCount $diskPriority
    $diskTotalCount = Get-ItemCount $diskSorted
    $summaryStats['StoragePriorityEvents'] = $diskPrioCount
    $summaryStats['StorageTotalEvents'] = $diskTotalCount
    if ($diskTotalCount -gt 0) {
        Write-Host ('[WARN] Found ' + $diskTotalCount + ' storage/NTFS event(s) (' + $diskPrioCount + ' priority Disk/NVMe IDs 7/11/51/129/153):') -ForegroundColor Yellow
        [object[]]$diskTop = @($diskSorted | Select-Object -First $(if ($script:DetailLevel -eq 1) { 3 } elseif ($script:DetailLevel -eq 3) { 30 } else { 10 }))
        foreach ($e in $diskTop) {
            if ($null -eq $e) { continue }
            $ts = Get-SafeEventTimestamp -EventRecord $e
            $eid = Get-SafeEventId -EventRecord $e
            $pname = Get-SafeProviderName -EventRecord $e
            $msg = Format-EventMessage -EventRecord $e -MaxLength $consoleMsgMax
            Write-Host ('  - [' + $ts + '] ID ' + $eid + ' (' + $pname + '): ' + $msg) -ForegroundColor Gray
        }
    } elseif ((Get-ItemCount $diskProviders) -eq 0) {
        Write-ProviderSkip -What 'Disk / NTFS / storage controller events' -LogName 'System' -Notes $Notes
    } else {
        Write-Host '[PASS] Zero disk, NTFS, or storage controller warnings/errors.' -ForegroundColor Green
    }
    Write-Host ''

    # CHECK 4/6: Application Crashes, Hangs & WER Buckets
    Set-TerminalProgress -State 1 -Percent 46
    Write-Host '[CHECK 4/6] Auditing Application Crashes (1000), Hangs (1002) & WER Buckets (1001)...' -ForegroundColor Cyan
    $appFaultProviders = Select-RegisteredProviders -CandidateNames @('Application Error', 'Application Hang') -ProviderLookup $appProviderLookup
    [object[]]$appFaults = @()
    if ((Get-ItemCount $appFaultProviders) -gt 0) {
        $appFaults = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'Application'; ProviderName = $appFaultProviders; Id = @(1000, 1002); StartTime = $Since } -Notes $Notes)
    } else {
        $appFaults = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'Application'; Id = @(1000, 1002); StartTime = $Since } -Notes $Notes)
    }

    $werProviders = Select-RegisteredProviders -CandidateNames @('Windows Error Reporting') -ProviderLookup $appProviderLookup
    [object[]]$werEvents = @()
    if ((Get-ItemCount $werProviders) -gt 0) {
        $werEvents = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'Application'; ProviderName = $werProviders; Id = 1001; StartTime = $Since } -Notes $Notes)
    }

    foreach ($e in $appFaults) {
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'AppCrash' -EventRecord $e
    }
    # Preserve up to 500 most recent WER buckets for thorough signature correlation
    [object[]]$werTopExport = @($werEvents | Select-Object -First 500)
    foreach ($e in $werTopExport) {
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'WER-Report' -EventRecord $e
    }

    $appFaultCount = Get-ItemCount $appFaults
    $werCount = Get-ItemCount $werEvents
    $summaryStats['AppCrashHangEvents'] = $appFaultCount
    $summaryStats['WerReportEvents'] = $werCount
    if ($appFaultCount -gt 0) {
        Write-Host ('[WARN] Found ' + $appFaultCount + ' Application Error (1000) / Hang (1002) event(s) | WER ID 1001 reports: ' + $werCount) -ForegroundColor Yellow
        [object[]]$appTop = @($appFaults | Sort-Object -Property TimeCreated -Descending | Select-Object -First $(if ($script:DetailLevel -eq 1) { 5 } elseif ($script:DetailLevel -eq 3) { 35 } else { 12 }))
        foreach ($e in $appTop) {
            if ($null -eq $e) { continue }
            $ts = Get-SafeEventTimestamp -EventRecord $e
            $eid = Get-SafeEventId -EventRecord $e
            $pname = Get-SafeProviderName -EventRecord $e
            $msg = Format-EventMessage -EventRecord $e -MaxLength $consoleMsgMax
            Write-Host ('  - [' + $ts + '] ID ' + $eid + ' (' + $pname + '): ' + $msg) -ForegroundColor Gray
        }
    } else {
        Write-Host ('[PASS] Zero Application Error (1000) or Hang (1002) events (WER ID 1001 reports: ' + $werCount + ').') -ForegroundColor Green
    }
    Write-Host ''

    # CHECK 5/6: Windows Update, Setup Servicing & TPM / Secure Boot 2023 Telemetry
    Set-TerminalProgress -State 1 -Percent 56
    Write-Host '[CHECK 5/6] Auditing Windows Update, Setup Servicing & TPM / Secure Boot 2023 Telemetry...' -ForegroundColor Cyan
    [object[]]$wuSys = @()
    [object[]]$wuOp = @()
    [object[]]$setupErrs = @()
    $wuProviders = Select-RegisteredProviders -CandidateNames @('Microsoft-Windows-WindowsUpdateClient') -ProviderLookup $sysProviderLookup
    if ((Get-ItemCount $wuProviders) -gt 0) {
        $wuSys = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $wuProviders; Level = @(1, 2, 3); StartTime = $Since } -Notes $Notes)
    }
    $wuOp = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'Microsoft-Windows-WindowsUpdateClient/Operational'; Level = @(1, 2, 3); StartTime = $Since } -Notes $Notes)
    $setupErrs = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'Setup'; Level = @(1, 2, 3); StartTime = $Since } -Notes $Notes)

    [object[]]$wuAll = @($wuSys + $wuOp | Sort-Object -Property TimeCreated -Descending)
    foreach ($e in $wuAll) {
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'WindowsUpdate' -EventRecord $e
    }
    foreach ($e in $setupErrs) {
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'Setup-Servicing' -EventRecord $e
    }

    $tpmProviders = Select-RegisteredProviders -CandidateNames @('Microsoft-Windows-TPM-WMI') -ProviderLookup $sysProviderLookup
    [object[]]$tpmEvents = @()
    $tpmPresent = ((Get-ItemCount $tpmProviders) -gt 0)
    if ($tpmPresent) {
        $tpmEvents = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $tpmProviders; StartTime = $Since } -Notes $Notes)
        foreach ($e in $tpmEvents) {
            Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'TPM-WMI' -EventRecord $e
        }
    } else {
        if ($null -ne $Notes) { $Notes.Add('Microsoft-Windows-TPM-WMI provider is not registered on this host (normal on older Windows 10 / VMs without vTPM).') }
    }

    $sbEnabled = 'Unknown'
    $sbStatus = 'NotPresent'
    $sbCapable = ''
    $sbError = ''
    try {
        $sbStatePath = 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State'
        if (Test-Path -LiteralPath $sbStatePath) {
            $sbSt = Get-ItemProperty -LiteralPath $sbStatePath -ErrorAction Stop
            $sbEnabled = [string](Get-SafeProperty -InputObject $sbSt -PropertyName 'UEFISecureBootEnabled' -DefaultValue 'Unknown')
        }
        $sbPath = 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\Servicing'
        if (Test-Path -LiteralPath $sbPath) {
            $sbReg = Get-ItemProperty -LiteralPath $sbPath -ErrorAction Stop
            $sbStatus = [string](Get-SafeProperty -InputObject $sbReg -PropertyName 'UEFICA2023Status' -DefaultValue 'NotPresent')
            $sbCapable = [string](Get-SafeProperty -InputObject $sbReg -PropertyName 'WindowsUEFICA2023Capable' -DefaultValue '')
            $sbError = [string](Get-SafeProperty -InputObject $sbReg -PropertyName 'UEFICA2023Error' -DefaultValue '')
        }
    } catch {
        $sbStatus = 'Unavailable'
    }

    $wuAllCount = Get-ItemCount $wuAll
    $setupErrCount = Get-ItemCount $setupErrs
    $tpmEventsCount = Get-ItemCount $tpmEvents
    $summaryStats['WindowsUpdateWarnErrEvents'] = $wuAllCount
    $summaryStats['SetupServicingWarnErrEvents'] = $setupErrCount
    $summaryStats['TpmWmiEvents'] = $tpmEventsCount
    $summaryStats['SecureBootEnabled'] = $sbEnabled
    $summaryStats['SecureBootCA2023Status'] = $sbStatus
    $summaryStats['SecureBootCA2023Capable'] = $sbCapable
    $summaryStats['SecureBootCA2023Error'] = $sbError

    Write-Host ('      - Windows Update Client Warnings/Errors : ' + $wuAllCount + ' | Setup Log Warn/Err: ' + $setupErrCount) -ForegroundColor $(if ($wuAllCount -gt 0 -or $setupErrCount -gt 0) { 'Yellow' } else { 'Green' })
    if ($tpmPresent) {
        Write-Host ('      - TPM-WMI / Secure Boot Firmware Events : ' + $tpmEventsCount + ' (Enabled=' + $sbEnabled + ', UEFICA2023Status=' + $sbStatus + ', Capable=' + $sbCapable + ')') -ForegroundColor Cyan
    } else {
        Write-Host ('      - TPM-WMI / Secure Boot Firmware Events : Not registered (Enabled=' + $sbEnabled + ', UEFICA2023Status=' + $sbStatus + ')') -ForegroundColor DarkGray
    }
    [object[]]$wuTop = @($wuAll | Select-Object -First $(if ($script:DetailLevel -eq 1) { 3 } elseif ($script:DetailLevel -eq 3) { 25 } else { 8 }))
    foreach ($e in $wuTop) {
        if ($null -eq $e) { continue }
        $ts = Get-SafeEventTimestamp -EventRecord $e
        $eid = Get-SafeEventId -EventRecord $e
        $msg = Format-EventMessage -EventRecord $e -MaxLength $consoleMsgMax
        Write-Host ('  - [' + $ts + '] WU ID ' + $eid + ': ' + $msg) -ForegroundColor Gray
    }
    [object[]]$tpmTop = @($tpmEvents | Sort-Object -Property TimeCreated -Descending | Select-Object -First $(if ($script:DetailLevel -eq 1) { 3 } elseif ($script:DetailLevel -eq 3) { 25 } else { 8 }))
    foreach ($e in $tpmTop) {
        if ($null -eq $e) { continue }
        $ts = Get-SafeEventTimestamp -EventRecord $e
        $eid = Get-SafeEventId -EventRecord $e
        $msg = Format-EventMessage -EventRecord $e -MaxLength $consoleMsgMax
        Write-Host ('  - [' + $ts + '] TPM-WMI ID ' + $eid + ': ' + $msg) -ForegroundColor Gray
    }
    Write-Host ''

    # CHECK 6/6: Top Recurring Providers + Capture General System/Application Critical/Error Events
    Set-TerminalProgress -State 1 -Percent 66
    Write-Host '[CHECK 6/6] Auditing All System & Application Critical/Error Events & Top Providers...' -ForegroundColor Cyan
    [object[]]$sysErrs = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; Level = @(1, 2); StartTime = $Since } -Notes $Notes)
    [object[]]$appErrs = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'Application'; Level = @(1, 2); StartTime = $Since } -Notes $Notes)

    $suppressedNoiseCount = 0
    $sysAdded = 0
    $appAdded = 0
    # Add non-duplicate, non-benign general Critical/Error events (cap at 1500 per log to keep memory/CSV bounded)
    foreach ($e in @($sysErrs | Select-Object -First 1500)) {
        if ($null -eq $e) { continue }
        $pn = Get-SafeProviderName -EventRecord $e
        $eid = Get-SafeEventId -EventRecord $e
        $lvRaw = Get-SafeProperty -InputObject $e -PropertyName 'Level' -DefaultValue 2
        $lvInt = 2
        try { $lvInt = [int](@($lvRaw) | Select-Object -Last 1) } catch { $lvInt = 2 }
        $rawMsg = [string](Get-SafeProperty -InputObject $e -PropertyName 'Message' -DefaultValue '')
        if (Test-IsBenignEventNoise -ProviderName $pn -LogName 'System' -EventId $eid -Level $lvInt -Message $rawMsg) {
            $suppressedNoiseCount++
            continue
        }
        $before = Get-ItemCount $exportedEvents
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'System-CriticalError' -EventRecord $e
        if ((Get-ItemCount $exportedEvents) -gt $before) { $sysAdded++ }
    }
    foreach ($e in @($appErrs | Select-Object -First 1500)) {
        if ($null -eq $e) { continue }
        $pn = Get-SafeProviderName -EventRecord $e
        $eid = Get-SafeEventId -EventRecord $e
        $lvRaw = Get-SafeProperty -InputObject $e -PropertyName 'Level' -DefaultValue 2
        $lvInt = 2
        try { $lvInt = [int](@($lvRaw) | Select-Object -Last 1) } catch { $lvInt = 2 }
        $rawMsg = [string](Get-SafeProperty -InputObject $e -PropertyName 'Message' -DefaultValue '')
        if (Test-IsBenignEventNoise -ProviderName $pn -LogName 'Application' -EventId $eid -Level $lvInt -Message $rawMsg) {
            $suppressedNoiseCount++
            continue
        }
        $before = Get-ItemCount $exportedEvents
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'Application-CriticalError' -EventRecord $e
        if ((Get-ItemCount $exportedEvents) -gt $before) { $appAdded++ }
    }

    $summaryStats['SystemCriticalErrorTotal'] = (Get-ItemCount $sysErrs)
    $summaryStats['ApplicationCriticalErrorTotal'] = (Get-ItemCount $appErrs)
    $summaryStats['GeneralErrorsAddedToTriage'] = ($sysAdded + $appAdded)
    $summaryStats['BenignNoiseSuppressed'] = $suppressedNoiseCount

    [object[]]$topSys = @($sysErrs | Group-Object -Property ProviderName | Sort-Object -Property Count -Descending | Select-Object -First 10)
    [object[]]$topApp = @($appErrs | Group-Object -Property ProviderName | Sort-Object -Property Count -Descending | Select-Object -First 10)

    $topProviderRecords = New-Object System.Collections.Generic.List[object]
    if ((Get-ItemCount $topSys) -gt 0) {
        Write-Host ('      Top System Critical/Error Providers (Total=' + (Get-ItemCount $sysErrs) + ', +' + $sysAdded + ' added to triage):') -ForegroundColor White
        $shown = 0
        foreach ($g in $topSys) {
            if ($null -eq $g) { continue }
            $gName = [string](Get-SafeProperty -InputObject $g -PropertyName 'Name' -DefaultValue 'Unknown')
            $gCount = [int](Get-SafeProperty -InputObject $g -PropertyName 'Count' -DefaultValue 0)
            $topProviderRecords.Add([PSCustomObject]@{ LogName = 'System'; ProviderName = $gName; CriticalErrorCount = $gCount })
            $shown++
            if ($shown -le 5 -or $script:DetailLevel -eq 3) {
                Write-Host ('        * ' + $gName + ' : ' + $gCount + ' event(s)') -ForegroundColor Yellow
            }
        }
    } else {
        Write-Host '      Top System Critical/Error Providers: None' -ForegroundColor Green
    }

    if ((Get-ItemCount $topApp) -gt 0) {
        Write-Host ('      Top Application Critical/Error Providers (Total=' + (Get-ItemCount $appErrs) + ', +' + $appAdded + ' added to triage):') -ForegroundColor White
        $shown = 0
        foreach ($g in $topApp) {
            if ($null -eq $g) { continue }
            $gName = [string](Get-SafeProperty -InputObject $g -PropertyName 'Name' -DefaultValue 'Unknown')
            $gCount = [int](Get-SafeProperty -InputObject $g -PropertyName 'Count' -DefaultValue 0)
            $topProviderRecords.Add([PSCustomObject]@{ LogName = 'Application'; ProviderName = $gName; CriticalErrorCount = $gCount })
            $shown++
            if ($shown -le 5 -or $script:DetailLevel -eq 3) {
                Write-Host ('        * ' + $gName + ' : ' + $gCount + ' event(s)') -ForegroundColor Yellow
            }
        }
    } else {
        Write-Host '      Top Application Critical/Error Providers: None' -ForegroundColor Green
    }
    if ($suppressedNoiseCount -gt 0) {
        Write-Host ('      Benign Noise Suppressed (DCOM 10016 / SPP) : ' + $suppressedNoiseCount + ' event(s)') -ForegroundColor DarkGray
    }
    Write-Host ''

    Show-TerminalOnlyErrorTranslations -Events @($exportedEvents.ToArray())

    return [PSCustomObject]@{
        Blocked              = $false
        ExitCode             = 0
        Events               = $exportedEvents
        Stats                = $summaryStats
        TopProviders         = @($topProviderRecords.ToArray())
        SuppressedNoiseCount = $suppressedNoiseCount
    }
}

# ============================================================================
# MODULE 5: PORTABLE .EVTX EXPORTS (WEVTUTIL EPL + WEVTUTIL AL / LOCALEMETADATA)
# ============================================================================
function Export-PortableEvtxLogs {
    param(
        [Parameter(Mandatory = $true)]
        [string]$EvtxDir,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]]$Notes
    )
    Write-Host '[BUNDLE 1/4] Exporting portable .evtx channels (wevtutil epl + wevtutil al)...' -ForegroundColor Cyan
    [void](New-Item -ItemType Directory -Path $EvtxDir -Force)

    $wevtutil = Join-Path $env:SystemRoot 'System32\wevtutil.exe'
    $channels = @(
        'System',
        'Application',
        'Setup',
        'Microsoft-Windows-WindowsUpdateClient/Operational',
        'Microsoft-Windows-Ntfs/Operational',
        'Microsoft-Windows-Diagnostics-Performance/Operational',
        'Microsoft-Windows-DriverFrameworks-UserMode/Operational'
    )

    $manifest = New-Object System.Collections.Generic.List[object]
    $idx = 0
    $totalCh = Get-ItemCount $channels
    foreach ($ch in $channels) {
        $idx++
        $pct = 68 + [int][math]::Floor(($idx / $totalCh) * 12)
        Set-TerminalProgress -State 1 -Percent $pct

        $safeName = ($ch -replace '[\\/:\*\?"<>\|]', '_')
        $outEvtx = Join-Path $EvtxDir ($safeName + '.evtx')

        $glRes = Invoke-NativeCommand -FilePath $wevtutil -Arguments @('gl', $ch)
        if ($glRes.ExitCode -ne 0) {
            Write-Host ('  - [SKIP] ' + $ch + ' (channel not present on this OS edition)') -ForegroundColor DarkGray
            $manifest.Add([PSCustomObject]@{ Channel = $ch; Enabled = 'NotPresent'; ExportExitCode = $glRes.ExitCode; ArchiveExitCode = ''; SizeMB = 0; Status = 'Skipped-NotPresent' })
            continue
        }

        [object[]]$enabledLine = @($glRes.Output | Where-Object { $_ -match '^\s*enabled\s*:' } | Select-Object -First 1)
        $isEnabled = $(if ((Get-ItemCount $enabledLine) -gt 0) { (([string]$enabledLine[0] -split ':', 2)[1]).Trim() } else { 'Unknown' })

        $eplRes = Invoke-NativeCommand -FilePath $wevtutil -Arguments @('epl', $ch, $outEvtx, '/ow:true')
        if ($eplRes.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $outEvtx)) {
            $errText = ($eplRes.Output -join ' ').Trim()
            $failStatus = $(if ($isEnabled -eq 'false') { 'Skipped-Disabled' } else { 'ExportFailed' })
            if ($failStatus -eq 'Skipped-Disabled') {
                Write-Host ('  - [SKIP] ' + $ch + ' (channel disabled and has no active log file)') -ForegroundColor DarkGray
            } else {
                Write-Host ('  - [WARN] Failed to export ' + $ch + ' (exit ' + $eplRes.ExitCode + ')') -ForegroundColor Yellow
                if ($null -ne $Notes) { $Notes.Add("wevtutil epl failed for $ch (exit $($eplRes.ExitCode)): $errText") }
            }
            $manifest.Add([PSCustomObject]@{ Channel = $ch; Enabled = $isEnabled; ExportExitCode = $eplRes.ExitCode; ArchiveExitCode = ''; SizeMB = 0; Status = $failStatus })
            continue
        }

        $alRes = Invoke-NativeCommand -FilePath $wevtutil -Arguments @('al', $outEvtx)
        $sizeMB = [math]::Round(((Get-Item -LiteralPath $outEvtx).Length) / 1MB, 2)
        if ($alRes.ExitCode -eq 0) {
            Write-Host ('  - [OK]   ' + $ch + ' (' + $sizeMB + ' MB, Enabled=' + $isEnabled + ', LocaleMetaData archived)') -ForegroundColor Green
            $status = 'ExportedAndArchived'
        } else {
            $alErr = ($alRes.Output -join ' ').Trim()
            Write-Host ('  - [WARN] ' + $ch + ' exported (' + $sizeMB + ' MB), but wevtutil al exited ' + $alRes.ExitCode) -ForegroundColor Yellow
            if ($null -ne $Notes) { $Notes.Add("wevtutil al warning for $ch (exit $($alRes.ExitCode)): $alErr") }
            $status = 'ExportedWithoutArchive'
        }

        $manifest.Add([PSCustomObject]@{
            Channel = $ch; Enabled = $isEnabled; ExportExitCode = $eplRes.ExitCode; ArchiveExitCode = $alRes.ExitCode; SizeMB = $sizeMB; Status = $status
        })
    }

    $manifestPath = Join-Path $EvtxDir 'evtx_export_manifest.csv'
    $manifest | Export-Csv -LiteralPath $manifestPath -NoTypeInformation -Encoding UTF8
    Write-Host ''
    return @($manifest.ToArray())
}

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

    # 2. Win32_ReliabilityRecords (Server-safe: RAC is disabled by default on Windows Server)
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
        if ($HostInfo.IsServer -and (Get-ItemCount $racRows) -eq 0) {
            Write-Host '  - [INFO] Win32_ReliabilityRecords     : 0 records (RAC disabled by default on Windows Server)' -ForegroundColor DarkGray
            if ($null -ne $Notes) { $Notes.Add('Win32_ReliabilityRecords returned 0 records (normal on Windows Server where RAC is disabled by default).') }
        } else {
            Write-Host ('  - [OK]   Win32_ReliabilityRecords     : ' + (Get-ItemCount $racRows) + ' record(s) in lookback window') -ForegroundColor Green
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

    # Secure Boot 2023 CA verdict comes from the shared Toolkit-SecureBootStatus component, so every tool in
    # the collection reports the same thing. Only Secure Boot disabled or a recorded servicing error needs
    # attention; Staged (InProgress / PendingReboot) and NotStarted are normal and shown as info.
    $sbState = Get-ToolkitSecureBootState
    $sbNeedsAttention = [bool]$sbState.NeedsAttention
    $sbDetail = 'Enabled=' + $sbEnabled + ' | Status=' + $sbStatus + ' | Capable=' + $sbCapable + ' | Error=' + $sbError + ' | TPM-WMI=' + $tpmCount
    $sc6 = if ($sbNeedsAttention) {
        $warnFlags++; $suspects.Add('[HIGH-P1] Secure Boot 2023 servicing requires attention: ' + $sbState.Summary + ' (Enabled=' + $sbEnabled + ', Status=' + $sbStatus + ', Capable=' + $sbCapable + ', Error=' + $sbError + ')')
        '[WARN]     ' + $sbDetail
    } elseif ($sbState.Verdict -eq 'Updated') {
        '[OK]       ' + $sbDetail
    } else {
        '[INFO]     ' + $sbDetail + ' (' + $sbState.Verdict + ': ' + $sbState.Summary + ')'
    }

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

# ============================================================================
# MODULE 8: ARCHIVE PACKAGING (COMPRESS-ARCHIVE / .NET ZIPFILE / TAR.EXE)
# ============================================================================
function Compress-DiagnosticBundle {
    param(
        [Parameter(Mandatory = $true)]
        [string]$StagingDir,
        [Parameter(Mandatory = $true)]
        [string]$ZipPath,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]]$Notes
    )
    Set-TerminalProgress -State 1 -Percent 96
    Write-Host '[BUNDLE 4/4] Packaging portable diagnostic archive (Compress-Archive / .NET ZipFile / tar.exe)...' -ForegroundColor Cyan

    # Guard against Windows PowerShell 5.0/5.1 .NET 4.x ZipArchive 2 GB per-file limit
    $maxSafeBytes = [int64]1932735283
    [object[]]$oversized = @(Get-ChildItem -LiteralPath $StagingDir -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Length -ge $maxSafeBytes })
    $tarExe = Join-Path $env:SystemRoot 'System32\tar.exe'
    $zipped = $false

    if ((Get-ItemCount $oversized) -gt 0) {
        $names = ($oversized | ForEach-Object { $_.Name + ' (' + [math]::Round($_.Length / 1GB, 2) + ' GB)' }) -join ', '
        if ($null -ne $Notes) { $Notes.Add("Large file(s) detected ($names); routing archive creation through tar.exe (if present) to bypass PS 5.x 2 GB limit.") }
        Write-Host ('  - [INFO] Large file(s) detected; checking tar.exe for ZIP64 packaging: ' + $names) -ForegroundColor Cyan
    }

    $hasCompressCmdlet = ($null -ne (Get-Command -Name 'Compress-Archive' -ErrorAction SilentlyContinue))
    if ((Get-ItemCount $oversized) -eq 0 -and $hasCompressCmdlet) {
        try {
            if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force -ErrorAction Stop }
            [string[]]$childPaths = @(Get-ChildItem -LiteralPath $StagingDir -Force | Select-Object -ExpandProperty FullName)
            if ((Get-ItemCount $childPaths) -eq 0) { throw 'Staging directory is empty.' }
            Compress-Archive -LiteralPath $childPaths -DestinationPath $ZipPath -CompressionLevel Optimal -Force -ErrorAction Stop
            $zipped = (Test-Path -LiteralPath $ZipPath)
        } catch {
            if ($null -ne $Notes) { $Notes.Add('Compress-Archive fell back to .NET ZipFile: ' + $_.Exception.Message) }
            if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue }
        }
    } elseif ((Get-ItemCount $oversized) -eq 0) {
        if ($null -ne $Notes) { $Notes.Add('Compress-Archive cmdlet unavailable; using .NET System.IO.Compression.ZipFile fallback.') }
    }

    # Compatibility fallback: .NET Framework 4.5+ System.IO.Compression.ZipFile (Server 2016 / Win10 1507-1709 / PS 5.0)
    if (-not $zipped -and (Get-ItemCount $oversized) -eq 0) {
        try {
            if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force -ErrorAction Stop }
            Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
            [System.IO.Compression.ZipFile]::CreateFromDirectory($StagingDir, $ZipPath, [System.IO.Compression.CompressionLevel]::Optimal, $false)
            $zipped = (Test-Path -LiteralPath $ZipPath)
            if ($zipped) { Write-Host '[INFO] Packaged diagnostic archive via .NET System.IO.Compression.ZipFile fallback.' -ForegroundColor Cyan }
        } catch {
            if ($null -ne $Notes) { $Notes.Add('.NET ZipFile fallback failed: ' + $_.Exception.Message) }
            if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue }
        }
    }

    if (-not $zipped -and (Test-Path -LiteralPath $tarExe)) {
        if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue }
        $tarRes = Invoke-NativeCommand -FilePath $tarExe -Arguments @('-a', '-c', '-f', $ZipPath, '-C', $StagingDir, '.')
        if ($tarRes.ExitCode -eq 0 -and (Test-Path -LiteralPath $ZipPath)) {
            $zipped = $true
            Write-Host '[INFO] Packaged diagnostic archive via inbox System32\tar.exe.' -ForegroundColor Cyan
        } else {
            $tarErr = ($tarRes.Output -join ' ').Trim()
            if ($null -ne $Notes) { $Notes.Add("tar.exe packaging failed (exit $($tarRes.ExitCode)): $tarErr") }
            if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue }
        }
    }

    if ($zipped) {
        $zipSizeMB = [math]::Round((Get-Item -LiteralPath $ZipPath).Length / 1MB, 2)
        Remove-Item -LiteralPath $StagingDir -Recurse -Force -ErrorAction SilentlyContinue
        Write-Host ('[EXPORT] Portable diagnostic bundle saved (' + $zipSizeMB + ' MB): ' + $ZipPath) -ForegroundColor Green
        return [PSCustomObject]@{ Zipped = $true; OutputPath = $ZipPath }
    }

    Write-Host ('[WARN] Archive compression could not complete; uncompressed diagnostic folder retained at: ' + $StagingDir) -ForegroundColor Yellow
    return [PSCustomObject]@{ Zipped = $false; OutputPath = $StagingDir }
}

# ============================================================================
# MAIN ENTRYPOINT
# ============================================================================
$exitCode = 0
$notes = New-Object System.Collections.Generic.List[string]
$script:TranscriptActive = $false
$script:TranscriptPath = ''

try {
    Enter-SessionGuards
    Set-TerminalProgress -State 3 -Percent 0

    if ($env:EVD_NO_LOG -ne '1') {
        try {
            $logBase = Resolve-WritableOutputDir -PreferredDir $env:SCRIPT_DIR -Notes $notes
            $logDir = Join-Path $logBase 'logs'
            if (-not (Test-Path -LiteralPath $logDir)) { [void](New-Item -ItemType Directory -Path $logDir -Force) }
            $script:TranscriptPath = Join-Path $logDir ('Invoke-EventViewerDiagnostics_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.log')
            Start-Transcript -LiteralPath $script:TranscriptPath -Force | Out-Null
            $script:TranscriptActive = $true
        } catch {
            $notes.Add('Default transcript logging could not start: ' + $_.Exception.Message)
            $script:TranscriptActive = $false
        }
    }

    Write-Host '============================================================================' -ForegroundColor Cyan
    Write-Host (' Windows Event Viewer & System Diagnostics Toolkit [Compat <=24H2] (v' + $env:EVD_VERSION + ')') -ForegroundColor White
    Write-Host ' Target: Win10 / Win11 <=24H2 / Server 2016-2025 | Runtime: PS 7.x / 5.0 / 5.1' -ForegroundColor Gray
    Write-Host '============================================================================' -ForegroundColor Cyan
    if ($script:TranscriptActive) { Write-Host ('[LOG] Session transcript: ' + $script:TranscriptPath) -ForegroundColor DarkGray }
    Write-Host ''

    if (-not (Test-IsAdministrator)) {
        Write-Host '[BLOCKED] PowerShell session is not elevated as Administrator.' -ForegroundColor Red
        Set-TerminalProgress -State 2 -Percent 100
        $exitCode = 1
        exit $exitCode
    }

    $hostInfo = Get-HostEnvironmentInfo
    $systemProfile = Get-DetailedSystemProfile

    if (($hostInfo.BuildInt -ge 26200) -and (-not $hostInfo.IsServer)) {
        $warnMsg = 'Detected ' + $hostInfo.Caption + ' (Build ' + $hostInfo.FullBuild + '). This compatibility script targets Windows 11 24H2 and older, Windows 10, and Windows Server 2016-2025 (Build <= 26100). For Windows 11 25H2+, Invoke-EventViewerDiagnostics.cmd is recommended.'
        Write-Host ('[INFO] ' + $warnMsg) -ForegroundColor Cyan
        Write-Host '       Continuing safely with full compatibility fallbacks active.' -ForegroundColor Gray
        Write-Host ''
        $notes.Add($warnMsg)
    }

    # Prompt 1: Lookback window (30s timeout, default 14 days / 336 hours, includes [6] All Time)
    Write-Host 'Select Event Log triage lookback window:' -ForegroundColor White
    Write-Host '  [1] Last 24 Hours  (1 Day)'
    Write-Host '  [2] Last 72 Hours  (3 Days)'
    Write-Host '  [3] Last 168 Hours (7 Days)'
    Write-Host '  [4] Last 336 Hours (14 Days - Default)'
    Write-Host '  [5] Last 720 Hours (30 Days)'
    Write-Host '  [6] All Time       (Entire retained log history)'
    $defaultWin = $(if ($env:EVD_ALL_TIME -eq '1') { '6' } else { '4' })
    $winChoice = Read-TimedChoice -Prompt ('Choose lookback window [1-6] (Defaults to ' + $defaultWin + ' in 30s): ') -Choices '123456' -DefaultChoice $defaultWin -TimeoutSeconds 30
    $lookbackHours = 336
    $script:CurrentAllTime = $false
    switch ($winChoice) {
        '1' { $lookbackHours = 24 }
        '2' { $lookbackHours = 72 }
        '3' { $lookbackHours = 168 }
        '4' { $lookbackHours = 336 }
        '5' { $lookbackHours = 720 }
        '6' { $lookbackHours = 0; $script:CurrentAllTime = $true }
    }

    # Prompt 2: Output detail level (30s timeout; CLI /Level1 -> '3', /Level2 -> '2', /Level3 -> '1')
    Write-Host ''
    Write-Host 'Select diagnostic output detail level:' -ForegroundColor White
    Write-Host '  [1] Level 3 - Verbose Triage (maximum AI report detail, untruncated event messages)'
    Write-Host '  [2] Level 2 - Medium Triage  (expanded AI report, top events & full CSV export) [Default]'
    Write-Host '  [3] Level 1 - Summary Only   (compact console output, full AI report on export)'
    $defaultLvlChoice = switch ($env:EVD_DETAIL_LEVEL) { '3' { '1' } '2' { '2' } '1' { '3' } default { '2' } }
    $lvlChoice = Read-TimedChoice -Prompt ('Choose output detail level [1-3] (Defaults to ' + $defaultLvlChoice + ' in 30s): ') -Choices '123' -DefaultChoice $defaultLvlChoice -TimeoutSeconds 30
    $script:DetailLevel = switch ($lvlChoice) { '1' { 3 } '2' { 2 } '3' { 1 } default { 2 } }

    # Prompt 3: Export mode (30s timeout, default Full Portable ZIP Bundle)
    Write-Host ''
    Write-Host 'Select diagnostic export mode:' -ForegroundColor White
    Write-Host '  [1] Most Detailed Export (Full Portable Bundle: .evtx + Full AI Report + Triage CSV + Companion Diagnostics -> .zip) [Default]'
    Write-Host '  [2] Medium Export        (Triage CSV + Full AI Report sidecar, no .evtx bundle)'
    Write-Host '  [3] Light Output         (Console Triage Only, read-only / minimal footprint)'
    $modeChoice = Read-TimedChoice -Prompt 'Choose export mode [1-3] (Defaults to 1 in 30s): ' -Choices '123' -DefaultChoice '1' -TimeoutSeconds 30

    Write-Host ''
    $since = $(if ($script:CurrentAllTime) { [datetime]::MinValue } else { (Get-Date).AddHours(-$lookbackHours) })
    $winDesc = $(if ($script:CurrentAllTime) { 'All Time (entire retained log)' } else { ($since.ToString('yyyy-MM-dd HH:mm:ss') + ' to now (' + $lookbackHours + 'h window)') })
    Write-Host ('[INFO] Starting audit across: ' + $winDesc + ' | Detail Level: ' + $script:DetailLevel) -ForegroundColor Cyan
    Write-Host ''

    $triage = Invoke-EventTriagePipeline -Since $since -LookbackHours $lookbackHours -HostInfo $hostInfo -Notes $notes
    if ($triage.Blocked) {
        $exitCode = $triage.ExitCode
        exit $exitCode
    }

    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $triagedEventCount = Get-ItemCount $triage.Events
    $topProvCount = Get-ItemCount $triage.TopProviders

    if ($modeChoice -eq '2') {
        $outDir = Resolve-WritableOutputDir -PreferredDir $env:SCRIPT_DIR -Notes $notes
        $outCsv = Join-Path $outDir ('EventViewer_Triage_' + $stamp + '.csv')
        Save-TriageCsv -Events $triage.Events -Path $outCsv
        Write-Host ('[EXPORT] Saved ' + $triagedEventCount + ' triaged event(s) to: ' + $outCsv) -ForegroundColor Green

        $compData = Export-CompanionDiagnostics -CompDir '' -Since $since -HostInfo $hostInfo -ExportFiles $false -Notes $notes
        $aiSidecarPath = Join-Path $outDir ('AI_Noteworthy_Events_Report_' + $env:COMPUTERNAME + '_' + $stamp + '.txt')
        $aiResult = Write-UnifiedAiDiagnosticReport -Triage $triage -HostInfo $hostInfo -SystemProfile $systemProfile -CompanionData $compData -EvtxManifest @() -Since $since -LookbackHours $lookbackHours -Notes $notes -PrimaryOutputPath $aiSidecarPath

        Write-Host ''
        Write-Host ('Overall Health    : ' + $aiResult.OverallBanner) -ForegroundColor $(if ($aiResult.CritFlags -gt 0) { 'Red' } elseif ($aiResult.WarnFlags -gt 0) { 'Yellow' } else { 'Green' })
        Write-Host ('Triaged CSV Rows  : ' + $triagedEventCount + ' ([CRITICAL-P0]=' + $aiResult.P0Count + ', [HIGH-P1]=' + $aiResult.P1Count + ', [MEDIUM-P2]=' + $aiResult.P2Count + ', [LOW-P3]=' + $aiResult.P3Count + ')')
        Write-Host ('[EXPORT] Full AI Forensic Report saved (' + [math]::Round($aiResult.ReportBytes / 1KB, 1) + ' KB): ' + $aiSidecarPath) -ForegroundColor Green

        if ((Test-IsInteractiveSession) -and (-not $hostInfo.IsServerCore) -and (Test-Path -LiteralPath $aiSidecarPath)) {
            try { Start-Process -FilePath 'notepad.exe' -ArgumentList ('"' + $aiSidecarPath + '"') -ErrorAction SilentlyContinue | Out-Null } catch {}
        }
    } elseif ($modeChoice -eq '1') {
        $outDir = Resolve-WritableOutputDir -PreferredDir $env:SCRIPT_DIR -Notes $notes
        $bundleName = 'EventViewer_Diagnostics_' + $stamp
        $stagingDir = Join-Path $outDir $bundleName
        $zipPath = Join-Path $outDir ($bundleName + '.zip')
        [void](New-Item -ItemType Directory -Path $stagingDir -Force)

        $triageCsvPath = Join-Path $stagingDir 'priority_event_triage.csv'
        Save-TriageCsv -Events $triage.Events -Path $triageCsvPath

        $topProvPath = Join-Path $stagingDir 'top_error_providers.csv'
        if ($topProvCount -gt 0) {
            $triage.TopProviders | Export-Csv -LiteralPath $topProvPath -NoTypeInformation -Encoding UTF8
        } else {
            [System.IO.File]::WriteAllText($topProvPath, ('"LogName","ProviderName","CriticalErrorCount"' + [Environment]::NewLine), [System.Text.Encoding]::UTF8)
        }

        $evtxDir = Join-Path $stagingDir 'evtx'
        [object[]]$evtxManifest = @(Export-PortableEvtxLogs -EvtxDir $evtxDir -Notes $notes)

        $compDir = Join-Path $stagingDir 'companion'
        $compData = Export-CompanionDiagnostics -CompDir $compDir -Since $since -HostInfo $hostInfo -ExportFiles $true -Notes $notes

        $aiStagingPath = Join-Path $stagingDir 'AI_Noteworthy_Events_Report.txt'
        $zipParentDir = [System.IO.Path]::GetDirectoryName($zipPath)
        $aiSidecarPath = Join-Path $zipParentDir ('AI_Noteworthy_Events_Report_' + $env:COMPUTERNAME + '_' + $stamp + '.txt')
        $aiResult = Write-UnifiedAiDiagnosticReport -Triage $triage -HostInfo $hostInfo -SystemProfile $systemProfile -CompanionData $compData -EvtxManifest $evtxManifest -Since $since -LookbackHours $lookbackHours -Notes $notes -PrimaryOutputPath $aiStagingPath -SecondaryOutputPath $aiSidecarPath

        Write-Host ''
        Write-Host ('Overall Health    : ' + $aiResult.OverallBanner) -ForegroundColor $(if ($aiResult.CritFlags -gt 0) { 'Red' } elseif ($aiResult.WarnFlags -gt 0) { 'Yellow' } else { 'Green' })
        Write-Host ('Triaged CSV Rows  : ' + $triagedEventCount + ' ([CRITICAL-P0]=' + $aiResult.P0Count + ', [HIGH-P1]=' + $aiResult.P1Count + ', [MEDIUM-P2]=' + $aiResult.P2Count + ', [LOW-P3]=' + $aiResult.P3Count + ')')
        $aiShownPath = $(if ($aiResult.SecondaryWritten) { $aiSidecarPath } else { $aiStagingPath })
        Write-Host ('[EXPORT] Full AI Forensic Report saved (' + [math]::Round($aiResult.ReportBytes / 1KB, 1) + ' KB): ' + $aiShownPath) -ForegroundColor Green

        [void](Compress-DiagnosticBundle -StagingDir $stagingDir -ZipPath $zipPath -Notes $notes)
        if ((Test-IsInteractiveSession) -and (-not $hostInfo.IsServerCore) -and (Test-Path -LiteralPath $aiSidecarPath)) {
            try { Start-Process -FilePath 'notepad.exe' -ArgumentList ('"' + $aiSidecarPath + '"') -ErrorAction SilentlyContinue | Out-Null } catch {}
        }
    }

    Set-TerminalProgress -State 1 -Percent 100
    Write-Host ''
    Write-Host '============================================================================' -ForegroundColor Cyan
    Write-Host ' Diagnostic run complete.' -ForegroundColor Green
    Write-Host '============================================================================' -ForegroundColor Cyan
    $exitCode = 0
} catch {
    Set-TerminalProgress -State 2 -Percent 100
    Write-Host ''
    Write-Host ('[ERROR] Unhandled diagnostic error: ' + $_.Exception.Message) -ForegroundColor Red
    if ($null -ne $_.InvocationInfo) {
        Write-Host ('        At line ' + $_.InvocationInfo.ScriptLineNumber + ': ' + $_.InvocationInfo.Line.Trim()) -ForegroundColor DarkYellow
    }
    $exitCode = 1
} finally {
    # Runs on success, on error and on Ctrl+C. Order: stop the transcript, restore QuickEdit, leave the
    # no-scroll buffer and replay the whole session into normal scrollback (Exit-SessionGuards), THEN wait
    # for ENTER/ESC in the normal buffer so the operator can scroll up and copy text before the window closes.
    if ($script:TranscriptActive) {
        try { Stop-Transcript | Out-Null } catch {}
        $script:TranscriptActive = $false
    }
    Exit-SessionGuards
    if (Test-IsInteractiveSession) {
        Wait-ToolkitExitKey -PausedFlagPath $env:TOOLKIT_PAUSED_FLAG
    }
}

exit $exitCode

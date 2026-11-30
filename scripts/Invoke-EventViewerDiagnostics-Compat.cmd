@echo off
setlocal EnableExtensions DisableDelayedExpansion
:: ============================================================================
:: Windows Event Viewer & System Diagnostics Toolkit (Compat - 24H2 & Older)
:: File    : Invoke-EventViewerDiagnostics-Compat.cmd
:: Version : 2.4.0
:: Target  : Windows 10 (1507-22H2), Windows 11 (21H2-24H2 & LTSC 2024),
::           Windows Server 2016-2025 Desktop Experience & Server Core
::           (OS Build <= 26100)
:: Note    : For Windows 11 25H2 and newer (Build 26200+), use
::           Invoke-EventViewerDiagnostics.cmd
:: Runtime : PowerShell 7.x (pwsh.exe) Auto-Detect -> Windows PowerShell 5.0/5.1
::           Set-StrictMode -Version 2.0 | Pass /ForcePS5 for Windows PowerShell 5.x
:: ============================================================================

:: ----------------------------------------------------------------------------
:: 0. CAPTURE SCRIPT PATHS & CLI FLAGS SAFELY (DELAYED EXPANSION DISABLED)
:: ----------------------------------------------------------------------------
set "EVD_VERSION=2.4.0"
set "EVD_EDITION=Compat-24H2AndOlder"
set "SCRIPT_PATH=%~f0"
set "SCRIPT_DIR=%~dp0"

set "SYS_DIR=%SystemRoot%\System32"
if defined PROCESSOR_ARCHITEW6432 set "SYS_DIR=%SystemRoot%\Sysnative"

set "PS5_EXE=%SYS_DIR%\WindowsPowerShell\v1.0\powershell.exe"
set "PS_EXE="
set "PS_ENGINE=WindowsPowerShell5.x"
set "FORCE_PS5=0"
set "EVD_NONINTERACTIVE=0"
set "EVD_SKIP_WT_PROMPT=0"
set "EVD_NO_LOG=0"
set "EVD_NO_SCROLL=0"
set "EVD_ALL_TIME=0"
set "EVD_DETAIL_LEVEL="

:PARSE_ARGS
if "%~1"=="" goto ARGS_DONE
if /I "%~1"=="/ForcePS5" set "FORCE_PS5=1"
if /I "%~1"=="-ForcePS5" set "FORCE_PS5=1"
if /I "%~1"=="/NonInteractive" set "EVD_NONINTERACTIVE=1"
if /I "%~1"=="-NonInteractive" set "EVD_NONINTERACTIVE=1"
if /I "%~1"=="/NoWT" set "EVD_SKIP_WT_PROMPT=1"
if /I "%~1"=="-NoWT" set "EVD_SKIP_WT_PROMPT=1"
if /I "%~1"=="/NoLog" set "EVD_NO_LOG=1"
if /I "%~1"=="-NoLog" set "EVD_NO_LOG=1"
if /I "%~1"=="/NoScroll" set "EVD_NO_SCROLL=1"
if /I "%~1"=="-NoScroll" set "EVD_NO_SCROLL=1"
if /I "%~1"=="/AllTime" set "EVD_ALL_TIME=1"
if /I "%~1"=="-AllTime" set "EVD_ALL_TIME=1"
if /I "%~1"=="/Level1" set "EVD_DETAIL_LEVEL=1"
if /I "%~1"=="-Level1" set "EVD_DETAIL_LEVEL=1"
if /I "%~1"=="/Level2" set "EVD_DETAIL_LEVEL=2"
if /I "%~1"=="-Level2" set "EVD_DETAIL_LEVEL=2"
if /I "%~1"=="/Level3" set "EVD_DETAIL_LEVEL=3"
if /I "%~1"=="-Level3" set "EVD_DETAIL_LEVEL=3"
shift
goto PARSE_ARGS
:ARGS_DONE

if "%FORCE_PS5%"=="0" (
    if exist "%ProgramFiles%\PowerShell\7\pwsh.exe" (
        set "PS_EXE=%ProgramFiles%\PowerShell\7\pwsh.exe"
        set "PS_ENGINE=PowerShell7"
    )
)
if not defined PS_EXE (
    set "PS_EXE=%PS5_EXE%"
    set "PS_ENGINE=WindowsPowerShell5.x"
)

:: Lock PATH and CWD to System32 to prevent untrusted CWD/PATH binary hijacking
set "PATH=%SYS_DIR%;%SystemRoot%\System32;%SystemRoot%;%SystemRoot%\System32\Wbem;%SystemRoot%\System32\WindowsPowerShell\v1.0"
cd /d "%SystemRoot%\System32" >nul 2>&1

if not exist "%PS_EXE%" (
    echo [ERROR] PowerShell executable not found at: %PS_EXE%
    if /I not "%EVD_NONINTERACTIVE%"=="1" pause
    exit /b 9009
)

:: ----------------------------------------------------------------------------
:: 1. ADMINISTRATOR PRIVILEGE CHECK (INDEPENDENT OF LANMANSERVER SERVICE)
:: ----------------------------------------------------------------------------
set "IS_ADMIN=0"
"%SYS_DIR%\fltmc.exe" >nul 2>&1
if "%ERRORLEVEL%"=="0" set "IS_ADMIN=1"
if "%IS_ADMIN%"=="1" goto ADMIN_OK

"%SYS_DIR%\whoami.exe" /groups 2>nul | "%SYS_DIR%\findstr.exe" /C:"S-1-5-16-12288" >nul 2>&1
if "%ERRORLEVEL%"=="0" set "IS_ADMIN=1"
if "%IS_ADMIN%"=="1" goto ADMIN_OK

echo [WARNING] This script was NOT launched as Administrator.
echo           Administrator privileges are required to export Event Viewer
echo           .evtx logs via wevtutil, inspect Kernel-Power / BugCheck / WHEA
echo           events, query storage reliability counters, Windows RE status,
echo           Secure Boot 2023 servicing state, PnP errors, crash dumps, and
echo           CBS.log / dism.log.
echo.
if /I "%EVD_NONINTERACTIVE%"=="1" (
    echo [ABORTED] Non-interactive session lacks Administrator privileges.
    exit /b 1
)
"%SYS_DIR%\choice.exe" /C YN /T 60 /D Y /N /M "Elevate to Administrator via User Account Control (UAC) now? [Y/N] (Defaults to Yes in 60s): "
if not "%ERRORLEVEL%"=="1" (
    echo.
    echo [ABORTED] Elevation declined or timed out. Right-click the script and
    echo           select "Run as administrator" ^(or launch from an elevated prompt^).
    pause
    exit /b 1
)
"%PS_EXE%" -NoProfile -ExecutionPolicy Bypass -Command ^
  "Set-StrictMode -Version 2.0; try { if (-not [Environment]::UserInteractive) { exit 2 }; $a = New-Object System.Collections.Generic.List[string]; if ($env:FORCE_PS5 -eq '1') { $a.Add('/ForcePS5') }; if ($env:EVD_NO_LOG -eq '1') { $a.Add('/NoLog') }; if ($env:EVD_SKIP_WT_PROMPT -eq '1') { $a.Add('/NoWT') }; if ($env:EVD_NO_SCROLL -eq '1') { $a.Add('/NoScroll') }; if ($env:EVD_ALL_TIME -eq '1') { $a.Add('/AllTime') }; if ($env:EVD_DETAIL_LEVEL -in @('1','2','3')) { $a.Add('/Level' + $env:EVD_DETAIL_LEVEL) }; $p = @{ FilePath = $env:SCRIPT_PATH; WorkingDirectory = ($env:SystemRoot + '\System32'); Verb = 'RunAs' }; if ($a.Count -gt 0) { $p['ArgumentList'] = ($a.ToArray() -join ' ') }; Start-Process @p; exit 0 } catch { exit 1 }"
if not "%ERRORLEVEL%"=="0" (
    echo [ERROR] UAC elevation was cancelled, unavailable ^(e.g. Server Core^), or failed.
    pause
    exit /b 1
)
exit /b 0

:ADMIN_OK

:: ----------------------------------------------------------------------------
:: 2. OPTIONAL WINDOWS TERMINAL CHECK ($env:WT_SESSION, 15s DEFAULT YES)
:: ----------------------------------------------------------------------------
if defined WT_SESSION goto WT_CHECK_DONE
if /I "%EVD_SKIP_WT_PROMPT%"=="1" goto WT_CHECK_DONE
if /I "%EVD_NONINTERACTIVE%"=="1" goto WT_CHECK_DONE

set "WT_EXE="
if exist "%LOCALAPPDATA%\Microsoft\WindowsApps\wt.exe" set "WT_EXE=%LOCALAPPDATA%\Microsoft\WindowsApps\wt.exe"
if not defined WT_EXE if exist "%ProgramFiles%\Windows Terminal\wt.exe" set "WT_EXE=%ProgramFiles%\Windows Terminal\wt.exe"
if not defined WT_EXE goto WT_CHECK_DONE

"%SYS_DIR%\choice.exe" /C YN /T 15 /D Y /N /M "Windows Terminal detected. Switch to Windows Terminal for taskbar progress? [Y/N] (Defaults to Yes in 15s): "
if errorlevel 2 goto WT_CHECK_DONE

set "WT_EXTRA=/NoWT"
if "%FORCE_PS5%"=="1" set "WT_EXTRA=%WT_EXTRA% /ForcePS5"
if "%EVD_NO_LOG%"=="1" set "WT_EXTRA=%WT_EXTRA% /NoLog"
if "%EVD_NO_SCROLL%"=="1" set "WT_EXTRA=%WT_EXTRA% /NoScroll"
if "%EVD_ALL_TIME%"=="1" set "WT_EXTRA=%WT_EXTRA% /AllTime"
if "%EVD_DETAIL_LEVEL%"=="1" set "WT_EXTRA=%WT_EXTRA% /Level1"
if "%EVD_DETAIL_LEVEL%"=="2" set "WT_EXTRA=%WT_EXTRA% /Level2"
if "%EVD_DETAIL_LEVEL%"=="3" set "WT_EXTRA=%WT_EXTRA% /Level3"
set "WT_TITLE=Windows Event Viewer Diagnostics (Compat)"
"%SYS_DIR%\cmd.exe" /c start "" "%WT_EXE%" -w new new-tab --title "%WT_TITLE%" "%SYS_DIR%\cmd.exe" /c ""%SCRIPT_PATH%" %WT_EXTRA%" >nul 2>&1
if "%ERRORLEVEL%"=="0" exit /b 0
echo [INFO] Unable to launch Windows Terminal; continuing in current console host.

:WT_CHECK_DONE

title Windows Event Viewer ^& System Diagnostics Toolkit [Compat 24H2 ^& Older] (v%EVD_VERSION% - %PS_ENGINE%)

:: ----------------------------------------------------------------------------
:: 3. IN-MEMORY POWERSHELL PAYLOAD LOADER (ZERO TEMP .PS1 FILES)
:: ----------------------------------------------------------------------------
"%PS_EXE%" -NoProfile -ExecutionPolicy Bypass -Command ^
  "$p=$env:SCRIPT_PATH;$lines=[System.IO.File]::ReadAllLines($p,[System.Text.Encoding]::ASCII);$m='#'+'===PS1_START===';$idx=[Array]::IndexOf($lines,$m);if($idx -lt 0){Write-Error 'Embedded payload marker not found.';exit 99};$code=($lines[($idx+1)..($lines.Length-1)] -join [Environment]::NewLine);& ([ScriptBlock]::Create($code))"
set "PS_EXIT=%ERRORLEVEL%"

if not "%PS_EXIT%"=="0" (
    echo.
    echo [WARN] Diagnostic toolkit exited with code %PS_EXIT%.
)
if /I not "%EVD_NONINTERACTIVE%"=="1" (
    echo.
    echo Press any key to close this window...
    pause >nul
)
exit /b %PS_EXIT%

#===PS1_START===
Set-StrictMode -Version 2.0
$global:ProgressPreference = 'SilentlyContinue'
$VerbosePreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'

# ============================================================================
# MODULE 1: SESSION-ONLY WIN32 GUARDS, ALTERNATE BUFFER & TERMINAL PROGRESS
# ============================================================================
$script:Win32Loaded = $false
$script:HasConsoleMode = $false
$script:ConsoleInputHandle = [IntPtr]::Zero
$script:OriginalConsoleMode = [uint32]0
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
    if ($env:EVD_NO_SCROLL -eq '1') {
        try {
            if ([Environment]::UserInteractive -and (-not [Console]::IsOutputRedirected)) {
                [Console]::Write(([char]27 + '[?1049h'))
                $script:AltBufferActive = $true
            }
        } catch {
            $script:AltBufferActive = $false
        }
    }
    if (-not $script:Win32Loaded) { return }

    try {
        $flags = [uint32]([Win32ConsoleGuard]::ES_CONTINUOUS -bor [Win32ConsoleGuard]::ES_SYSTEM_REQUIRED)
        $prev = [Win32ConsoleGuard]::SetThreadExecutionState($flags)
        if ($prev -ne 0) {
            $script:SleepGuardActive = $true
        }
    } catch {
        $script:SleepGuardActive = $false
    }

    try {
        $hIn = [Win32ConsoleGuard]::GetStdHandle([Win32ConsoleGuard]::STD_INPUT_HANDLE)
        $invalidHandle = New-Object System.IntPtr(-1)
        if ($hIn -ne [IntPtr]::Zero -and $hIn -ne $invalidHandle) {
            $mode = [uint32]0
            if ([Win32ConsoleGuard]::GetConsoleMode($hIn, [ref]$mode)) {
                $script:ConsoleInputHandle = $hIn
                $script:OriginalConsoleMode = $mode
                $clearQuickEditMask = [uint32]([uint32]::MaxValue -bxor [Win32ConsoleGuard]::ENABLE_QUICK_EDIT_MODE)
                $newMode = [uint32](([uint32]$mode -band $clearQuickEditMask) -bor [Win32ConsoleGuard]::ENABLE_EXTENDED_FLAGS)
                if ([Win32ConsoleGuard]::SetConsoleMode($hIn, $newMode)) {
                    $script:HasConsoleMode = $true
                }
            }
        }
    } catch {
        $script:HasConsoleMode = $false
    }
}

function Exit-SessionGuards {
    Set-TerminalProgress -State 0 -Percent 0
    if ($script:AltBufferActive) {
        try { [Console]::Write(([char]27 + '[?1049l')) } catch {}
        $script:AltBufferActive = $false
    }
    if (-not $script:Win32Loaded) { return }

    if ($script:HasConsoleMode) {
        try {
            $restoreMode = [uint32]([uint32]$script:OriginalConsoleMode -bor [Win32ConsoleGuard]::ENABLE_EXTENDED_FLAGS)
            [void][Win32ConsoleGuard]::SetConsoleMode($script:ConsoleInputHandle, $restoreMode)
        } catch {}
        $script:HasConsoleMode = $false
    }

    if ($script:SleepGuardActive) {
        try {
            [void][Win32ConsoleGuard]::SetThreadExecutionState([Win32ConsoleGuard]::ES_CONTINUOUS)
        } catch {}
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
    # Prevent Windows PowerShell 5.0/5.1 ErrorActionPreference=Stop from throwing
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
        HostTerminal      = $(if ($script:IsWindowsTerminal) { 'Windows Terminal' } else { 'conhost.exe' })
        ContextSource     = $contextSource
    }
}

function Get-DetailedSystemProfile {
    $manufacturer = 'Unknown'
    $model = 'Unknown'
    $totalRamGB = 0.0
    $freeRamGB = 0.0
    $ramFreePct = 0.0
    $biosVersion = 'Unknown'
    $biosDate = ''
    $cpuSummary = 'Unknown'
    $logicalDisks = New-Object System.Collections.Generic.List[object]
    $gpuAdapters = New-Object System.Collections.Generic.List[object]
    $pendingReasons = New-Object System.Collections.Generic.List[string]
    $stoppedAutoSvcs = New-Object System.Collections.Generic.List[object]

    try {
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
        $manufacturer = [string](Get-SafeProperty -InputObject $cs -PropertyName 'Manufacturer' -DefaultValue 'Unknown')
        $model = [string](Get-SafeProperty -InputObject $cs -PropertyName 'Model' -DefaultValue 'Unknown')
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

    # Read-only official Windows Pending Reboot markers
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
            if ($null -ne $pfro -and (Get-ItemCount @($pfro)) -gt 0) {
                $pendingReasons.Add('SessionManager\PendingFileRenameOperations (' + (Get-ItemCount @($pfro)) + ' entries)')
            }
        }
    } catch {}

    # Stopped Automatic-start services (excluding DelayedAutoStart and common trigger/one-shot services)
    $benignStopped = @('MapsBroker', 'sppsvc', 'WbioSrvc', 'RemoteRegistry', 'edgeupdate', 'gupdate', 'TrustedInstaller', 'UsoSvc', 'WaaSMedicSvc', 'DoSvc', 'CDPSvc', 'OneSyncSvc', 'clr_optimization_v4.0.30319_32', 'clr_optimization_v4.0.30319_64')
    try {
        [object[]]$svcs = @(Get-CimInstance -ClassName Win32_Service -Filter "StartMode='Auto' AND State<>'Running'" -ErrorAction Stop)
        foreach ($s in $svcs) {
            $sName = [string](Get-SafeProperty -InputObject $s -PropertyName 'Name' -DefaultValue '')
            if ($sName -in $benignStopped) { continue }
            $delayed = [bool](Get-SafeProperty -InputObject $s -PropertyName 'DelayedAutoStart' -DefaultValue $false)
            if ($delayed) { continue }
            $stoppedAutoSvcs.Add([PSCustomObject]@{
                Name        = $sName
                DisplayName = [string](Get-SafeProperty -InputObject $s -PropertyName 'DisplayName' -DefaultValue '')
                State       = [string](Get-SafeProperty -InputObject $s -PropertyName 'State' -DefaultValue '')
                ExitCode    = [string](Get-SafeProperty -InputObject $s -PropertyName 'ExitCode' -DefaultValue '')
            })
        }
    } catch {}

    return [PSCustomObject]@{
        Manufacturer        = $manufacturer.Trim()
        Model               = $model.Trim()
        BiosVersion         = $biosVersion.Trim()
        BiosDate            = $biosDate
        CpuSummary          = $cpuSummary
        TotalRamGB          = $totalRamGB
        FreeRamGB           = $freeRamGB
        RamFreePct          = $ramFreePct
        LogicalDisks        = @($logicalDisks.ToArray())
        GpuAdapters         = @($gpuAdapters.ToArray())
        PendingReboot       = ((Get-ItemCount $pendingReasons) -gt 0)
        PendingReasons      = @($pendingReasons.ToArray())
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
    $choiceExe = Join-Path $env:SystemRoot 'System32\choice.exe'
    if (-not (Test-Path -LiteralPath $choiceExe)) {
        return $DefaultChoice
    }
    # Pipe choice.exe output to Out-Host so its prompt text never pollutes the return pipeline
    & $choiceExe /C $Choices /T $TimeoutSeconds /D $DefaultChoice /N /M $Prompt | Out-Host
    $code = $LASTEXITCODE
    if ($code -ge 1 -and $code -le $Choices.Length) {
        return $Choices.Substring($code - 1, 1)
    }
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

    if ($EventId -in @(41, 1001, 6008, 18, 7, 129, 1102) -or ($Level -eq 1) -or
        ($prov -match '(?i)WER-SystemErrorReporting|BugCheck|BitLocker') -or
        ($msg -match '(?i)bugcheck|machine check|unrecoverable|bad block|reset to device')) {
        return [PSCustomObject]@{ Score = 5; Tier = 'CRITICAL'; Label = '5/5 [CRITICAL]' }
    }
    if ($EventId -in @(11, 51, 55, 153, 17, 19, 20, 47, 1000, 1002, 104, 1801, 4625, 4719, 4740, 7000, 7001, 7023, 7031, 7034, 1116, 1117) -or
        ($Level -eq 2) -or ($prov -match '(?i)Kernel-PnP|Display|nvlddmkm|amdkmdag|igfx|Netwtw|DriverFrameworks|WHEA-Logger')) {
        return [PSCustomObject]@{ Score = 4; Tier = 'HIGH'; Label = '4/5 [HIGH]' }
    }
    if ($EventId -in @(1074, 1795, 1796, 1808) -or ($Level -eq 3)) {
        return [PSCustomObject]@{ Score = 3; Tier = 'MEDIUM'; Label = '3/5 [MEDIUM]' }
    }
    return [PSCustomObject]@{ Score = 2; Tier = 'LOW'; Label = '2/5 [LOW]' }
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
    if ($prov -eq 'Microsoft-Windows-Security-SPP' -and $Level -ge 3) { return $true }
    if ($prov -eq 'Microsoft-Windows-Kernel-General' -and $EventId -in @(1, 12, 13) -and $Level -ge 4) { return $true }
    if ($msg -match '(?i)application-specific permission settings do not grant Local Activation') { return $true }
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
        if (-not [string]::IsNullOrEmpty($eid) -and $script:CommonErrorTranslations.ContainsKey($eid)) {
            $val = $script:CommonErrorTranslations[$eid]
            if ($seen.Add($val)) { $lines.Add($val) }
        }
        foreach ($m in @([regex]::Matches($msg, '(?i)0x[0-9a-f]{8}'))) {
            $hx = '0x' + $m.Value.Substring(2).ToUpperInvariant()
            foreach ($k in $script:CommonErrorTranslations.Keys) {
                if ($k.StartsWith('0x') -and ($k.ToUpperInvariant() -eq $hx)) {
                    $val = $script:CommonErrorTranslations[$k]
                    if ($seen.Add($val)) { $lines.Add($val) }
                }
            }
        }
    }
    if ((Get-ItemCount $lines) -gt 0) {
        Write-Host '[INFO] Terminal-Only Error Reference (not added to raw CSV):' -ForegroundColor DarkCyan
        foreach ($ln in $lines) {
            Write-Host ('  -> ' + $ln) -ForegroundColor Cyan
        }
        Write-Host ''
    }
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
            if (-not [string]::IsNullOrEmpty([string]$name)) {
                [void]$set.Add([string]$name)
            }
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
        $rawResult = @(Get-WinEvent -FilterHashtable $effectiveFilter -ErrorAction Stop)
        return @($rawResult)
    } catch {
        $fqid = [string]$_.FullyQualifiedErrorId
        $msg = [string]$_.Exception.Message
        if ($fqid -like '*NoMatchingEventsFound*' -or $msg -like '*No events were found*') {
            return @()
        }
        if ($effectiveFilter.ContainsKey('ProviderName')) {
            $provList = @($effectiveFilter['ProviderName'])
            if ((Get-ItemCount $provList) -gt 1 -and ($fqid -like '*LogsAndProvidersDontOverlap*' -or $msg -like '*do not write events*')) {
                $merged = New-Object System.Collections.Generic.List[object]
                foreach ($singleProv in $provList) {
                    $subFilter = @{}
                    foreach ($k in $effectiveFilter.Keys) { $subFilter[$k] = $effectiveFilter[$k] }
                    $subFilter['ProviderName'] = [string]$singleProv
                    try {
                        foreach ($ev in @(Get-WinEvent -FilterHashtable $subFilter -ErrorAction Stop)) {
                            $merged.Add($ev)
                        }
                    } catch {}
                }
                return @($merged.ToArray())
            }
        }
        if ($null -ne $Notes) {
            $logLabel = $(if ($effectiveFilter.ContainsKey('LogName')) { [string]$effectiveFilter['LogName'] } else { 'Unknown' })
            $Notes.Add("Get-WinEvent query note ($logLabel): $msg")
        }
        return @()
    }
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
    $levelDisplay = [string](Get-SafeProperty -InputObject $EventRecord -PropertyName 'LevelDisplayName' -DefaultValue '')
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
    Write-Host '[BUNDLE 1/3] Exporting portable .evtx channels (wevtutil epl + wevtutil al)...' -ForegroundColor Cyan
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
            $manifest.Add([PSCustomObject]@{
                Channel = $ch; Enabled = 'NotPresent'; ExportExitCode = $glRes.ExitCode; ArchiveExitCode = ''; SizeMB = 0; Status = 'Skipped-NotPresent'
            })
            continue
        }

        [object[]]$enabledLine = @($glRes.Output | Where-Object { $_ -match '^\s*enabled\s*:' } | Select-Object -First 1)
        $isEnabled = 'Unknown'
        if ((Get-ItemCount $enabledLine) -gt 0) {
            $isEnabled = (([string]$enabledLine[0] -split ':', 2)[1]).Trim()
        }

        $eplRes = Invoke-NativeCommand -FilePath $wevtutil -Arguments @('epl', $ch, $outEvtx, '/ow:true')
        if ($eplRes.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $outEvtx)) {
            $errText = ($eplRes.Output -join ' ').Trim()
            if ($isEnabled -eq 'false') {
                Write-Host ('  - [SKIP] ' + $ch + ' (channel disabled and has no active log file)') -ForegroundColor DarkGray
                $manifest.Add([PSCustomObject]@{
                    Channel = $ch; Enabled = $isEnabled; ExportExitCode = $eplRes.ExitCode; ArchiveExitCode = ''; SizeMB = 0; Status = 'Skipped-Disabled'
                })
            } else {
                Write-Host ('  - [WARN] Failed to export ' + $ch + ' (exit ' + $eplRes.ExitCode + ')') -ForegroundColor Yellow
                if ($null -ne $Notes) { $Notes.Add("wevtutil epl failed for $ch (exit $($eplRes.ExitCode)): $errText") }
                $manifest.Add([PSCustomObject]@{
                    Channel = $ch; Enabled = $isEnabled; ExportExitCode = $eplRes.ExitCode; ArchiveExitCode = ''; SizeMB = 0; Status = 'ExportFailed'
                })
            }
            continue
        }

        $alRes = Invoke-NativeCommand -FilePath $wevtutil -Arguments @('al', $outEvtx)
        $sizeBytes = (Get-Item -LiteralPath $outEvtx).Length
        $sizeMB = [math]::Round($sizeBytes / 1MB, 2)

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
            Channel         = $ch
            Enabled         = $isEnabled
            ExportExitCode  = $eplRes.ExitCode
            ArchiveExitCode = $alRes.ExitCode
            SizeMB          = $sizeMB
            Status          = $status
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
    $fs = $null
    $sr = $null
    try {
        $shareFlags = [System.IO.FileShare]([System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete)
        $fs = New-Object System.IO.FileStream($SourcePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, $shareFlags)
        $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8, $true)
        while (-not $sr.EndOfStream) {
            $line = $sr.ReadLine()
            if ([string]::IsNullOrEmpty($ContainsFilter) -or ($line.IndexOf($ContainsFilter, [System.StringComparison]::Ordinal) -ge 0)) {
                if ($queue.Count -ge $TailLines) {
                    [void]$queue.Dequeue()
                }
                $queue.Enqueue($line)
            }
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
    if ($ExportFiles -and -not [string]::IsNullOrWhiteSpace($CompDir)) {
        Write-Host '[BUNDLE 2/3] Collecting companion hardware, reliability, PnP, WinRE, Secure Boot, dumps & servicing logs...' -ForegroundColor Cyan
        [void](New-Item -ItemType Directory -Path $CompDir -Force)
    } else {
        Write-Host '[COMPANION] Collecting hardware, reliability, PnP, WinRE, Secure Boot, dumps & servicing telemetry for AI report...' -ForegroundColor Cyan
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
    if ($ExportFiles -and -not [string]::IsNullOrWhiteSpace($CompDir)) {
        $storageCsv = Join-Path $CompDir 'storage_reliability_counters.csv'
        if ((Get-ItemCount $storageRows) -gt 0) {
            $storageRows | Export-Csv -LiteralPath $storageCsv -NoTypeInformation -Encoding UTF8
        } else {
            $storageHeader = '"DeviceId","FriendlyName","MediaType","BusType","HealthStatus","OperationalStatus","SizeGB","CounterStatus","Temperature","TemperatureMax","Wear","PowerOnHours","ReadErrorsTotal","ReadErrorsUncorrected","WriteErrorsTotal","WriteErrorsUncorrected","ReadLatencyMax","WriteLatencyMax","FlushLatencyMax","StartStopCycleCount","LoadUnloadCycleCount"'
            [System.IO.File]::WriteAllText($storageCsv, ($storageHeader + [Environment]::NewLine), [System.Text.Encoding]::UTF8)
        }
    }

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
    if ($ExportFiles -and -not [string]::IsNullOrWhiteSpace($CompDir)) {
        $racCsv = Join-Path $CompDir 'reliability_records.csv'
        if ((Get-ItemCount $racSorted) -gt 0) {
            $racSorted | Export-Csv -LiteralPath $racCsv -NoTypeInformation -Encoding UTF8
        } else {
            [System.IO.File]::WriteAllText($racCsv, ('"TimeGenerated","SourceName","ProductName","EventId","Message"' + [Environment]::NewLine), [System.Text.Encoding]::UTF8)
        }
    }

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
    if ($ExportFiles -and -not [string]::IsNullOrWhiteSpace($CompDir)) {
        $pnpCsv = Join-Path $CompDir 'pnp_device_errors.csv'
        if ($pnpCount -gt 0) {
            $pnpRows | Export-Csv -LiteralPath $pnpCsv -NoTypeInformation -Encoding UTF8
        } else {
            [System.IO.File]::WriteAllText($pnpCsv, ('"Status","Class","FriendlyName","InstanceId","ProblemCode","Present"' + [Environment]::NewLine), [System.Text.Encoding]::UTF8)
        }
    }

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
    if ($ExportFiles -and -not [string]::IsNullOrWhiteSpace($CompDir)) {
        $hfCsv = Join-Path $CompDir 'installed_hotfixes.csv'
        if ((Get-ItemCount $hfSorted) -gt 0) {
            $hfSorted | Export-Csv -LiteralPath $hfCsv -NoTypeInformation -Encoding UTF8
        } else {
            [System.IO.File]::WriteAllText($hfCsv, ('"HotFixID","Description","InstalledOn","Caption"' + [Environment]::NewLine), [System.Text.Encoding]::UTF8)
        }
    }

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
    if ($ExportFiles -and -not [string]::IsNullOrWhiteSpace($CompDir)) {
        $dumpCsv = Join-Path $CompDir 'crash_dump_inventory.csv'
        if ($dumpCount -gt 0) {
            $dumpSorted | Export-Csv -LiteralPath $dumpCsv -NoTypeInformation -Encoding UTF8
        } else {
            [System.IO.File]::WriteAllText($dumpCsv, ('"DumpType","Name","FullPath","SizeMB","CreationTime","LastWriteTime"' + [Environment]::NewLine), [System.Text.Encoding]::UTF8)
        }
    }

    # 8. CBS.log [SR] tail & dism.log tail
    Set-TerminalProgress -State 1 -Percent 94
    $cbsSrc = Join-Path $env:SystemRoot 'Logs\CBS\CBS.log'
    $cbsDst = $(if ($ExportFiles -and -not [string]::IsNullOrWhiteSpace($CompDir)) { Join-Path $CompDir 'cbs_sr_tail.txt' } else { '' })
    $cbsRes = Read-SharedLogTail -SourcePath $cbsSrc -DestPath $cbsDst -ContainsFilter '[SR]' -TailLines 500
    if ($cbsRes.Found -and $cbsRes.Note -eq 'OK') {
        Write-Host ('  - [OK]   CBS.log [SR] Tail            : ' + $cbsRes.LinesWritten + ' line(s) captured') -ForegroundColor Green
    } else {
        Write-Host ('  - [INFO] CBS.log [SR] Tail            : ' + $cbsRes.Note) -ForegroundColor DarkGray
        if ($null -ne $Notes) { $Notes.Add('CBS.log tail: ' + $cbsRes.Note) }
    }

    $dismSrc = Join-Path $env:SystemRoot 'Logs\DISM\dism.log'
    $dismDst = $(if ($ExportFiles -and -not [string]::IsNullOrWhiteSpace($CompDir)) { Join-Path $CompDir 'dism_log_tail.txt' } else { '' })
    $dismRes = Read-SharedLogTail -SourcePath $dismSrc -DestPath $dismDst -ContainsFilter '' -TailLines 500
    if ($dismRes.Found -and $dismRes.Note -eq 'OK') {
        Write-Host ('  - [OK]   dism.log Tail                : ' + $dismRes.LinesWritten + ' line(s) captured') -ForegroundColor Green
    } else {
        Write-Host ('  - [INFO] dism.log Tail                : ' + $dismRes.Note) -ForegroundColor DarkGray
        if ($null -ne $Notes) { $Notes.Add('dism.log tail: ' + $dismRes.Note) }
    }
    Write-Host ''

    return [PSCustomObject]@{
        StorageRows = @($storageRows.ToArray())
        RacRows     = $racSorted
        PnpRows     = @($pnpRows.ToArray())
        HotfixRows  = $hfSorted
        WinReLines  = @($winreLines.ToArray())
        SecureBoot  = $sbObj
        DumpRows    = $dumpSorted
        CbsResult   = $cbsRes
        DismResult  = $dismRes
    }
}

# ============================================================================
# MODULE 7: UNIFIED MAXIMUM-DETAIL AI DIAGNOSTIC REPORT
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

    [object[]]$evList = @()
    if ($null -ne $Triage -and $null -ne $Triage.Events) { $evList = @($Triage.Events) }
    $statsMap = $(if ($null -ne $Triage -and $null -ne $Triage.Stats) { $Triage.Stats } else { [ordered]@{} })
    [object[]]$topProvs = $(if ($null -ne $Triage -and $null -ne $Triage.TopProviders) { @($Triage.TopProviders) } else { @() })
    $suppressedCount = [int](Get-SafeProperty -InputObject $Triage -PropertyName 'SuppressedNoiseCount' -DefaultValue 0)

    $critCount = 0; $errCount = 0; $warnCount = 0; $infoCount = 0
    foreach ($evItem in $evList) {
        $lv = [string](Get-SafeProperty -InputObject $evItem -PropertyName 'Level' -DefaultValue '')
        if ($lv -match '^(1|Critical|Level 1)$') { $critCount++ }
        elseif ($lv -match '^(2|Error|Level 2)$') { $errCount++ }
        elseif ($lv -match '^(3|Warning|Level 3)$') { $warnCount++ }
        else { $infoCount++ }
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
    [string[]]$winreLines = @($CompanionData.WinReLines)

    $unhealthyDisks = New-Object System.Collections.Generic.List[string]
    foreach ($sd in $storageRows) {
        $hs = [string](Get-SafeProperty -InputObject $sd -PropertyName 'HealthStatus' -DefaultValue '')
        $ru = [string](Get-SafeProperty -InputObject $sd -PropertyName 'ReadErrorsUncorrected' -DefaultValue '')
        $wu = [string](Get-SafeProperty -InputObject $sd -PropertyName 'WriteErrorsUncorrected' -DefaultValue '')
        $wr = [string](Get-SafeProperty -InputObject $sd -PropertyName 'Wear' -DefaultValue '')
        $ruInt = 0; $wuInt = 0; $wrInt = 0
        [void][int]::TryParse($ru, [ref]$ruInt)
        [void][int]::TryParse($wu, [ref]$wuInt)
        [void][int]::TryParse($wr, [ref]$wrInt)
        if (($hs -and $hs -notmatch '(?i)^(Healthy|OK)$') -or $ruInt -gt 0 -or $wuInt -gt 0 -or $wrInt -ge 80) {
            $unhealthyDisks.Add(([string]$sd.FriendlyName + ' (Health=' + $hs + ', Wear=' + $wr + ', UncorrR=' + $ru + ', UncorrW=' + $wu + ')'))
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
        $critFlags++; $suspects.Add('Hardware/WHEA errors detected (' + $wheaCount + ' priority fault(s)).')
        '[CRITICAL] ' + $wheaCount + ' WHEA priority hardware error(s)'
    } else { '[OK]       0 WHEA hardware errors' }

    $dumpCount = Get-ItemCount $dumpRows
    $sc2 = if ($kpCount -gt 0 -or $dumpCount -gt 0) {
        if ($kpCount -gt 0) { $critFlags++ } else { $warnFlags++ }
        $suspects.Add('Crash/Shutdown activity: ' + $kpCount + ' Kernel-Power/BugCheck/6008 event(s) and ' + $dumpCount + ' crash dump file(s).')
        $(if ($kpCount -gt 0) { '[CRITICAL] ' } else { '[WARN]     ' }) + $kpCount + ' Crash/Power event(s) | ' + $dumpCount + ' dump file(s)'
    } else { '[OK]       0 Crash/Power events | 0 crash dumps' }

    $sc3 = if ($storCount -gt 0 -or (Get-ItemCount $unhealthyDisks) -gt 0 -or (Get-ItemCount $lowSpaceDrives) -gt 0) {
        $warnFlags++
        if ($storCount -gt 0) { $suspects.Add('Storage/NVMe/NTFS priority errors detected (' + $storCount + ' event(s)).') }
        if ((Get-ItemCount $unhealthyDisks) -gt 0) { $suspects.Add('SMART/Storage health alert: ' + ($unhealthyDisks -join '; ')) }
        if ((Get-ItemCount $lowSpaceDrives) -gt 0) { $suspects.Add('Low disk free space (<10%): ' + ($lowSpaceDrives -join ', ')) }
        '[WARN]     StorageEvents=' + $storCount + ' | SmartAlerts=' + (Get-ItemCount $unhealthyDisks) + ' | LowSpaceDrives=' + (Get-ItemCount $lowSpaceDrives)
    } else { '[OK]       0 Storage priority errors | SMART Healthy | Disk space OK' }

    $sc4 = if ($appCount -gt 0) {
        $warnFlags++; $suspects.Add('Application crashes or hangs detected (' + $appCount + ' event(s)).')
        '[WARN]     ' + $appCount + ' App crash/hang event(s)'
    } else { '[OK]       0 App crashes/hangs' }

    $sc5 = if ($wuCount -gt 0 -or $setupCount -gt 0) {
        $warnFlags++; $suspects.Add('Windows Update/Setup servicing issues: WU=' + $wuCount + ', Setup=' + $setupCount + '.')
        '[WARN]     WU Warn/Err=' + $wuCount + ' | Setup Warn/Err=' + $setupCount
    } else { '[OK]       0 Windows Update / Setup errors' }

    $sbNeedsAttention = $false
    $sbErrInt = 0
    [void][int]::TryParse($sbError, [ref]$sbErrInt)
    if ($sbStatus -match '(?i)^(Failed|PendingReboot|Error)$' -or $sbErrInt -ne 0 -or $sbEnabled -eq '0' -or ($sbStatus -eq 'NotStarted' -and $sbCapable -eq '0')) {
        $sbNeedsAttention = $true
    }
    $sc6 = if ($sbNeedsAttention) {
        $warnFlags++; $suspects.Add('Secure Boot 2023 servicing requires attention: Enabled=' + $sbEnabled + ', Status=' + $sbStatus + ', Capable=' + $sbCapable + ', Error=' + $sbError + '.')
        '[WARN]     Enabled=' + $sbEnabled + ' | Status=' + $sbStatus + ' | Capable=' + $sbCapable + ' | Error=' + $sbError + ' | TPM-WMI=' + $tpmCount
    } else { '[OK]       Enabled=' + $sbEnabled + ' | Status=' + $sbStatus + ' | Capable=' + $sbCapable + ' | TPM-WMI=' + $tpmCount }

    $pnpCount = Get-ItemCount $pnpRows
    $sc7 = if ($pnpCount -gt 0) {
        $warnFlags++; $suspects.Add('PnP device error(s) detected: ' + $pnpCount + ' device(s) in Error/Degraded state.')
        '[WARN]     ' + $pnpCount + ' PnP device(s) in Error/Degraded state'
    } else { '[OK]       0 PnP device errors' }

    $sc8 = if (($sysErrTotal + $appErrTotal) -gt 0) {
        if ($sysErrTotal -ge 50 -or $appErrTotal -ge 50) {
            $warnFlags++; $suspects.Add('High general Critical/Error volume: System=' + $sysErrTotal + ', Application=' + $appErrTotal + '.')
            '[WARN]     System Crit/Err=' + $sysErrTotal + ' | Application Crit/Err=' + $appErrTotal
        } else {
            '[INFO]     System Crit/Err=' + $sysErrTotal + ' | Application Crit/Err=' + $appErrTotal
        }
    } else { '[OK]       0 System / Application Critical or Error events' }

    $stoppedSvcCount = Get-ItemCount $SystemProfile.StoppedAutoServices
    $sc9 = if ($SystemProfile.PendingReboot -or $stoppedSvcCount -gt 0) {
        if ($SystemProfile.PendingReboot) { $warnFlags++; $suspects.Add('Pending reboot detected: ' + ($SystemProfile.PendingReasons -join ', ')) }
        if ($stoppedSvcCount -gt 0) { $warnFlags++; $suspects.Add($stoppedSvcCount.ToString() + ' automatic-start service(s) are currently stopped.') }
        '[WARN]     PendingReboot=' + $SystemProfile.PendingReboot + ' | StoppedAutoServices=' + $stoppedSvcCount
    } else { '[OK]       No pending reboot | All monitored automatic services running' }

    $overallBanner = if ($critFlags -gt 0) { 'CRITICAL ISSUES FOUND (' + $critFlags + ' Critical, ' + $warnFlags + ' Warning)' }
                     elseif ($warnFlags -gt 0) { 'ATTENTION NEEDED (' + $warnFlags + ' Warning)' }
                     else { 'HEALTHY (All Priority Checks Passed)' }

    $lbSum = $(if ($script:CurrentAllTime) { 'All Time (entire retained log history)' } else { ($LookbackHours.ToString() + ' hours (since ' + $Since.ToString('yyyy-MM-dd HH:mm:ss') + ')') })
    $triagedEventCount = Get-ItemCount $evList

    $aiSb = New-Object System.Text.StringBuilder
    [void]$aiSb.AppendLine('================================================================================')
    [void]$aiSb.AppendLine('WINDOWS EVENT VIEWER & SYSTEM DIAGNOSTICS - FULL AI FORENSIC REPORT')
    [void]$aiSb.AppendLine('OVERALL SYSTEM HEALTH : ' + $overallBanner)
    [void]$aiSb.AppendLine('COMPUTER / WINDOW     : ' + $env:COMPUTERNAME + ' | ' + $lbSum)
    [void]$aiSb.AppendLine('GENERATED             : ' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss zzz') + ' | Toolkit ' + $env:EVD_EDITION + ' v' + $env:EVD_VERSION)
    [void]$aiSb.AppendLine('================================================================================')
    [void]$aiSb.AppendLine('')
    [void]$aiSb.AppendLine('AI_INSTRUCTIONS: Perform a deep root-cause diagnosis using ALL 14 sections below.')
    [void]$aiSb.AppendLine('Correlate SECTION 0 (Scorecard & Suspects), SECTION 1 (Hardware/Disk/GPU/Reboot/Services),')
    [void]$aiSb.AppendLine('SECTION 3-5 (Providers, Rated Event Signatures, Chronological Timeline), and SECTION 6-13')
    [void]$aiSb.AppendLine('(SMART Counters, PnP Errors, Crash Dumps, WinRE/SecureBoot 2023, Reliability Monitor,')
    [void]$aiSb.AppendLine('Hotfixes, CBS/DISM errors). Provide prioritized, exact remediation commands for ' + $HostInfo.Caption + '.')
    [void]$aiSb.AppendLine('')

    # SECTION 0
    [void]$aiSb.AppendLine('[SECTION 0: SYSTEM HEALTH SCORECARD & TOP ROOT-CAUSE SUSPECTS]')
    [void]$aiSb.AppendLine('  1. Hardware / WHEA       : ' + $sc1)
    [void]$aiSb.AppendLine('  2. Crashes / Dumps       : ' + $sc2)
    [void]$aiSb.AppendLine('  3. Disk / SMART / Space  : ' + $sc3)
    [void]$aiSb.AppendLine('  4. App Crashes / Hangs   : ' + $sc4)
    [void]$aiSb.AppendLine('  5. Windows Update / Setup: ' + $sc5)
    [void]$aiSb.AppendLine('  6. Secure Boot 2023 / TPM: ' + $sc6)
    [void]$aiSb.AppendLine('  7. PnP Device Errors     : ' + $sc7)
    [void]$aiSb.AppendLine('  8. General Sys/App Errors: ' + $sc8)
    [void]$aiSb.AppendLine('  9. Reboot / Auto Services: ' + $sc9)
    [void]$aiSb.AppendLine('')
    [void]$aiSb.AppendLine('Top Root-Cause Suspects:')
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

    # SECTION 1
    [void]$aiSb.AppendLine('[SECTION 1: SYSTEM, HARDWARE, DISK SPACE, GPU & PENDING REBOOT CONTEXT]')
    [void]$aiSb.AppendLine('Computer Name     : ' + $env:COMPUTERNAME)
    [void]$aiSb.AppendLine('OS Caption        : ' + $HostInfo.Caption + ' | Release=' + $HostInfo.ReleaseDisplay + ' | InstallType=' + $HostInfo.InstallationType)
    [void]$aiSb.AppendLine('OS Build / Arch   : ' + $HostInfo.Version + ' (Build ' + $HostInfo.FullBuild + ', ' + $HostInfo.Architecture + ', ServerCore=' + $HostInfo.IsServerCore + ', Source=' + $HostInfo.ContextSource + ')')
    [void]$aiSb.AppendLine('PowerShell / Host : ' + $env:PS_ENGINE + ' (' + $HostInfo.PowerShellVersion + ') | Console=' + $HostInfo.HostTerminal)
    [void]$aiSb.AppendLine('Last Boot / Uptime: ' + $(if ($null -ne $HostInfo.LastBootUpTime) { [string]$HostInfo.LastBootUpTime } else { 'Unknown' }) + ' | Uptime=' + $HostInfo.UptimeHours + 'h')
    [void]$aiSb.AppendLine('Hardware Model    : ' + $SystemProfile.Manufacturer + ' ' + $SystemProfile.Model)
    [void]$aiSb.AppendLine('BIOS / UEFI       : ' + $SystemProfile.BiosVersion + $(if ($SystemProfile.BiosDate) { ' (' + $SystemProfile.BiosDate + ')' } else { '' }))
    [void]$aiSb.AppendLine('Processor         : ' + $SystemProfile.CpuSummary)
    [void]$aiSb.AppendLine('Memory (RAM)      : Total=' + $SystemProfile.TotalRamGB + ' GB | Free=' + $SystemProfile.FreeRamGB + ' GB (' + $SystemProfile.RamFreePct + '% free)')
    [void]$aiSb.AppendLine('Pending Reboot    : ' + $(if ($SystemProfile.PendingReboot) { 'YES (' + ($SystemProfile.PendingReasons -join '; ') + ')' } else { 'No' }))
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
    [void]$aiSb.AppendLine('Stopped Automatic-Start Services (non-delayed):')
    if ($stoppedSvcCount -eq 0) {
        [void]$aiSb.AppendLine('  (None)')
    } else {
        foreach ($ss in @($SystemProfile.StoppedAutoServices | Select-Object -First 30)) {
            [void]$aiSb.AppendLine('  - ' + $ss.Name + ' (' + $ss.DisplayName + ') | State=' + $ss.State + ' | ExitCode=' + $ss.ExitCode)
        }
    }
    [void]$aiSb.AppendLine('')

    # SECTION 2
    [void]$aiSb.AppendLine('[SECTION 2: EXECUTIVE EVENT COUNTS, SEVERITY BREAKDOWN & NOISE FILTERING]')
    [void]$aiSb.AppendLine('Total Triaged Rows       : ' + $triagedEventCount)
    [void]$aiSb.AppendLine('Severity Breakdown       : Critical=' + $critCount + ' | Error=' + $errCount + ' | Warning=' + $warnCount + ' | Info/Other=' + $infoCount)
    [void]$aiSb.AppendLine('Benign Noise Suppressed  : ' + $suppressedCount + ' (DCOM 10016 Local Activation / SPP informational noise)')
    foreach ($k in $statsMap.Keys) {
        [void]$aiSb.AppendLine('  - ' + $k + ': ' + $statsMap[$k])
    }
    [void]$aiSb.AppendLine('')

    # SECTION 3
    [void]$aiSb.AppendLine('[SECTION 3: TOP RECURRING CRITICAL & ERROR PROVIDERS]')
    if ((Get-ItemCount $topProvs) -eq 0) {
        [void]$aiSb.AppendLine('  (No Critical or Error providers recorded in System or Application logs.)')
    } else {
        foreach ($tp in $topProvs) {
            [void]$aiSb.AppendLine('  - [' + $tp.LogName + '] ' + $tp.ProviderName + ' : ' + $tp.CriticalErrorCount + ' Critical/Error event(s)')
        }
    }
    [void]$aiSb.AppendLine('')

    # SECTION 4
    [void]$aiSb.AppendLine('[SECTION 4: RATED & DEDUPLICATED EVENT SIGNATURES (IMPORTANCE DESC, THEN COUNT DESC)]')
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
            $maxRating = '2/5 [LOW]'
            foreach ($it in $items) {
                $sc = [int](Get-SafeProperty -InputObject $it -PropertyName 'ImportanceScore' -DefaultValue 2)
                if ($sc -gt $maxScore) {
                    $maxScore = $sc
                    $maxRating = [string](Get-SafeProperty -InputObject $it -PropertyName 'ImportanceRating' -DefaultValue '2/5 [LOW]')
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
        $maxSig = $(if ($script:DetailLevel -ge 3) { 250 } elseif ($script:DetailLevel -eq 2) { 150 } else { 75 })
        $sigMsgLimit = $(if ($script:DetailLevel -ge 3) { 0 } else { 2000 })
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
            $recLatest = [string](Get-SafeProperty -InputObject $firstEv -PropertyName 'RecordId' -DefaultValue '')
            $recEarliest = [string](Get-SafeProperty -InputObject $lastEv -PropertyName 'RecordId' -DefaultValue '')

            [void]$aiSb.AppendLine('--- SIGNATURE #' + $rank + ' | ' + $sig.ImportanceRating + ' | ' + $gCat + ' | ' + $gLvl + ' | Count=' + $sig.Count + ' ---')
            [void]$aiSb.AppendLine('Log / Provider : ' + $gLog + ' | ' + $gPrv + ' | EventID=' + $gId + ' | RecordIds=' + $recLatest + '..' + $recEarliest)
            [void]$aiSb.AppendLine('TimeSpan       : Latest=' + $gTs1 + ' | Earliest=' + $gTs2)

            $seenMsgs = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
            $sampleNum = 0
            foreach ($evSample in $grpItems) {
                $mClean = (([string](Get-SafeProperty -InputObject $evSample -PropertyName 'Message' -DefaultValue '')) -replace '\r?\n', ' ' -replace '\s+', ' ').Trim()
                if ([string]::IsNullOrWhiteSpace($mClean)) { $mClean = '(No formatted message text; inspect evtx/)' }
                if ($seenMsgs.Add($mClean)) {
                    $sampleNum++
                    $mOut = $mClean
                    if ($sigMsgLimit -gt 0 -and $mOut.Length -gt $sigMsgLimit) {
                        $mOut = $mOut.Substring(0, $sigMsgLimit) + '... [truncated]'
                    }
                    $sTs = [string](Get-SafeProperty -InputObject $evSample -PropertyName 'TimeCreated' -DefaultValue '')
                    [void]$aiSb.AppendLine('Sample #' + $sampleNum + ' [' + $sTs + ']: ' + $mOut)
                    if ($sampleNum -ge 3) { break }
                }
            }
        }
    }
    [void]$aiSb.AppendLine('')

    # SECTION 5
    [void]$aiSb.AppendLine('[SECTION 5: TRUE CHRONOLOGICAL EVENT TIMELINE (NEWEST FIRST)]')
    if ($triagedEventCount -eq 0) {
        [void]$aiSb.AppendLine('  (No triaged events in selected window.)')
    } else {
        [object[]]$chronoEvents = @($evList | Sort-Object -Property @{ Expression = { $t = [string]$_.TimeCreated; if ($t -eq 'Unknown') { '0000-00-00 00:00:00' } else { $t } }; Descending = $true })
        $maxTl = $(if ($script:DetailLevel -ge 3) { 250 } elseif ($script:DetailLevel -eq 2) { 120 } else { 50 })
        $tlMsgLimit = $(if ($script:DetailLevel -ge 3) { 1000 } else { 500 })
        $tlShown = 0
        foreach ($evItem in $chronoEvents) {
            $tlShown++
            if ($tlShown -gt $maxTl) {
                [void]$aiSb.AppendLine('... (' + ($triagedEventCount - $maxTl) + ' older event(s) omitted; see priority_event_triage.csv)')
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
            if ($tMsg.Length -gt $tlMsgLimit) { $tMsg = $tMsg.Substring(0, $tlMsgLimit) + '...' }
            [void]$aiSb.AppendLine($tTs + ' | ' + $tRat + ' | ' + $tCat + ' | ' + $tLvl + ' | ID=' + $tId + ' | Rec=' + $tRec + ' | ' + $tLog + ' | ' + $tPrv + ' | ' + $tMsg)
        }
    }
    [void]$aiSb.AppendLine('')

    # SECTION 6
    [void]$aiSb.AppendLine('[SECTION 6: STORAGE & SMART RELIABILITY COUNTERS]')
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

    # SECTION 7
    [void]$aiSb.AppendLine('[SECTION 7: PNP DEVICES IN ERROR OR DEGRADED STATE]')
    if ($pnpCount -eq 0) {
        [void]$aiSb.AppendLine('  (None - all PnP devices healthy.)')
    } else {
        foreach ($pd in $pnpRows) {
            [void]$aiSb.AppendLine('  - [' + $pd.Status + '] ' + $pd.FriendlyName + ' | Class=' + $pd.Class + ' | ProblemCode=' + $pd.ProblemCode + ' | Present=' + $pd.Present + ' | InstanceId=' + $pd.InstanceId)
        }
    }
    [void]$aiSb.AppendLine('')

    # SECTION 8
    [void]$aiSb.AppendLine('[SECTION 8: CRASH DUMP INVENTORY (METADATA ONLY)]')
    if ($dumpCount -eq 0) {
        [void]$aiSb.AppendLine('  (No Minidump or MEMORY.DMP files found.)')
    } else {
        foreach ($dm in $dumpRows) {
            [void]$aiSb.AppendLine('  - [' + $dm.DumpType + '] ' + $dm.Name + ' | Size=' + $dm.SizeMB + ' MB | Created=' + $dm.CreationTime + ' | Modified=' + $dm.LastWriteTime + ' | Path=' + $dm.FullPath)
        }
    }
    [void]$aiSb.AppendLine('')

    # SECTION 9
    [void]$aiSb.AppendLine('[SECTION 9: WINDOWS RE & SECURE BOOT 2023 SERVICING TELEMETRY]')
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

    # SECTION 10
    [void]$aiSb.AppendLine('[SECTION 10: RELIABILITY MONITOR HISTORY (WIN32_RELIABILITYRECORDS)]')
    $racCount = Get-ItemCount $racRows
    if ($racCount -eq 0) {
        [void]$aiSb.AppendLine('  (No Reliability Monitor records in selected lookback window.)')
    } else {
        [void]$aiSb.AppendLine('Total Reliability Records in Window: ' + $racCount)
        $maxRac = $(if ($script:DetailLevel -ge 3) { 80 } else { 40 })
        foreach ($rr in @($racRows | Select-Object -First $maxRac)) {
            $rm = $rr.Message
            if ($rm.Length -gt 300) { $rm = $rm.Substring(0, 300) + '...' }
            [void]$aiSb.AppendLine('  - ' + $rr.TimeGenerated + ' | ' + $rr.SourceName + ' | Product=' + $rr.ProductName + ' | ID=' + $rr.EventId + ' | ' + $rm)
        }
        if ($racCount -gt $maxRac) {
            [void]$aiSb.AppendLine('  ... (' + ($racCount - $maxRac) + ' additional reliability record(s) in companion/reliability_records.csv)')
        }
    }
    [void]$aiSb.AppendLine('')

    # SECTION 11
    [void]$aiSb.AppendLine('[SECTION 11: RECENT INSTALLED HOTFIXES / PATCH BASELINE]')
    $hfCount = Get-ItemCount $hfRows
    if ($hfCount -eq 0) {
        [void]$aiSb.AppendLine('  (No hotfixes enumerated.)')
    } else {
        [void]$aiSb.AppendLine('Total Installed Hotfixes: ' + $hfCount + ' (showing latest 30)')
        foreach ($hf in @($hfRows | Select-Object -First 30)) {
            [void]$aiSb.AppendLine('  - ' + $hf.HotFixID + ' | InstalledOn=' + $hf.InstalledOn + ' | ' + $hf.Description)
        }
    }
    [void]$aiSb.AppendLine('')

    # SECTION 12
    [void]$aiSb.AppendLine('[SECTION 12: CBS.LOG [SR] & DISM.LOG ERROR / REPAIR HIGHLIGHTS]')
    [string[]]$cbsLines = @($CompanionData.CbsResult.Lines)
    [string[]]$cbsAlerts = @($cbsLines | Where-Object { $_ -match '(?i)Cannot repair|Hashes for file member|corrupt|failed|error|0x800|Repairing|Repaired' })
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
    [string[]]$dismAlerts = @($dismLines | Where-Object { $_ -match '(?i)\bError\b|Failed|0x800|Corrupt|Warning' })
    [void]$aiSb.AppendLine('dism.log Tail (' + (Get-ItemCount $dismLines) + ' lines scanned, ' + (Get-ItemCount $dismAlerts) + ' highlight line(s)):')
    if ((Get-ItemCount $dismAlerts) -gt 0) {
        foreach ($dl in @($dismAlerts | Select-Object -Last 40)) {
            [void]$aiSb.AppendLine('  ' + $dl)
        }
    } elseif ((Get-ItemCount $dismLines) -gt 0) {
        [void]$aiSb.AppendLine('  (No DISM error/warning keywords found; showing last 10 lines:)')
        foreach ($dl in @($dismLines | Select-Object -Last 10)) {
            [void]$aiSb.AppendLine('  ' + $dl)
        }
    } else {
        [void]$aiSb.AppendLine('  (' + $CompanionData.DismResult.Note + ')')
    }
    [void]$aiSb.AppendLine('')

    # SECTION 13
    [void]$aiSb.AppendLine('[SECTION 13: EVTX EXPORT MANIFEST & COLLECTION NOTES]')
    if ((Get-ItemCount $EvtxManifest) -eq 0) {
        [void]$aiSb.AppendLine('EVTX Export: Not requested in this export mode (Mode 2 - CSV + AI Report only).')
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
    [System.IO.File]::WriteAllText($PrimaryOutputPath, $aiReportText, [System.Text.Encoding]::UTF8)
    if (-not [string]::IsNullOrWhiteSpace($SecondaryOutputPath)) {
        try { [System.IO.File]::WriteAllText($SecondaryOutputPath, $aiReportText, [System.Text.Encoding]::UTF8) } catch {}
    }

    return [PSCustomObject]@{
        OverallBanner = $overallBanner
        CritFlags     = $critFlags
        WarnFlags     = $warnFlags
        CritCount     = $critCount
        ErrCount      = $errCount
        WarnCount     = $warnCount
        ReportBytes   = $aiReportText.Length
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
    Write-Host '[BUNDLE 3/3] Packaging portable diagnostic archive (Compress-Archive / .NET ZipFile / tar.exe)...' -ForegroundColor Cyan

    # Guard against Windows PowerShell 5.0/5.1 .NET 4.x ZipArchive 2 GB per-file limit
    $maxSafeBytes = [int64]1932735283
    [object[]]$oversized = @(Get-ChildItem -LiteralPath $StagingDir -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Length -ge $maxSafeBytes })
    $tarExe = Join-Path $env:SystemRoot 'System32\tar.exe'
    $zipped = $false

    if ((Get-ItemCount $oversized) -eq 0) {
        $hasCompressCmdlet = ($null -ne (Get-Command -Name 'Compress-Archive' -ErrorAction SilentlyContinue))
        if ($hasCompressCmdlet) {
            try {
                if (Test-Path -LiteralPath $ZipPath) {
                    Remove-Item -LiteralPath $ZipPath -Force -ErrorAction Stop
                }
                [string[]]$childPaths = @(Get-ChildItem -LiteralPath $StagingDir -Force | Select-Object -ExpandProperty FullName)
                if ((Get-ItemCount $childPaths) -eq 0) {
                    throw 'Staging directory is empty.'
                }
                Compress-Archive -LiteralPath $childPaths -DestinationPath $ZipPath -CompressionLevel Optimal -Force -ErrorAction Stop
                if (Test-Path -LiteralPath $ZipPath) {
                    $zipped = $true
                }
            } catch {
                if ($null -ne $Notes) { $Notes.Add('Compress-Archive fell back to .NET ZipFile: ' + $_.Exception.Message) }
                if (Test-Path -LiteralPath $ZipPath) {
                    Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue
                }
            }
        } else {
            if ($null -ne $Notes) { $Notes.Add('Compress-Archive cmdlet unavailable; using .NET System.IO.Compression.ZipFile fallback.') }
        }

        # Compatibility fallback: .NET Framework 4.5+ System.IO.Compression.ZipFile (covers Server 2016 / Win10 1507-1709 / PS 5.0)
        if (-not $zipped) {
            try {
                if (Test-Path -LiteralPath $ZipPath) {
                    Remove-Item -LiteralPath $ZipPath -Force -ErrorAction Stop
                }
                Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
                [System.IO.Compression.ZipFile]::CreateFromDirectory($StagingDir, $ZipPath, [System.IO.Compression.CompressionLevel]::Optimal, $false)
                if (Test-Path -LiteralPath $ZipPath) {
                    $zipped = $true
                    Write-Host '[INFO] Packaged diagnostic archive via .NET ZipFile compatibility fallback.' -ForegroundColor Cyan
                }
            } catch {
                if ($null -ne $Notes) { $Notes.Add('.NET ZipFile fallback failed: ' + $_.Exception.Message) }
                if (Test-Path -LiteralPath $ZipPath) {
                    Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue
                }
            }
        }
    } else {
        $names = ($oversized | ForEach-Object { $_.Name + ' (' + [math]::Round($_.Length / 1GB, 2) + ' GB)' }) -join ', '
        if (Test-Path -LiteralPath $tarExe) {
            if ($null -ne $Notes) { $Notes.Add("Large file(s) detected ($names); routing archive creation through inbox tar.exe to bypass PS 5.x 2 GB limit.") }
            Write-Host ('  - [INFO] Large file(s) detected; using inbox tar.exe for ZIP64 packaging: ' + $names) -ForegroundColor Cyan
        } else {
            $msg = "Skipped ZIP compression because file(s) approach/exceed PS 5.x 2 GB limit and tar.exe is not present on this OS: $names"
            if ($null -ne $Notes) { $Notes.Add($msg) }
            Write-Host ('[WARN] ' + $msg) -ForegroundColor Yellow
            Write-Host ('[INFO] Uncompressed diagnostic folder retained at: ' + $StagingDir) -ForegroundColor Cyan
            return [PSCustomObject]@{ Zipped = $false; OutputPath = $StagingDir }
        }
    }

    # Optional tar.exe fallback (available on Windows 10 1803+, Windows 11, Server 2019-2025)
    if (-not $zipped -and (Test-Path -LiteralPath $tarExe)) {
        if (Test-Path -LiteralPath $ZipPath) {
            Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue
        }
        $tarRes = Invoke-NativeCommand -FilePath $tarExe -Arguments @('-a', '-c', '-f', $ZipPath, '-C', $StagingDir, '.')
        if ($tarRes.ExitCode -eq 0 -and (Test-Path -LiteralPath $ZipPath)) {
            $zipped = $true
            Write-Host '[INFO] Packaged diagnostic archive via inbox System32\tar.exe.' -ForegroundColor Cyan
        } else {
            $tarErr = ($tarRes.Output -join ' ').Trim()
            if ($null -ne $Notes) { $Notes.Add("tar.exe packaging failed (exit $($tarRes.ExitCode)): $tarErr") }
            if (Test-Path -LiteralPath $ZipPath) {
                Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue
            }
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
            $script:TranscriptPath = Join-Path $logDir ('Invoke-EventViewerDiagnostics-Compat_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.log')
            Start-Transcript -LiteralPath $script:TranscriptPath -Force | Out-Null
            $script:TranscriptActive = $true
        } catch {
            $notes.Add('Default transcript logging could not start: ' + $_.Exception.Message)
            $script:TranscriptActive = $false
        }
    }

    Write-Host '============================================================================' -ForegroundColor Cyan
    Write-Host (' Windows Event Viewer & System Diagnostics Toolkit [Compat] (v' + $env:EVD_VERSION + ')') -ForegroundColor White
    Write-Host ' Target: Win 11 <=24H2 / Win 10 / Server 2016-2025 | Runtime: PS 7.x / 5.0-5.1' -ForegroundColor Gray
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

    if ($hostInfo.BuildInt -ge 26200 -and -not $hostInfo.IsServer) {
        $warnMsg = 'Detected ' + $hostInfo.Caption + ' (Build ' + $hostInfo.FullBuild + '). This compatibility script targets Windows 11 24H2 and older / Windows 10 / Windows Server 2016-2025 (Build <= 26100). For Windows 11 25H2+ (Build 26200+), use Invoke-EventViewerDiagnostics.cmd.'
        Write-Host ('[WARN] ' + $warnMsg) -ForegroundColor Yellow
        Write-Host '       Continuing safely with full compatibility layers enabled.' -ForegroundColor Gray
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
        Write-Host ('Triaged CSV Rows  : ' + $triagedEventCount + ' (Crit=' + $aiResult.CritCount + ', Err=' + $aiResult.ErrCount + ', Warn=' + $aiResult.WarnCount + ')')
        Write-Host ('[EXPORT] Full AI Report saved (' + [math]::Round($aiResult.ReportBytes / 1KB, 1) + ' KB): ' + $aiSidecarPath) -ForegroundColor Green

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
        $aiSidecarPath = Join-Path (Split-Path -Parent $zipPath) ('AI_Noteworthy_Events_Report_' + $env:COMPUTERNAME + '_' + $stamp + '.txt')
        $aiResult = Write-UnifiedAiDiagnosticReport -Triage $triage -HostInfo $hostInfo -SystemProfile $systemProfile -CompanionData $compData -EvtxManifest $evtxManifest -Since $since -LookbackHours $lookbackHours -Notes $notes -PrimaryOutputPath $aiStagingPath -SecondaryOutputPath $aiSidecarPath

        Write-Host ''
        Write-Host ('Overall Health    : ' + $aiResult.OverallBanner) -ForegroundColor $(if ($aiResult.CritFlags -gt 0) { 'Red' } elseif ($aiResult.WarnFlags -gt 0) { 'Yellow' } else { 'Green' })
        Write-Host ('Triaged CSV Rows  : ' + $triagedEventCount + ' (Crit=' + $aiResult.CritCount + ', Err=' + $aiResult.ErrCount + ', Warn=' + $aiResult.WarnCount + ')')
        Write-Host ('[EXPORT] Full AI Report saved (' + [math]::Round($aiResult.ReportBytes / 1KB, 1) + ' KB): ' + $aiSidecarPath) -ForegroundColor Green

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
    if ($script:TranscriptActive) {
        try { Stop-Transcript | Out-Null } catch {}
        $script:TranscriptActive = $false
    }
    Exit-SessionGuards
}

exit $exitCode

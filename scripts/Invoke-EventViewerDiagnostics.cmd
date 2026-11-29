@echo off
setlocal EnableExtensions DisableDelayedExpansion
:: ============================================================================
:: Windows Event Viewer & System Diagnostics Toolkit (Main - 25H2 & Newer)
:: File    : Invoke-EventViewerDiagnostics.cmd
:: Version : 2.1.0
:: Target  : Windows 11 25H2 and Newer (OS Build 26200+)
:: Note    : For Windows 11 24H2 & older, Windows 10, or Windows Server
::           2016-2025 (Build <= 26100), use Invoke-EventViewerDiagnostics-Compat.cmd
:: Runtime : Windows PowerShell 5.1 (Set-StrictMode -Version 2.0) + CMD
:: ============================================================================

:: ----------------------------------------------------------------------------
:: 0. CAPTURE SCRIPT PATHS SAFELY (DELAYED EXPANSION DISABLED FOR '!' SAFETY)
:: ----------------------------------------------------------------------------
set "SCRIPT_PATH=%~f0"
set "SCRIPT_DIR=%~dp0"
set "EVD_VERSION=2.1.0"
set "EVD_EDITION=Main-25H2Plus"

:: Resolve true 64-bit system directory (handles WOW64 32-bit cmd on 64-bit OS)
set "SYS_DIR=%SystemRoot%\System32"
if defined PROCESSOR_ARCHITEW6432 set "SYS_DIR=%SystemRoot%\Sysnative"
set "PS_EXE=%SYS_DIR%\WindowsPowerShell\v1.0\powershell.exe"

:: Parse optional CLI flags (e.g. /NonInteractive, /NoWT)
:PARSE_ARGS
if "%~1"=="" goto ARGS_DONE
if /I "%~1"=="/NonInteractive" set "EVD_NONINTERACTIVE=1"
if /I "%~1"=="-NonInteractive" set "EVD_NONINTERACTIVE=1"
if /I "%~1"=="/NoWT" set "EVD_SKIP_WT_PROMPT=1"
if /I "%~1"=="-NoWT" set "EVD_SKIP_WT_PROMPT=1"
shift
goto PARSE_ARGS
:ARGS_DONE

:: Lock PATH and CWD to System32 to prevent untrusted CWD/PATH binary hijacking
set "PATH=%SYS_DIR%;%SystemRoot%\System32;%SystemRoot%;%SystemRoot%\System32\Wbem;%SystemRoot%\System32\WindowsPowerShell\v1.0"
cd /d "%SystemRoot%\System32" >nul 2>&1

if not exist "%PS_EXE%" (
    echo [ERROR] Windows PowerShell was not found at: %PS_EXE%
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
echo           events, query storage reliability counters, Quick Machine Recovery,
echo           Secure Boot 2023 servicing state, PnP errors, crash dumps, and
echo           CBS.log / dism.log.
echo.
if /I "%EVD_NONINTERACTIVE%"=="1" (
    echo [ABORTED] Non-interactive session lacks Administrator privileges.
    exit /b 1
)
"%SYS_DIR%\choice.exe" /C YN /T 60 /D N /N /M "Elevate to Administrator via User Account Control (UAC) now? [Y/N] (Defaults to No in 60s): "
if not "%ERRORLEVEL%"=="1" (
    echo.
    echo [ABORTED] Elevation declined or timed out. Right-click the script and
    echo           select "Run as administrator" ^(or launch from an elevated prompt^).
    pause
    exit /b 1
)
"%PS_EXE%" -NoProfile -ExecutionPolicy Bypass -Command ^
  "Set-StrictMode -Version 2.0; try { if (-not [Environment]::UserInteractive) { exit 2 }; $p = @{ FilePath = $env:SCRIPT_PATH; WorkingDirectory = ($env:SystemRoot + '\System32'); Verb = 'RunAs' }; if ($env:EVD_SKIP_WT_PROMPT -eq '1') { $p['ArgumentList'] = '/NoWT' }; Start-Process @p } catch { exit 1 }"
if not "%ERRORLEVEL%"=="0" (
    echo [ERROR] UAC elevation was cancelled, unavailable, or failed.
    pause
    exit /b 1
)
exit /b 0

:ADMIN_OK

:: ----------------------------------------------------------------------------
:: 2. OPTIONAL WINDOWS TERMINAL CHECK ($env:WT_SESSION, 20s DEFAULT NO)
:: ----------------------------------------------------------------------------
if defined WT_SESSION goto WT_CHECK_DONE
if /I "%EVD_SKIP_WT_PROMPT%"=="1" goto WT_CHECK_DONE
if /I "%EVD_NONINTERACTIVE%"=="1" goto WT_CHECK_DONE

set "WT_EXE="
if exist "%LOCALAPPDATA%\Microsoft\WindowsApps\wt.exe" set "WT_EXE=%LOCALAPPDATA%\Microsoft\WindowsApps\wt.exe"
if not defined WT_EXE if exist "%ProgramFiles%\Windows Terminal\wt.exe" set "WT_EXE=%ProgramFiles%\Windows Terminal\wt.exe"
if not defined WT_EXE goto WT_CHECK_DONE

"%SYS_DIR%\choice.exe" /C YN /T 20 /D N /N /M "Windows Terminal detected. Switch to Windows Terminal for taskbar progress? [Y/N] (Defaults to No in 20s): "
if not "%ERRORLEVEL%"=="1" goto WT_CHECK_DONE

"%PS_EXE%" -NoProfile -ExecutionPolicy Bypass -Command ^
  "Set-StrictMode -Version 2.0; try { $q = [char]34; $cmd = $env:SystemRoot + '\System32\cmd.exe'; $wtArgs = '-w new new-tab --title ' + $q + 'Windows Event Viewer Diagnostics (25H2+)' + $q + ' ' + $q + $cmd + $q + ' /c ' + $q + $q + $env:SCRIPT_PATH + $q + ' /NoWT' + $q; Start-Process -FilePath $env:WT_EXE -ArgumentList $wtArgs -WorkingDirectory ($env:SystemRoot + '\System32'); exit 0 } catch { exit 1 }"
if "%ERRORLEVEL%"=="0" exit /b 0
echo [INFO] Unable to launch Windows Terminal; continuing in current console host.

:WT_CHECK_DONE

title Windows Event Viewer ^& System Diagnostics Toolkit [25H2+] (v%EVD_VERSION%)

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
$ErrorActionPreference = 'Stop'

# ============================================================================
# MODULE 1: SESSION-ONLY WIN32 GUARDS & WINDOWS TERMINAL OSC 9;4 PROGRESS
# ============================================================================
$script:Win32Loaded = $false
$script:HasConsoleMode = $false
$script:ConsoleInputHandle = [IntPtr]::Zero
$script:OriginalConsoleMode = [uint32]0
$script:SleepGuardActive = $false
$script:IsWindowsTerminal = (-not [string]::IsNullOrEmpty($env:WT_SESSION))

function Initialize-Win32Interop {
    if ($script:Win32Loaded) { return }
    $typeName = 'EvdWin32SessionGuard'
    if ($null -ne ($typeName -as [type])) {
        $script:Win32Loaded = $true
        return
    }
    $csCode = @'
using System;
using System.Runtime.InteropServices;

public static class EvdWin32SessionGuard {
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
    if (-not $script:Win32Loaded) { return }

    # Prevent idle sleep for current thread only (zero power-plan/registry edits)
    try {
        $flags = [uint32]([EvdWin32SessionGuard]::ES_CONTINUOUS -bor [EvdWin32SessionGuard]::ES_SYSTEM_REQUIRED)
        $prev = [EvdWin32SessionGuard]::SetThreadExecutionState($flags)
        if ($prev -ne 0) {
            $script:SleepGuardActive = $true
        }
    } catch {
        $script:SleepGuardActive = $false
    }

    # Disable QuickEdit mode for current session only so accidental clicks do not pause output
    try {
        $hIn = [EvdWin32SessionGuard]::GetStdHandle([EvdWin32SessionGuard]::STD_INPUT_HANDLE)
        $invalidHandle = New-Object System.IntPtr(-1)
        if ($hIn -ne [IntPtr]::Zero -and $hIn -ne $invalidHandle) {
            $mode = [uint32]0
            if ([EvdWin32SessionGuard]::GetConsoleMode($hIn, [ref]$mode)) {
                $script:ConsoleInputHandle = $hIn
                $script:OriginalConsoleMode = $mode
                $clearQuickEditMask = [uint32]([uint32]::MaxValue -bxor [EvdWin32SessionGuard]::ENABLE_QUICK_EDIT_MODE)
                $newMode = [uint32](([uint32]$mode -band $clearQuickEditMask) -bor [EvdWin32SessionGuard]::ENABLE_EXTENDED_FLAGS)
                if ([EvdWin32SessionGuard]::SetConsoleMode($hIn, $newMode)) {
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
    if (-not $script:Win32Loaded) { return }

    if ($script:HasConsoleMode) {
        try {
            $restoreMode = [uint32]([uint32]$script:OriginalConsoleMode -bor [EvdWin32SessionGuard]::ENABLE_EXTENDED_FLAGS)
            [void][EvdWin32SessionGuard]::SetConsoleMode($script:ConsoleInputHandle, $restoreMode)
        } catch {
            # Best-effort restore
        }
        $script:HasConsoleMode = $false
    }

    if ($script:SleepGuardActive) {
        try {
            [void][EvdWin32SessionGuard]::SetThreadExecutionState([EvdWin32SessionGuard]::ES_CONTINUOUS)
        } catch {
            # Best-effort restore
        }
        $script:SleepGuardActive = $false
    }
}

# ============================================================================
# MODULE 2: STRICTMODE-SAFE HELPERS, NATIVE RUNNER & ENVIRONMENT CONTEXT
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
        }
    } catch {
        $cv = $null
    }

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
        LastBootUpTime    = $lastBoot
        UptimeHours       = $uptimeHours
        PowerShellVersion = $psVer
        HostTerminal      = $(if ($script:IsWindowsTerminal) { 'Windows Terminal' } else { 'conhost.exe' })
        ContextSource     = $contextSource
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
    & $choiceExe /C $Choices /T $TimeoutSeconds /D $DefaultChoice /N /M $Prompt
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
        [Parameter(Mandatory = $true)]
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
                $Notes.Add("Script directory was not writable; output redirected to: $cleanDir")
                Write-Host ("[WARN] Script directory is not writable; saving output to: " + $cleanDir) -ForegroundColor Yellow
            }
            return $cleanDir
        } catch {
            continue
        }
    }
    throw 'No writable output directory was found (tested script directory, %TEMP%, and %PUBLIC%\Documents).'
}

# ============================================================================
# MODULE 3: SAFE GET-WINEVENT QUERY & FORMATTING HELPERS
# ============================================================================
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
    } catch {
        # Return empty lookup; Invoke-SafeWinEventQuery handles per-provider fallback
    }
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
        [System.Collections.Generic.List[string]]$Notes
    )
    try {
        return @(Get-WinEvent -FilterHashtable $FilterHashtable -ErrorAction Stop)
    } catch {
        $fqid = [string]$_.FullyQualifiedErrorId
        $msg = [string]$_.Exception.Message
        if ($fqid -like '*NoMatchingEventsFound*' -or $msg -like '*No events were found*') {
            return @()
        }
        if ($FilterHashtable.ContainsKey('ProviderName')) {
            $provList = @($FilterHashtable['ProviderName'])
            if ($provList.Count -gt 1 -and ($fqid -like '*LogsAndProvidersDontOverlap*' -or $msg -like '*do not write events*')) {
                $merged = New-Object System.Collections.Generic.List[object]
                foreach ($singleProv in $provList) {
                    $subFilter = @{}
                    foreach ($k in $FilterHashtable.Keys) { $subFilter[$k] = $FilterHashtable[$k] }
                    $subFilter['ProviderName'] = [string]$singleProv
                    try {
                        foreach ($ev in @(Get-WinEvent -FilterHashtable $subFilter -ErrorAction Stop)) {
                            $merged.Add($ev)
                        }
                    } catch {
                        # Skip non-overlapping or empty individual provider cleanly
                    }
                }
                return @($merged.ToArray())
            }
        }
        if ($null -ne $Notes) {
            $logLabel = $(if ($FilterHashtable.ContainsKey('LogName')) { [string]$FilterHashtable['LogName'] } else { 'Unknown' })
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
        if ($vals.Count -gt 0) {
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
        [System.Collections.Generic.List[object]]$TargetList,
        [Parameter(Mandatory = $true)]
        [System.Collections.Generic.HashSet[string]]$DedupKeys,
        [Parameter(Mandatory = $true)]
        [string]$Category,
        [Parameter(Mandatory = $true)]
        $EventRecord
    )
    $logName = [string](Get-SafeProperty -InputObject $EventRecord -PropertyName 'LogName' -DefaultValue '')
    $recId = [string](Get-SafeProperty -InputObject $EventRecord -PropertyName 'RecordId' -DefaultValue '')
    $key = "$Category|$logName|$recId"
    if (-not [string]::IsNullOrEmpty($recId) -and (-not $DedupKeys.Add($key))) {
        return
    }
    $levelDisplay = [string](Get-SafeProperty -InputObject $EventRecord -PropertyName 'LevelDisplayName' -DefaultValue '')
    if ([string]::IsNullOrEmpty($levelDisplay)) {
        $levelNum = Get-SafeProperty -InputObject $EventRecord -PropertyName 'Level' -DefaultValue ''
        $levelDisplay = "Level $levelNum"
    }
    $TargetList.Add([PSCustomObject]@{
        Category     = $Category
        TimeCreated  = (Get-SafeEventTimestamp -EventRecord $EventRecord)
        LogName      = $logName
        EventId      = [int](Get-SafeProperty -InputObject $EventRecord -PropertyName 'Id' -DefaultValue 0)
        ProviderName = [string](Get-SafeProperty -InputObject $EventRecord -PropertyName 'ProviderName' -DefaultValue '')
        Level        = $levelDisplay
        RecordId     = $recId
        Message      = (Format-EventMessage -EventRecord $EventRecord -MaxLength 0)
    })
}

function Save-TriageCsv {
    param(
        [Parameter(Mandatory = $true)]
        [System.Collections.Generic.List[object]]$Events,
        [Parameter(Mandatory = $true)]
        [string]$Path
    )
    if ($Events.Count -gt 0) {
        $Events | Export-Csv -LiteralPath $Path -NoTypeInformation -Encoding UTF8
    } else {
        $header = '"Category","TimeCreated","LogName","EventId","ProviderName","Level","RecordId","Message"'
        [System.IO.File]::WriteAllText($Path, ($header + [Environment]::NewLine), [System.Text.Encoding]::UTF8)
    }
}

# ============================================================================
# MODULE 4: SIX-STAGE EVENT VIEWER TRIAGE ENGINE (WINDOWS 11 25H2+)
# ============================================================================
function Invoke-EventTriagePipeline {
    param(
        [Parameter(Mandatory = $true)]
        [datetime]$Since,
        [Parameter(Mandatory = $true)]
        [int]$LookbackHours,
        [Parameter(Mandatory = $true)]
        $HostInfo,
        [Parameter(Mandatory = $true)]
        [System.Collections.Generic.List[string]]$Notes
    )
    $exportedEvents = New-Object System.Collections.Generic.List[object]
    $dedupKeys = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $summaryStats = [ordered]@{}

    # --- CHECK 1/6: EVENTLOG SERVICE & OS CONTEXT ---
    Set-TerminalProgress -State 1 -Percent 10
    Write-Host '[CHECK 1/6] Verifying Windows Event Log service (EventLog) & OS context...' -ForegroundColor Cyan
    $svc = Get-Service -Name 'EventLog' -ErrorAction SilentlyContinue
    if ($null -eq $svc -or $svc.Status -ne 'Running') {
        Write-Host '[BLOCKED] Windows Event Log service (EventLog) is not running.' -ForegroundColor Red
        Set-TerminalProgress -State 2 -Percent 100
        return [PSCustomObject]@{ Blocked = $true; ExitCode = 2; Events = $exportedEvents; Stats = $summaryStats; TopProviders = @() }
    }
    $relText = $(if ($HostInfo.ReleaseDisplay -ne 'Unknown') { (' ' + $HostInfo.ReleaseDisplay) } else { '' })
    Write-Host ('[PASS] EventLog Running | ' + $HostInfo.Caption + $relText + ' (Build ' + $HostInfo.FullBuild + ')') -ForegroundColor Green
    Write-Host ('       PowerShell ' + $HostInfo.PowerShellVersion + ' | Host: ' + $HostInfo.HostTerminal + ' | Uptime: ' + $HostInfo.UptimeHours + 'h | Lookback: ' + $LookbackHours + 'h') -ForegroundColor Gray
    Write-Host ''

    $sysProviderLookup = Get-LogProviderLookup -LogName 'System'
    $appProviderLookup = Get-LogProviderLookup -LogName 'Application'

    # --- CHECK 2/6: UNEXPECTED SHUTDOWNS, BSODS & WHEA HARDWARE FAULTS ---
    Set-TerminalProgress -State 1 -Percent 22
    Write-Host '[CHECK 2/6] Auditing Unexpected Shutdowns (41/6008), BugChecks (1001) & WHEA Faults (17/18/19/47)...' -ForegroundColor Cyan
    $critList = New-Object System.Collections.Generic.List[object]

    $kpProviders = Select-RegisteredProviders -CandidateNames @('Microsoft-Windows-Kernel-Power') -ProviderLookup $sysProviderLookup
    if ($kpProviders.Count -gt 0) {
        foreach ($ev in (Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $kpProviders; Id = 41; StartTime = $Since } -Notes $Notes)) {
            $critList.Add($ev)
        }
    }
    $bcProviders = Select-RegisteredProviders -CandidateNames @('Microsoft-Windows-WER-SystemErrorReporting', 'BugCheck') -ProviderLookup $sysProviderLookup
    if ($bcProviders.Count -gt 0) {
        foreach ($ev in (Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $bcProviders; Id = 1001; StartTime = $Since } -Notes $Notes)) {
            $critList.Add($ev)
        }
    }
    $elProviders = Select-RegisteredProviders -CandidateNames @('EventLog') -ProviderLookup $sysProviderLookup
    if ($elProviders.Count -gt 0) {
        foreach ($ev in (Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $elProviders; Id = 6008; StartTime = $Since } -Notes $Notes)) {
            $critList.Add($ev)
        }
    }

    $sysCrit = @($critList | Sort-Object -Property TimeCreated -Descending)
    $summaryStats['CrashPowerEvents'] = $sysCrit.Count
    if ($sysCrit.Count -gt 0) {
        Write-Host ('[ALERT] Found ' + $sysCrit.Count + ' critical power/reboot/BugCheck event(s):') -ForegroundColor Red
        foreach ($e in $sysCrit) {
            Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'Crash/Power' -EventRecord $e
        }
        foreach ($e in ($sysCrit | Select-Object -First 15)) {
            $ts = Get-SafeEventTimestamp -EventRecord $e
            $msg = Format-EventMessage -EventRecord $e -MaxLength 140
            Write-Host ('  - [' + $ts + '] ID ' + $e.Id + ' (' + $e.ProviderName + '): ' + $msg) -ForegroundColor Yellow
        }
    } else {
        Write-Host '[PASS] Zero Kernel-Power (41), BugCheck (1001), or Dirty Shutdown (6008) events.' -ForegroundColor Green
    }

    $wheaProviders = Select-RegisteredProviders -CandidateNames @('Microsoft-Windows-WHEA-Logger') -ProviderLookup $sysProviderLookup
    $wheaPriority = @()
    $wheaAll = @()
    if ($wheaProviders.Count -gt 0) {
        $wheaPriority = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $wheaProviders; Id = @(17, 18, 19, 20, 47); StartTime = $Since } -Notes $Notes)
        $wheaAll = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $wheaProviders; Level = @(1, 2, 3); StartTime = $Since } -Notes $Notes)
    }
    foreach ($e in $wheaPriority) {
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'WHEA-Hardware' -EventRecord $e
    }
    foreach ($e in $wheaAll) {
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'WHEA-Hardware' -EventRecord $e
    }
    $summaryStats['WheaPriorityEvents'] = $wheaPriority.Count
    $summaryStats['WheaAllWarningErrorEvents'] = $wheaAll.Count
    if ($wheaPriority.Count -gt 0 -or $wheaAll.Count -gt 0) {
        Write-Host ('[WARN] WHEA-Logger recorded ' + $wheaPriority.Count + ' priority fault(s) (IDs 17/18/19/20/47) and ' + $wheaAll.Count + ' total Warning/Error event(s).') -ForegroundColor Yellow
        foreach ($e in ($wheaPriority | Sort-Object -Property TimeCreated -Descending | Select-Object -First 8)) {
            $ts = Get-SafeEventTimestamp -EventRecord $e
            $msg = Format-EventMessage -EventRecord $e -MaxLength 140
            Write-Host ('  - [' + $ts + '] WHEA ID ' + $e.Id + ': ' + $msg) -ForegroundColor Yellow
        }
    } else {
        Write-Host '[PASS] Zero WHEA-Logger hardware fault events.' -ForegroundColor Green
    }
    Write-Host ''

    # --- CHECK 3/6: STORAGE, NTFS & DISK / NVME CONTROLLER HEALTH ---
    Set-TerminalProgress -State 1 -Percent 34
    Write-Host '[CHECK 3/6] Auditing Storage, NTFS & Disk/NVMe Controller Health (IDs 7/11/51/129/153 + Warnings/Errors)...' -ForegroundColor Cyan
    $diskCandidates = @('disk', 'ntfs', 'Microsoft-Windows-Ntfs', 'stornvme', 'storahci', 'storvsc', 'volmgr', 'partmgr', 'storsvc', 'vmbus')
    $diskProviders = Select-RegisteredProviders -CandidateNames $diskCandidates -ProviderLookup $sysProviderLookup

    $diskPriority = @()
    $diskWarnErr = @()
    if ($diskProviders.Count -gt 0) {
        $diskPriority = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $diskProviders; Id = @(7, 11, 51, 129, 153); StartTime = $Since } -Notes $Notes)
        $diskWarnErr = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $diskProviders; Level = @(1, 2, 3); StartTime = $Since } -Notes $Notes)
    }

    $diskSeen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $diskCombined = New-Object System.Collections.Generic.List[object]
    foreach ($e in $diskPriority) {
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'Storage-Priority' -EventRecord $e
        $rk = [string](Get-SafeProperty -InputObject $e -PropertyName 'RecordId' -DefaultValue '')
        if ([string]::IsNullOrEmpty($rk) -or $diskSeen.Add($rk)) { $diskCombined.Add($e) }
    }
    foreach ($e in $diskWarnErr) {
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'Storage-Health' -EventRecord $e
        $rk = [string](Get-SafeProperty -InputObject $e -PropertyName 'RecordId' -DefaultValue '')
        if ([string]::IsNullOrEmpty($rk) -or $diskSeen.Add($rk)) { $diskCombined.Add($e) }
    }

    $diskSorted = @($diskCombined | Sort-Object -Property TimeCreated -Descending)
    $summaryStats['StoragePriorityEvents'] = $diskPriority.Count
    $summaryStats['StorageTotalEvents'] = $diskSorted.Count
    if ($diskSorted.Count -gt 0) {
        Write-Host ('[WARN] Found ' + $diskSorted.Count + ' storage/NTFS event(s) (' + $diskPriority.Count + ' priority Disk/NVMe IDs 7/11/51/129/153):') -ForegroundColor Yellow
        foreach ($e in ($diskSorted | Select-Object -First 10)) {
            $ts = Get-SafeEventTimestamp -EventRecord $e
            $msg = Format-EventMessage -EventRecord $e -MaxLength 140
            Write-Host ('  - [' + $ts + '] ID ' + $e.Id + ' (' + $e.ProviderName + '): ' + $msg) -ForegroundColor Gray
        }
    } else {
        Write-Host '[PASS] Zero disk, NTFS, or storage controller warnings/errors.' -ForegroundColor Green
    }
    Write-Host ''

    # --- CHECK 4/6: APPLICATION CRASHES & HANGS ---
    Set-TerminalProgress -State 1 -Percent 46
    Write-Host '[CHECK 4/6] Auditing Application Crashes (1000), Hangs (1002) & WER Buckets (1001)...' -ForegroundColor Cyan
    $appFaultProviders = Select-RegisteredProviders -CandidateNames @('Application Error', 'Application Hang') -ProviderLookup $appProviderLookup
    $appFaults = @()
    if ($appFaultProviders.Count -gt 0) {
        $appFaults = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'Application'; ProviderName = $appFaultProviders; Id = @(1000, 1002); StartTime = $Since } -Notes $Notes)
    } else {
        $appFaults = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'Application'; Id = @(1000, 1002); StartTime = $Since } -Notes $Notes)
    }

    $werProviders = Select-RegisteredProviders -CandidateNames @('Windows Error Reporting') -ProviderLookup $appProviderLookup
    $werEvents = @()
    if ($werProviders.Count -gt 0) {
        $werEvents = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'Application'; ProviderName = $werProviders; Id = 1001; StartTime = $Since } -Notes $Notes)
    }

    foreach ($e in $appFaults) {
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'AppCrash' -EventRecord $e
    }
    foreach ($e in ($werEvents | Select-Object -First 50)) {
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'WER-Report' -EventRecord $e
    }

    $summaryStats['AppCrashHangEvents'] = $appFaults.Count
    $summaryStats['WerReportEvents'] = $werEvents.Count
    if ($appFaults.Count -gt 0) {
        Write-Host ('[WARN] Found ' + $appFaults.Count + ' Application Error (1000) / Hang (1002) event(s) | WER ID 1001 reports: ' + $werEvents.Count) -ForegroundColor Yellow
        foreach ($e in ($appFaults | Sort-Object -Property TimeCreated -Descending | Select-Object -First 12)) {
            $ts = Get-SafeEventTimestamp -EventRecord $e
            $msg = Format-EventMessage -EventRecord $e -MaxLength 140
            Write-Host ('  - [' + $ts + '] ID ' + $e.Id + ' (' + $e.ProviderName + '): ' + $msg) -ForegroundColor Gray
        }
    } else {
        Write-Host ('[PASS] Zero Application Error (1000) or Hang (1002) events (WER ID 1001 reports: ' + $werEvents.Count + ').') -ForegroundColor Green
    }
    Write-Host ''

    # --- CHECK 5/6: WINDOWS UPDATE & TPM / SECURE BOOT 2023 CA TELEMETRY ---
    Set-TerminalProgress -State 1 -Percent 56
    Write-Host '[CHECK 5/6] Auditing Windows Update Servicing & TPM / Secure Boot 2023 Telemetry...' -ForegroundColor Cyan
    $wuSys = @()
    $wuOp = @()
    $wuProviders = Select-RegisteredProviders -CandidateNames @('Microsoft-Windows-WindowsUpdateClient') -ProviderLookup $sysProviderLookup
    if ($wuProviders.Count -gt 0) {
        $wuSys = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $wuProviders; Level = @(1, 2, 3); StartTime = $Since } -Notes $Notes)
    }
    $wuOp = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'Microsoft-Windows-WindowsUpdateClient/Operational'; Level = @(1, 2, 3); StartTime = $Since } -Notes $Notes)

    $wuAll = @($wuSys + $wuOp | Sort-Object -Property TimeCreated -Descending)
    foreach ($e in $wuAll) {
        Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'WindowsUpdate' -EventRecord $e
    }

    $tpmProviders = Select-RegisteredProviders -CandidateNames @('Microsoft-Windows-TPM-WMI') -ProviderLookup $sysProviderLookup
    $tpmEvents = @()
    $tpmPresent = ($tpmProviders.Count -gt 0)
    if ($tpmPresent) {
        $tpmEvents = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; ProviderName = $tpmProviders; StartTime = $Since } -Notes $Notes)
        foreach ($e in $tpmEvents) {
            Add-TriagedEvent -TargetList $exportedEvents -DedupKeys $dedupKeys -Category 'TPM-WMI' -EventRecord $e
        }
    } else {
        $Notes.Add('Microsoft-Windows-TPM-WMI provider is not registered on this host (normal on VMs without vTPM).')
    }

    # Read Secure Boot 2023 CA Servicing status from Registry (Windows 11 25H2+)
    $sbStatus = 'NotPresent'
    $sbCapable = 'Unknown'
    try {
        $sbPath = 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\Servicing'
        if (Test-Path -LiteralPath $sbPath) {
            $sbReg = Get-ItemProperty -LiteralPath $sbPath -ErrorAction Stop
            $sbStatus = [string](Get-SafeProperty -InputObject $sbReg -PropertyName 'UEFICA2023Status' -DefaultValue 'NotPresent')
            $sbCapable = [string](Get-SafeProperty -InputObject $sbReg -PropertyName 'WindowsUEFICA2023Capable' -DefaultValue 'Unknown')
        }
    } catch {
        $sbStatus = 'Unavailable'
    }

    $summaryStats['WindowsUpdateWarnErrEvents'] = $wuAll.Count
    $summaryStats['TpmWmiEvents'] = $tpmEvents.Count
    $summaryStats['SecureBootCA2023Status'] = $sbStatus
    Write-Host ('      - Windows Update Client Warnings/Errors : ' + $wuAll.Count) -ForegroundColor $(if ($wuAll.Count -gt 0) { 'Yellow' } else { 'Green' })
    if ($tpmPresent) {
        Write-Host ('      - TPM-WMI / Secure Boot Firmware Events : ' + $tpmEvents.Count + ' (UEFICA2023Status=' + $sbStatus + ', Capable=' + $sbCapable + ')') -ForegroundColor Cyan
    } else {
        Write-Host ('      - TPM-WMI / Secure Boot Firmware Events : Not registered (UEFICA2023Status=' + $sbStatus + ')') -ForegroundColor DarkGray
    }
    foreach ($e in ($wuAll | Select-Object -First 8)) {
        $ts = Get-SafeEventTimestamp -EventRecord $e
        $msg = Format-EventMessage -EventRecord $e -MaxLength 140
        Write-Host ('  - [' + $ts + '] WU ID ' + $e.Id + ': ' + $msg) -ForegroundColor Gray
    }
    foreach ($e in ($tpmEvents | Sort-Object -Property TimeCreated -Descending | Select-Object -First 8)) {
        $ts = Get-SafeEventTimestamp -EventRecord $e
        $msg = Format-EventMessage -EventRecord $e -MaxLength 140
        Write-Host ('  - [' + $ts + '] TPM-WMI ID ' + $e.Id + ': ' + $msg) -ForegroundColor Gray
    }
    Write-Host ''

    # --- CHECK 6/6: TOP RECURRING CRITICAL/ERROR PROVIDERS ---
    Set-TerminalProgress -State 1 -Percent 66
    Write-Host '[CHECK 6/6] Summarizing Top Recurring System & Application Critical/Error Providers...' -ForegroundColor Cyan
    $sysErrs = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'System'; Level = @(1, 2); StartTime = $Since } -Notes $Notes)
    $appErrs = @(Invoke-SafeWinEventQuery -FilterHashtable @{ LogName = 'Application'; Level = @(1, 2); StartTime = $Since } -Notes $Notes)

    $topSys = @($sysErrs | Group-Object -Property ProviderName | Sort-Object -Property Count -Descending | Select-Object -First 5)
    $topApp = @($appErrs | Group-Object -Property ProviderName | Sort-Object -Property Count -Descending | Select-Object -First 5)

    $topProviderRecords = New-Object System.Collections.Generic.List[object]
    if ($topSys.Count -gt 0) {
        Write-Host '      Top System Critical/Error Providers:' -ForegroundColor White
        foreach ($g in $topSys) {
            Write-Host ('        * ' + $g.Name + ' : ' + $g.Count + ' event(s)') -ForegroundColor Yellow
            $topProviderRecords.Add([PSCustomObject]@{ LogName = 'System'; ProviderName = $g.Name; CriticalErrorCount = $g.Count })
        }
    } else {
        Write-Host '      Top System Critical/Error Providers: None' -ForegroundColor Green
    }

    if ($topApp.Count -gt 0) {
        Write-Host '      Top Application Critical/Error Providers:' -ForegroundColor White
        foreach ($g in $topApp) {
            Write-Host ('        * ' + $g.Name + ' : ' + $g.Count + ' event(s)') -ForegroundColor Yellow
            $topProviderRecords.Add([PSCustomObject]@{ LogName = 'Application'; ProviderName = $g.Name; CriticalErrorCount = $g.Count })
        }
    } else {
        Write-Host '      Top Application Critical/Error Providers: None' -ForegroundColor Green
    }
    Write-Host ''

    return [PSCustomObject]@{
        Blocked      = $false
        ExitCode     = 0
        Events       = $exportedEvents
        Stats        = $summaryStats
        TopProviders = @($topProviderRecords.ToArray())
    }
}

# ============================================================================
# MODULE 5: PORTABLE .EVTX EXPORTS (WEVTUTIL EPL + WEVTUTIL AL / LOCALEMETADATA)
# ============================================================================
function Export-PortableEvtxLogs {
    param(
        [Parameter(Mandatory = $true)]
        [string]$EvtxDir,
        [Parameter(Mandatory = $true)]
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
    foreach ($ch in $channels) {
        $idx++
        $pct = 68 + [int][math]::Floor(($idx / $channels.Count) * 12)
        Set-TerminalProgress -State 1 -Percent $pct

        $safeName = ($ch -replace '[\\/:\*\?"<>\|]', '_')
        $outEvtx = Join-Path $EvtxDir ($safeName + '.evtx')

        # Probe channel existence and enabled status safely (stderr-safe in PS 5.1)
        $glRes = Invoke-NativeCommand -FilePath $wevtutil -Arguments @('gl', $ch)
        if ($glRes.ExitCode -ne 0) {
            Write-Host ('  - [SKIP] ' + $ch + ' (channel not present on this OS edition)') -ForegroundColor DarkGray
            $manifest.Add([PSCustomObject]@{
                Channel = $ch; Enabled = 'NotPresent'; ExportExitCode = $glRes.ExitCode; ArchiveExitCode = ''; SizeMB = 0; Status = 'Skipped-NotPresent'
            })
            continue
        }

        $enabledLine = @($glRes.Output | Where-Object { $_ -match '^\s*enabled\s*:' } | Select-Object -First 1)
        $isEnabled = 'Unknown'
        if ($enabledLine.Count -gt 0) {
            $isEnabled = (([string]$enabledLine[0] -split ':', 2)[1]).Trim()
        }

        # Export log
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
                $Notes.Add("wevtutil epl failed for $ch (exit $($eplRes.ExitCode)): $errText")
                $manifest.Add([PSCustomObject]@{
                    Channel = $ch; Enabled = $isEnabled; ExportExitCode = $eplRes.ExitCode; ArchiveExitCode = ''; SizeMB = 0; Status = 'ExportFailed'
                })
            }
            continue
        }

        # Archive log to generate LocaleMetaData\*.MTA for cross-machine portability
        $alRes = Invoke-NativeCommand -FilePath $wevtutil -Arguments @('al', $outEvtx)
        $sizeBytes = (Get-Item -LiteralPath $outEvtx).Length
        $sizeMB = [math]::Round($sizeBytes / 1MB, 2)

        if ($alRes.ExitCode -eq 0) {
            Write-Host ('  - [OK]   ' + $ch + ' (' + $sizeMB + ' MB, Enabled=' + $isEnabled + ', LocaleMetaData archived)') -ForegroundColor Green
            $status = 'ExportedAndArchived'
        } else {
            $alErr = ($alRes.Output -join ' ').Trim()
            Write-Host ('  - [WARN] ' + $ch + ' exported (' + $sizeMB + ' MB), but wevtutil al exited ' + $alRes.ExitCode) -ForegroundColor Yellow
            $Notes.Add("wevtutil al warning for $ch (exit $($alRes.ExitCode)): $alErr")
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
# MODULE 6: COMPANION DIAGNOSTICS (STORAGE, RAC, PNP, HOTFIX, DUMPS, QMR, SB)
# ============================================================================
function Read-SharedLogTail {
    param(
        [Parameter(Mandatory = $true)]
        [string]$SourcePath,
        [Parameter(Mandatory = $true)]
        [string]$DestPath,
        [Parameter(Mandatory = $false)]
        [string]$ContainsFilter = '',
        [Parameter(Mandatory = $false)]
        [int]$TailLines = 500
    )
    if (-not (Test-Path -LiteralPath $SourcePath)) {
        return [PSCustomObject]@{ Found = $false; LinesWritten = 0; Note = 'File not found' }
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
        [System.IO.File]::WriteAllLines($DestPath, $queue.ToArray(), [System.Text.Encoding]::UTF8)
        return [PSCustomObject]@{ Found = $true; LinesWritten = $queue.Count; Note = 'OK' }
    } catch {
        return [PSCustomObject]@{ Found = $true; LinesWritten = 0; Note = $_.Exception.Message }
    } finally {
        if ($null -ne $sr) { $sr.Dispose() }
        if ($null -ne $fs) { $fs.Dispose() }
    }
}

function Export-CompanionDiagnostics {
    param(
        [Parameter(Mandatory = $true)]
        [string]$CompDir,
        [Parameter(Mandatory = $true)]
        [datetime]$Since,
        [Parameter(Mandatory = $true)]
        $HostInfo,
        [Parameter(Mandatory = $true)]
        [System.Collections.Generic.List[string]]$Notes
    )
    Write-Host '[BUNDLE 2/3] Collecting companion hardware, reliability, PnP, QMR, Secure Boot, dumps & servicing logs...' -ForegroundColor Cyan
    [void](New-Item -ItemType Directory -Path $CompDir -Force)

    # 1. Storage Reliability Counters (Get-PhysicalDisk | Get-StorageReliabilityCounter + Win32_DiskDrive fallback)
    Set-TerminalProgress -State 1 -Percent 81
    $storageRows = New-Object System.Collections.Generic.List[object]
    $storageCollected = $false
    $hasStorageCmdlets = ($null -ne (Get-Command -Name 'Get-PhysicalDisk' -ErrorAction SilentlyContinue)) -and ($null -ne (Get-Command -Name 'Get-StorageReliabilityCounter' -ErrorAction SilentlyContinue))
    if ($hasStorageCmdlets) {
        try {
            $disks = @(Get-PhysicalDisk -ErrorAction Stop)
            foreach ($d in $disks) {
                $rc = $null
                $rcStatus = 'OK'
                try {
                    $rc = $d | Get-StorageReliabilityCounter -ErrorAction Stop
                } catch {
                    $rcStatus = 'UnsupportedOrVirtual'
                }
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
            if ($storageRows.Count -gt 0) {
                $storageCollected = $true
                Write-Host ('  - [OK]   Storage Reliability Counters : ' + $storageRows.Count + ' physical disk(s) inspected') -ForegroundColor Green
            }
        } catch {
            $Notes.Add('Get-PhysicalDisk / Get-StorageReliabilityCounter fell back to Win32_DiskDrive: ' + $_.Exception.Message)
        }
    }
    if (-not $storageCollected) {
        try {
            $cimDisks = @(Get-CimInstance -ClassName Win32_DiskDrive -ErrorAction Stop)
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
                    Temperature             = ''
                    TemperatureMax          = ''
                    Wear                    = ''
                    PowerOnHours            = ''
                    ReadErrorsTotal         = ''
                    ReadErrorsUncorrected   = ''
                    WriteErrorsTotal        = ''
                    WriteErrorsUncorrected  = ''
                    ReadLatencyMax          = ''
                    WriteLatencyMax         = ''
                    FlushLatencyMax         = ''
                    StartStopCycleCount     = ''
                    LoadUnloadCycleCount    = ''
                })
            }
            Write-Host ('  - [INFO] Storage Reliability Counters : ' + $storageRows.Count + ' disk(s) via Win32_DiskDrive fallback') -ForegroundColor Cyan
        } catch {
            Write-Host ('  - [WARN] Storage Reliability Counters : ' + $_.Exception.Message) -ForegroundColor Yellow
            $Notes.Add('Win32_DiskDrive fallback error: ' + $_.Exception.Message)
        }
    }
    $storageCsv = Join-Path $CompDir 'storage_reliability_counters.csv'
    if ($storageRows.Count -gt 0) {
        $storageRows | Export-Csv -LiteralPath $storageCsv -NoTypeInformation -Encoding UTF8
    } else {
        $storageHeader = '"DeviceId","FriendlyName","MediaType","BusType","HealthStatus","OperationalStatus","SizeGB","CounterStatus","Temperature","TemperatureMax","Wear","PowerOnHours","ReadErrorsTotal","ReadErrorsUncorrected","WriteErrorsTotal","WriteErrorsUncorrected","ReadLatencyMax","WriteLatencyMax","FlushLatencyMax","StartStopCycleCount","LoadUnloadCycleCount"'
        [System.IO.File]::WriteAllText($storageCsv, ($storageHeader + [Environment]::NewLine), [System.Text.Encoding]::UTF8)
    }

    # 2. Reliability Records (Win32_ReliabilityRecords)
    Set-TerminalProgress -State 1 -Percent 83
    $racRows = New-Object System.Collections.Generic.List[object]
    try {
        $racRaw = @(Get-CimInstance -ClassName Win32_ReliabilityRecords -ErrorAction Stop)
        foreach ($r in $racRaw) {
            $tg = Get-SafeProperty -InputObject $r -PropertyName 'TimeGenerated' -DefaultValue $null
            $tgFormatted = ''
            if ($null -ne $tg) {
                try {
                    $tgDt = [datetime]$tg
                    if ($tgDt -lt $Since) { continue }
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
        Write-Host ('  - [OK]   Win32_ReliabilityRecords     : ' + $racRows.Count + ' record(s) in lookback window') -ForegroundColor Green
    } catch {
        Write-Host ('  - [WARN] Win32_ReliabilityRecords     : ' + $_.Exception.Message) -ForegroundColor Yellow
        $Notes.Add('Win32_ReliabilityRecords query error: ' + $_.Exception.Message)
    }
    $racCsv = Join-Path $CompDir 'reliability_records.csv'
    if ($racRows.Count -gt 0) {
        $racRows | Sort-Object -Property TimeGenerated -Descending | Export-Csv -LiteralPath $racCsv -NoTypeInformation -Encoding UTF8
    } else {
        [System.IO.File]::WriteAllText($racCsv, ('"TimeGenerated","SourceName","ProductName","EventId","Message"' + [Environment]::NewLine), [System.Text.Encoding]::UTF8)
    }

    # 3. PnP Device Errors (Get-PnpDevice + Win32_PnPEntity fallback)
    Set-TerminalProgress -State 1 -Percent 85
    $pnpRows = New-Object System.Collections.Generic.List[object]
    $hasPnpCmdlet = ($null -ne (Get-Command -Name 'Get-PnpDevice' -ErrorAction SilentlyContinue))
    $pnpCollected = $false
    if ($hasPnpCmdlet) {
        try {
            $pnpErrs = @(Get-PnpDevice -Status @('Error', 'Degraded') -ErrorAction Stop)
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
                $Notes.Add('Get-PnpDevice fell back to Win32_PnPEntity: ' + $_.Exception.Message)
            }
        }
    }
    if (-not $pnpCollected) {
        try {
            $cimDevs = @(Get-CimInstance -ClassName Win32_PnPEntity -Filter 'ConfigManagerErrorCode <> 0' -ErrorAction Stop)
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
            $Notes.Add('Win32_PnPEntity fallback error: ' + $_.Exception.Message)
        }
    }
    Write-Host ('  - [' + $(if ($pnpRows.Count -gt 0) { 'WARN' } else { 'OK' }) + ']   PnP Devices in Error/Degraded: ' + $pnpRows.Count) -ForegroundColor $(if ($pnpRows.Count -gt 0) { 'Yellow' } else { 'Green' })
    $pnpCsv = Join-Path $CompDir 'pnp_device_errors.csv'
    if ($pnpRows.Count -gt 0) {
        $pnpRows | Export-Csv -LiteralPath $pnpCsv -NoTypeInformation -Encoding UTF8
    } else {
        [System.IO.File]::WriteAllText($pnpCsv, ('"Status","Class","FriendlyName","InstanceId","ProblemCode","Present"' + [Environment]::NewLine), [System.Text.Encoding]::UTF8)
    }

    # 4. Installed Hotfixes (Get-HotFix + Win32_QuickFixEngineering fallback)
    Set-TerminalProgress -State 1 -Percent 87
    $hfRows = New-Object System.Collections.Generic.List[object]
    $hfCollected = $false
    try {
        $hotfixes = @(Get-HotFix -ErrorAction Stop)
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
        Write-Host ('  - [OK]   Installed Hotfixes (Get-HotFix): ' + $hfRows.Count + ' update(s)') -ForegroundColor Green
    } catch {
        $Notes.Add('Get-HotFix fell back to Win32_QuickFixEngineering: ' + $_.Exception.Message)
    }
    if (-not $hfCollected) {
        try {
            $qfe = @(Get-CimInstance -ClassName Win32_QuickFixEngineering -ErrorAction Stop)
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
            Write-Host ('  - [INFO] Installed Hotfixes (CIM)     : ' + $hfRows.Count + ' update(s) via Win32_QuickFixEngineering') -ForegroundColor Cyan
        } catch {
            Write-Host ('  - [WARN] Installed Hotfixes error     : ' + $_.Exception.Message) -ForegroundColor Yellow
            $Notes.Add('Win32_QuickFixEngineering fallback error: ' + $_.Exception.Message)
        }
    }
    $hfCsv = Join-Path $CompDir 'installed_hotfixes.csv'
    if ($hfRows.Count -gt 0) {
        $hfRows | Sort-Object -Property InstalledOn -Descending | Export-Csv -LiteralPath $hfCsv -NoTypeInformation -Encoding UTF8
    } else {
        [System.IO.File]::WriteAllText($hfCsv, ('"HotFixID","Description","InstalledOn","Caption"' + [Environment]::NewLine), [System.Text.Encoding]::UTF8)
    }

    # 5. Windows 11 25H2+ Quick Machine Recovery (QMR) & WinRE Status (reagentc.exe)
    Set-TerminalProgress -State 1 -Percent 89
    $reagentc = Join-Path $env:SystemRoot 'System32\reagentc.exe'
    $qmrOutPath = Join-Path $CompDir 'quick_machine_recovery.txt'
    $qmrLines = New-Object System.Collections.Generic.List[string]
    if (Test-Path -LiteralPath $reagentc) {
        $qmrLines.Add('=== reagentc.exe /info ===')
        $reInfo = Invoke-NativeCommand -FilePath $reagentc -Arguments @('/info')
        foreach ($l in $reInfo.Output) { $qmrLines.Add($l) }
        $qmrLines.Add('')
        $qmrLines.Add('=== reagentc.exe /getrecoverysettings (Quick Machine Recovery) ===')
        $reQmr = Invoke-NativeCommand -FilePath $reagentc -Arguments @('/getrecoverysettings')
        foreach ($l in $reQmr.Output) { $qmrLines.Add($l) }
        [System.IO.File]::WriteAllLines($qmrOutPath, $qmrLines.ToArray(), [System.Text.Encoding]::UTF8)
        if ($reQmr.ExitCode -eq 0) {
            Write-Host '  - [OK]   Quick Machine Recovery (QMR) : WinRE & QMR settings captured' -ForegroundColor Green
        } else {
            Write-Host ('  - [INFO] Quick Machine Recovery (QMR) : /getrecoverysettings exited ' + $reQmr.ExitCode + ' (WinRE /info captured)') -ForegroundColor DarkGray
            $Notes.Add('reagentc /getrecoverysettings exited ' + $reQmr.ExitCode + ' (may not be supported if WinRE is disabled or OS < 25H2).')
        }
    } else {
        [System.IO.File]::WriteAllText($qmrOutPath, ('reagentc.exe not found on this host.' + [Environment]::NewLine), [System.Text.Encoding]::UTF8)
        Write-Host '  - [INFO] Quick Machine Recovery (QMR) : reagentc.exe not present' -ForegroundColor DarkGray
    }

    # 6. Secure Boot 2023 CA Servicing Telemetry (HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot)
    Set-TerminalProgress -State 1 -Percent 90
    $sbRows = New-Object System.Collections.Generic.List[object]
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
        $Notes.Add('Secure Boot servicing registry inspection error: ' + $_.Exception.Message)
    }
    $sbRows.Add([PSCustomObject]@{
        UEFISecureBootEnabled   = $sbEnabled
        UEFICA2023Status        = $sbStatus
        WindowsUEFICA2023Capable = $sbCapable
        UEFICA2023Error         = $sbError
        UEFICA2023ErrorEvent    = $sbErrorEvent
    })
    $sbCsv = Join-Path $CompDir 'secure_boot_servicing.csv'
    $sbRows | Export-Csv -LiteralPath $sbCsv -NoTypeInformation -Encoding UTF8
    Write-Host ('  - [OK]   Secure Boot 2023 Servicing   : Enabled=' + $sbEnabled + ', Status=' + $sbStatus) -ForegroundColor Green

    # 7. Crash Dump Inventory (%SystemRoot%\Minidump\*.dmp and %SystemRoot%\MEMORY.DMP - metadata only)
    Set-TerminalProgress -State 1 -Percent 92
    $dumpRows = New-Object System.Collections.Generic.List[object]
    $minidumpDir = Join-Path $env:SystemRoot 'Minidump'
    if (Test-Path -LiteralPath $minidumpDir) {
        try {
            $dmps = @(Get-ChildItem -LiteralPath $minidumpDir -Filter '*.dmp' -File -Force -ErrorAction Stop)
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
            $Notes.Add('Minidump enumeration error: ' + $_.Exception.Message)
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
            $Notes.Add('MEMORY.DMP inspection error: ' + $_.Exception.Message)
        }
    }
    Write-Host ('  - [' + $(if ($dumpRows.Count -gt 0) { 'WARN' } else { 'OK' }) + ']   Crash Dump Inventory         : ' + $dumpRows.Count + ' dump file(s) found (metadata only)') -ForegroundColor $(if ($dumpRows.Count -gt 0) { 'Yellow' } else { 'Green' })
    $dumpCsv = Join-Path $CompDir 'crash_dump_inventory.csv'
    if ($dumpRows.Count -gt 0) {
        $dumpRows | Sort-Object -Property LastWriteTime -Descending | Export-Csv -LiteralPath $dumpCsv -NoTypeInformation -Encoding UTF8
    } else {
        [System.IO.File]::WriteAllText($dumpCsv, ('"DumpType","Name","FullPath","SizeMB","CreationTime","LastWriteTime"' + [Environment]::NewLine), [System.Text.Encoding]::UTF8)
    }

    # 8. CBS.log [SR] tail & dism.log tail (read with FileShare.ReadWrite | Delete)
    Set-TerminalProgress -State 1 -Percent 94
    $cbsSrc = Join-Path $env:SystemRoot 'Logs\CBS\CBS.log'
    $cbsDst = Join-Path $CompDir 'cbs_sr_tail.txt'
    $cbsRes = Read-SharedLogTail -SourcePath $cbsSrc -DestPath $cbsDst -ContainsFilter '[SR]' -TailLines 500
    if ($cbsRes.Found -and $cbsRes.Note -eq 'OK') {
        Write-Host ('  - [OK]   CBS.log [SR] Tail            : ' + $cbsRes.LinesWritten + ' line(s) captured') -ForegroundColor Green
    } else {
        Write-Host ('  - [INFO] CBS.log [SR] Tail            : ' + $cbsRes.Note) -ForegroundColor DarkGray
        $Notes.Add('CBS.log tail: ' + $cbsRes.Note)
    }

    $dismSrc = Join-Path $env:SystemRoot 'Logs\DISM\dism.log'
    $dismDst = Join-Path $CompDir 'dism_log_tail.txt'
    $dismRes = Read-SharedLogTail -SourcePath $dismSrc -DestPath $dismDst -ContainsFilter '' -TailLines 500
    if ($dismRes.Found -and $dismRes.Note -eq 'OK') {
        Write-Host ('  - [OK]   dism.log Tail                : ' + $dismRes.LinesWritten + ' line(s) captured') -ForegroundColor Green
    } else {
        Write-Host ('  - [INFO] dism.log Tail                : ' + $dismRes.Note) -ForegroundColor DarkGray
        $Notes.Add('dism.log tail: ' + $dismRes.Note)
    }
    Write-Host ''
}

# ============================================================================
# MODULE 7: ARCHIVE PACKAGING (COMPRESS-ARCHIVE + INBOX TAR.EXE >2 GB SUPPORT)
# ============================================================================
function Compress-DiagnosticBundle {
    param(
        [Parameter(Mandatory = $true)]
        [string]$StagingDir,
        [Parameter(Mandatory = $true)]
        [string]$ZipPath,
        [Parameter(Mandatory = $true)]
        [System.Collections.Generic.List[string]]$Notes
    )
    Set-TerminalProgress -State 1 -Percent 96
    Write-Host '[BUNDLE 3/3] Packaging portable diagnostic archive (Compress-Archive / inbox tar.exe)...' -ForegroundColor Cyan

    $maxPs51Bytes = [int64]1932735283 # ~1.8 GiB PowerShell 5.1 ZipArchive safety threshold
    $oversized = @(Get-ChildItem -LiteralPath $StagingDir -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Length -ge $maxPs51Bytes })
    $tarExe = Join-Path $env:SystemRoot 'System32\tar.exe'
    $zipped = $false

    if ($oversized.Count -eq 0) {
        $hasCompressCmdlet = ($null -ne (Get-Command -Name 'Compress-Archive' -ErrorAction SilentlyContinue))
        if ($hasCompressCmdlet) {
            try {
                if (Test-Path -LiteralPath $ZipPath) {
                    Remove-Item -LiteralPath $ZipPath -Force -ErrorAction Stop
                }
                $childPaths = @(Get-ChildItem -LiteralPath $StagingDir -Force | Select-Object -ExpandProperty FullName)
                if ($childPaths.Count -eq 0) {
                    throw 'Staging directory is empty.'
                }
                Compress-Archive -LiteralPath $childPaths -DestinationPath $ZipPath -CompressionLevel Optimal -Force -ErrorAction Stop
                if (Test-Path -LiteralPath $ZipPath) {
                    $zipped = $true
                }
            } catch {
                $Notes.Add('Compress-Archive fell back to inbox tar.exe: ' + $_.Exception.Message)
                if (Test-Path -LiteralPath $ZipPath) {
                    Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue
                }
            }
        }
    } else {
        $names = ($oversized | ForEach-Object { $_.Name + ' (' + [math]::Round($_.Length / 1GB, 2) + ' GB)' }) -join ', '
        $Notes.Add("Large file(s) detected ($names); routing archive creation through inbox tar.exe to bypass PS 5.1 2 GB limit.")
        Write-Host ('  - [INFO] Large file(s) detected; using inbox tar.exe for ZIP64 packaging: ' + $names) -ForegroundColor Cyan
    }

    # Windows 11 25H2+ inbox tar.exe (bsdtar/libarchive) handles >2 GB archives and Compress-Archive fallbacks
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
            $Notes.Add("tar.exe packaging failed (exit $($tarRes.ExitCode)): $tarErr")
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

try {
    Enter-SessionGuards
    Set-TerminalProgress -State 3 -Percent 0

    Write-Host '============================================================================' -ForegroundColor Cyan
    Write-Host (' Windows Event Viewer & System Diagnostics Toolkit [25H2+] (v' + $env:EVD_VERSION + ')') -ForegroundColor White
    Write-Host ' Target: Windows 11 25H2 and Newer (Build 26200+, PowerShell 5.1)' -ForegroundColor Gray
    Write-Host '============================================================================' -ForegroundColor Cyan
    Write-Host ''

    if (-not (Test-IsAdministrator)) {
        Write-Host '[BLOCKED] PowerShell session is not elevated as Administrator.' -ForegroundColor Red
        Set-TerminalProgress -State 2 -Percent 100
        $exitCode = 1
        exit $exitCode
    }

    $hostInfo = Get-HostEnvironmentInfo

    if (($hostInfo.BuildInt -gt 0 -and $hostInfo.BuildInt -lt 26200) -or $hostInfo.IsServer) {
        $warnMsg = 'Detected ' + $hostInfo.Caption + ' (Build ' + $hostInfo.FullBuild + '). This main script targets Windows 11 25H2+ (Build 26200+). For Windows 11 24H2 and older, Windows 10, or Windows Server 2016-2025, use Invoke-EventViewerDiagnostics-Compat.cmd.'
        Write-Host ('[WARN] ' + $warnMsg) -ForegroundColor Yellow
        Write-Host '       Continuing safely; 25H2-specific probes will degrade gracefully if unsupported.' -ForegroundColor Gray
        Write-Host ''
        $notes.Add($warnMsg)
    }

    # Prompt 1: Lookback window (30s timeout, default 14 days / 336 hours)
    Write-Host 'Select Event Log triage lookback window:' -ForegroundColor White
    Write-Host '  [1] Last 24 Hours  (1 Day)'
    Write-Host '  [2] Last 72 Hours  (3 Days)'
    Write-Host '  [3] Last 168 Hours (7 Days)'
    Write-Host '  [4] Last 336 Hours (14 Days - Default)'
    Write-Host '  [5] Last 720 Hours (30 Days)'
    $winChoice = Read-TimedChoice -Prompt 'Choose lookback window [1-5] (Defaults to 4 in 30s): ' -Choices '12345' -DefaultChoice '4' -TimeoutSeconds 30
    $lookbackHours = 336
    switch ($winChoice) {
        '1' { $lookbackHours = 24 }
        '2' { $lookbackHours = 72 }
        '3' { $lookbackHours = 168 }
        '4' { $lookbackHours = 336 }
        '5' { $lookbackHours = 720 }
    }

    # Prompt 2: Export mode (30s timeout, default Full Portable ZIP Bundle)
    Write-Host ''
    Write-Host 'Select diagnostic export mode:' -ForegroundColor White
    Write-Host '  [1] Full Portable Diagnostic Bundle (.evtx + Triage CSV + Companion Diagnostics -> .zip) [Default]'
    Write-Host '  [2] Priority Triage CSV Only (beside script)'
    Write-Host '  [3] Console Triage Only (read-only, no files written)'
    $modeChoice = Read-TimedChoice -Prompt 'Choose export mode [1-3] (Defaults to 1 in 30s): ' -Choices '123' -DefaultChoice '1' -TimeoutSeconds 30

    Write-Host ''
    $since = (Get-Date).AddHours(-$lookbackHours)
    Write-Host ('[INFO] Starting audit from ' + $since.ToString('yyyy-MM-dd HH:mm:ss') + ' to now (' + $lookbackHours + 'h window)...') -ForegroundColor Cyan
    Write-Host ''

    # Stage 1: Six-Stage Event Log Triage
    $triage = Invoke-EventTriagePipeline -Since $since -LookbackHours $lookbackHours -HostInfo $hostInfo -Notes $notes
    if ($triage.Blocked) {
        $exitCode = $triage.ExitCode
        exit $exitCode
    }

    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'

    if ($modeChoice -eq '2') {
        $outDir = Resolve-WritableOutputDir -PreferredDir $env:SCRIPT_DIR -Notes $notes
        $outCsv = Join-Path $outDir ('EventViewer_Triage_' + $stamp + '.csv')
        Save-TriageCsv -Events $triage.Events -Path $outCsv
        Write-Host ('[EXPORT] Saved ' + $triage.Events.Count + ' triaged event(s) to: ' + $outCsv) -ForegroundColor Green
    } elseif ($modeChoice -eq '1') {
        $outDir = Resolve-WritableOutputDir -PreferredDir $env:SCRIPT_DIR -Notes $notes
        $bundleName = 'EventViewer_Diagnostics_' + $stamp
        $stagingDir = Join-Path $outDir $bundleName
        $zipPath = Join-Path $outDir ($bundleName + '.zip')
        [void](New-Item -ItemType Directory -Path $stagingDir -Force)

        $triageCsvPath = Join-Path $stagingDir 'priority_event_triage.csv'
        Save-TriageCsv -Events $triage.Events -Path $triageCsvPath

        $topProvPath = Join-Path $stagingDir 'top_error_providers.csv'
        if ($triage.TopProviders.Count -gt 0) {
            $triage.TopProviders | Export-Csv -LiteralPath $topProvPath -NoTypeInformation -Encoding UTF8
        } else {
            [System.IO.File]::WriteAllText($topProvPath, ('"LogName","ProviderName","CriticalErrorCount"' + [Environment]::NewLine), [System.Text.Encoding]::UTF8)
        }

        # Stage 2: Portable .evtx Exports (wevtutil epl + al)
        $evtxDir = Join-Path $stagingDir 'evtx'
        [void](Export-PortableEvtxLogs -EvtxDir $evtxDir -Notes $notes)

        # Stage 3: Companion Diagnostics
        $compDir = Join-Path $stagingDir 'companion'
        Export-CompanionDiagnostics -CompDir $compDir -Since $since -HostInfo $hostInfo -Notes $notes

        # Stage 4: Write Summary & Collection Notes
        $summaryLines = New-Object System.Collections.Generic.List[string]
        $summaryLines.Add('Windows Event Viewer & System Diagnostics Summary')
        $summaryLines.Add('=================================================')
        $summaryLines.Add('Toolkit Edition   : ' + $env:EVD_EDITION + ' (v' + $env:EVD_VERSION + ')')
        $summaryLines.Add('Collected At      : ' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss zzz'))
        $summaryLines.Add('OS Caption        : ' + $hostInfo.Caption)
        $summaryLines.Add('OS Release        : ' + $hostInfo.ReleaseDisplay + ' (Source=' + $hostInfo.ContextSource + ')')
        $summaryLines.Add('OS Version        : ' + $hostInfo.Version + ' (Build ' + $hostInfo.FullBuild + ', ' + $hostInfo.Architecture + ')')
        $summaryLines.Add('PowerShell        : ' + $hostInfo.PowerShellVersion)
        $summaryLines.Add('Console Host      : ' + $hostInfo.HostTerminal)
        $summaryLines.Add('Uptime (Hours)    : ' + $hostInfo.UptimeHours)
        $summaryLines.Add('Lookback Window   : ' + $lookbackHours + ' hours (since ' + $since.ToString('yyyy-MM-dd HH:mm:ss') + ')')
        $summaryLines.Add('Triaged CSV Rows  : ' + $triage.Events.Count)
        $summaryLines.Add('')
        $summaryLines.Add('Triage Counts:')
        foreach ($k in $triage.Stats.Keys) {
            $summaryLines.Add(('  - ' + $k + ': ' + $triage.Stats[$k]))
        }
        if ($notes.Count -gt 0) {
            $summaryLines.Add('')
            $summaryLines.Add('Collection Notes:')
            foreach ($n in $notes) {
                $summaryLines.Add('  - ' + $n)
            }
        }
        [System.IO.File]::WriteAllLines((Join-Path $stagingDir 'diagnostics_summary.txt'), $summaryLines.ToArray(), [System.Text.Encoding]::UTF8)

        # Stage 5: Package ZIP
        [void](Compress-DiagnosticBundle -StagingDir $stagingDir -ZipPath $zipPath -Notes $notes)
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
    Exit-SessionGuards
}

exit $exitCode

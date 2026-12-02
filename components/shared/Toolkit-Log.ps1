# ============================================================================
# Component : Toolkit-Log
# Version   : 1.1.1
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: nothing
# Purpose   : Very verbose run log kept in a folder next to the script, never shown
#             in the terminal. Opt-out with $env:TOOLKIT_NO_LOG = '1' (/NoLog).
#             Folder: <PreferredDir>\logs (the script's own folder) and nowhere else;
#             when it cannot be written, logging is off and one warning line says so.
#             Per run: <Prefix>_Debug_<computer>_<time>.log (every trace line) and
#             <Prefix>_Transcript_<computer>_<time>.log (what the terminal showed).
#             The newest 20 runs per prefix are kept, older ones are deleted.
#               Initialize-ToolkitLog   - create the log, write the environment
#                                         snapshot, start the transcript, return the path
#               Write-ToolkitLog        - console line (Write-Host, colored) + log line
#               Write-ToolkitDebugOnly  - log line only (kept for older callers)
#               Write-ToolkitTrace      - log line only, with a category and the time
#                                         since the run started: Write-ToolkitTrace 'REG' '...'
#               Write-ToolkitError      - log an error record in full (type, message,
#                                         inner exceptions, script stack); log only
#               Get-ToolkitLogPath      - the current debug log path ('' when logging is off)
#               Stop-ToolkitLog         - footer with exit code and duration + Stop-Transcript
#             Call Stop-ToolkitLog BEFORE Exit-ToolkitAltBuffer so the replayed
#             output is not written to the transcript a second time.
# Source    : Write-ToolkitLog.ps1 from the Audit Mode / Sysprep repo, v3.1.0.
#             1.0.1: Start-Transcript uses -LiteralPath (a folder name with [ or ] is
#             read as a wildcard with -Path).
#             1.1.0: script-folder-only logging, environment snapshot, Write-ToolkitTrace,
#             Write-ToolkitError, rotation. The %PUBLIC% and %TEMP% fallbacks are gone.
# ============================================================================
Set-StrictMode -Version 2.0

$script:ToolkitLogPath        = ''
$script:ToolkitTranscriptPath = ''
$script:ToolkitTranscriptOn   = $false
$script:ToolkitLogStartUtc    = [DateTime]::UtcNow
$script:ToolkitUtf8NoBom      = New-Object System.Text.UTF8Encoding($false)
$script:ToolkitLogKeepRuns    = 20

function Add-ToolkitLogLine {
    param([string]$Level, [string]$Message)
    if ([string]::IsNullOrWhiteSpace($script:ToolkitLogPath)) { return }
    try {
        $ts = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss.fff')
        $line = '[' + $ts + '] '
        if (-not [string]::IsNullOrEmpty($Level)) { $line += '[' + $Level + '] ' }
        [System.IO.File]::AppendAllText($script:ToolkitLogPath, ($line + $Message + [Environment]::NewLine), $script:ToolkitUtf8NoBom)
    } catch {}
}

function Remove-ToolkitOldLogs {
    # Runs before the new log exists: keep one fewer so the total after this run is the limit.
    param([string]$Dir, [string]$Prefix)
    try {
        foreach ($kind in @('_Debug_', '_Transcript_')) {
            $files = @(Get-ChildItem -LiteralPath $Dir -Filter ($Prefix + $kind + '*.log') -File -ErrorAction Stop | Sort-Object LastWriteTime -Descending)
            if ($files.Count -gt ($script:ToolkitLogKeepRuns - 1)) {
                foreach ($f in @($files | Select-Object -Skip ($script:ToolkitLogKeepRuns - 1))) {
                    try { [System.IO.File]::Delete($f.FullName) } catch {}
                }
            }
        }
    } catch {}
}

function Write-ToolkitEnvironmentSnapshot {
    # Everything a support engineer asks for first, written once at the start of the log.
    # Every read is guarded: a failing read becomes a line, never an error.
    $snap = {
        param([string]$Name, [scriptblock]$Read)
        $v = ''
        try { $v = [string](& $Read) } catch { $v = '(unavailable: ' + $_.Exception.Message + ')' }
        Add-ToolkitLogLine 'ENV' ($Name.PadRight(16) + ': ' + $v)
    }
    & $snap 'Tool' { $env:TOOL_NAME + ' ' + $env:TOOL_VERSION + ' (' + $env:TOOLKIT_LAUNCHER_VERSION + ')' }
    & $snap 'Script' { $env:SCRIPT_PATH }
    & $snap 'Arguments' { $env:TK_FWD + ' ' + $env:TOOLKIT_TOOL_ARGS }
    & $snap 'Process' { 'PID ' + $PID + ' | ' + [Diagnostics.Process]::GetCurrentProcess().ProcessName + ' | 64BitProcess=' + [Environment]::Is64BitProcess + ' | 64BitOS=' + [Environment]::Is64BitOperatingSystem }
    & $snap 'PowerShell' { $PSVersionTable.PSVersion.ToString() + ' (' + $PSVersionTable.PSEdition + ') CLR ' + [Environment]::Version }
    & $snap 'Language mode' { $ExecutionContext.SessionState.LanguageMode }
    & $snap 'Execution policy' { (Get-ExecutionPolicy -List | ForEach-Object { [string]$_.Scope + '=' + [string]$_.ExecutionPolicy }) -join ', ' }
    & $snap 'Culture' { [Globalization.CultureInfo]::CurrentCulture.Name + ' | UI ' + [Globalization.CultureInfo]::CurrentUICulture.Name + ' | OEM CP ' + [Console]::OutputEncoding.CodePage }
    & $snap 'User' { $env:USERDOMAIN + '\' + $env:USERNAME + ' | SID ' + [Security.Principal.WindowsIdentity]::GetCurrent().User.Value }
    & $snap 'Elevated' { (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) }
    & $snap 'Console' { 'WT_SESSION=' + $(if ($env:WT_SESSION) { 'yes' } else { 'no' }) + ' | input redirected=' + [Console]::IsInputRedirected + ' | output redirected=' + [Console]::IsOutputRedirected + ' | window ' + $Host.UI.RawUI.WindowSize.Width + 'x' + $Host.UI.RawUI.WindowSize.Height }
    & $snap 'Windows' {
        $k = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop
        [string]$k.ProductName + ' ' + [string]$k.DisplayVersion + ' build ' + [string]$k.CurrentBuildNumber + '.' + [string]$k.UBR + ' (' + [string]$k.EditionID + ', ' + [string]$k.InstallationType + ')'
    }
    & $snap 'Memory' {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        'free ' + [math]::Round($os.FreePhysicalMemory / 1024) + ' MB of ' + [math]::Round($os.TotalVisibleMemorySize / 1024) + ' MB | last boot ' + $os.LastBootUpTime
    }
    & $snap 'System drive' {
        $d = New-Object System.IO.DriveInfo($env:SystemDrive)
        $env:SystemDrive + ' free ' + [math]::Round($d.AvailableFreeSpace / 1GB, 1) + ' GB of ' + [math]::Round($d.TotalSize / 1GB, 1) + ' GB (' + $d.DriveFormat + ')'
    }
    & $snap 'Log folder' { [System.IO.Path]::GetDirectoryName($script:ToolkitLogPath) }
    & $snap 'Environment' {
        (Get-ChildItem Env: | Where-Object { $_.Name -like 'TOOLKIT_*' -or $_.Name -like 'TOOL_*' -or $_.Name -in @('SCRIPT_DIR', 'PS5_EXE', 'PROCESSOR_ARCHITECTURE', 'PROCESSOR_ARCHITEW6432') } | Sort-Object Name | ForEach-Object { $_.Name + '=' + $_.Value }) -join ' | '
    }
    & $snap 'Modules' { (Get-Module | ForEach-Object { $_.Name + ' ' + $_.Version }) -join ', ' }
}

function Initialize-ToolkitLog {
    param(
        [Parameter(Mandatory = $false)]
        [string]$PreferredDir = '',
        [Parameter(Mandatory = $false)]
        [string]$Prefix = 'Toolkit',
        [Parameter(Mandatory = $false)]
        [string]$FallbackFolderName = ''
    )
    # $FallbackFolderName is accepted so existing callers keep working; it is no longer used.
    $script:ToolkitLogStartUtc = [DateTime]::UtcNow
    if ($env:TOOLKIT_NO_LOG -eq '1') {
        $script:ToolkitLogPath = ''
        return ''
    }
    if ([string]::IsNullOrWhiteSpace($PreferredDir)) { $PreferredDir = [string]$env:SCRIPT_DIR }
    if ([string]::IsNullOrWhiteSpace($PreferredDir)) { $PreferredDir = (Get-Location).Path }

    $logDir = Join-Path $PreferredDir 'logs'
    try {
        if (-not (Test-Path -LiteralPath $logDir)) {
            [void][System.IO.Directory]::CreateDirectory($logDir)
        }
        $probe = Join-Path $logDir ('.write_test_' + [Guid]::NewGuid().ToString('N'))
        [System.IO.File]::WriteAllText($probe, 'ok', $script:ToolkitUtf8NoBom)
        Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
    } catch {
        $script:ToolkitLogPath = ''
        Write-Host ('[WARN] Logging is off: the folder ' + $logDir + ' cannot be written (' + $_.Exception.Message + '). Copy the script to a writable folder to keep a log.') -ForegroundColor Yellow
        return ''
    }

    $stamp = (Get-Date).ToString('yyyyMMdd_HHmmss')
    $comp  = if ([string]::IsNullOrWhiteSpace($env:COMPUTERNAME)) { 'LOCALHOST' } else { $env:COMPUTERNAME }
    Remove-ToolkitOldLogs -Dir $logDir -Prefix $Prefix
    $script:ToolkitLogPath        = Join-Path $logDir ($Prefix + '_Debug_' + $comp + '_' + $stamp + '.log')
    $script:ToolkitTranscriptPath = Join-Path $logDir ($Prefix + '_Transcript_' + $comp + '_' + $stamp + '.log')

    $header = @(
        '============================================================================',
        ('Session Start : ' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss zzz')),
        ('Computer      : ' + $comp),
        ('Debug log     : very verbose, written here only, never shown in the terminal'),
        '============================================================================'
    )
    try {
        [System.IO.File]::WriteAllLines($script:ToolkitLogPath, $header, $script:ToolkitUtf8NoBom)
    } catch {
        $script:ToolkitLogPath = ''
        return ''
    }
    Write-ToolkitEnvironmentSnapshot

    try {
        Start-Transcript -LiteralPath $script:ToolkitTranscriptPath -Force -ErrorAction Stop | Out-Null
        $script:ToolkitTranscriptOn = $true
    } catch {
        $script:ToolkitTranscriptOn = $false
        Add-ToolkitLogLine 'WARN' ('Transcript did not start: ' + $_.Exception.Message)
    }

    return $script:ToolkitLogPath
}

function Get-ToolkitLogPath {
    return $script:ToolkitLogPath
}

function Write-ToolkitDebugOnly {
    param(
        [Parameter(Mandatory = $false)]
        [AllowEmptyString()]
        [string]$Message = ''
    )
    Add-ToolkitLogLine 'DEBUG' $Message
}

function Write-ToolkitTrace {
    # Log only. Category is a short upper-case word (CMD, REG, WMI, STEP, NET ...); the
    # number is milliseconds since the run started, so slow steps stand out.
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [string]$Category,
        [Parameter(Mandatory = $false, Position = 1)]
        [AllowEmptyString()]
        [string]$Message = ''
    )
    if ([string]::IsNullOrWhiteSpace($script:ToolkitLogPath)) { return }
    $ms = [int64]([DateTime]::UtcNow - $script:ToolkitLogStartUtc).TotalMilliseconds
    Add-ToolkitLogLine 'TRACE' ('+' + $ms + 'ms ' + $Category + ' ' + $Message)
}

function Write-ToolkitError {
    # Log only: the whole error, so the terminal can stay short.
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        $ErrorRecord,
        [Parameter(Mandatory = $false, Position = 1)]
        [string]$Context = ''
    )
    if ([string]::IsNullOrWhiteSpace($script:ToolkitLogPath)) { return }
    try {
        $ex = $null
        if ($ErrorRecord -is [System.Management.Automation.ErrorRecord]) { $ex = $ErrorRecord.Exception } else { $ex = $ErrorRecord }
        Add-ToolkitLogLine 'ERROR' ($Context + ' ' + $ex.GetType().FullName + ': ' + $ex.Message)
        if ($ErrorRecord -is [System.Management.Automation.ErrorRecord]) {
            Add-ToolkitLogLine 'ERROR' ('  at ' + $ErrorRecord.InvocationInfo.PositionMessage.Replace([Environment]::NewLine, ' | '))
            if ($ErrorRecord.ScriptStackTrace) { Add-ToolkitLogLine 'ERROR' ('  stack ' + $ErrorRecord.ScriptStackTrace.Replace([Environment]::NewLine, ' | ')) }
        }
        $inner = $ex.InnerException
        $depth = 0
        while ($null -ne $inner -and $depth -lt 8) {
            Add-ToolkitLogLine 'ERROR' ('  inner ' + $inner.GetType().FullName + ': ' + $inner.Message)
            $inner = $inner.InnerException
            $depth++
        }
    } catch {}
}

function Write-ToolkitLog {
    param(
        [Parameter(Mandatory = $false, Position = 0)]
        [AllowEmptyString()]
        [string]$Message = '',
        [Parameter(Mandatory = $false, Position = 1)]
        [string]$Color = 'White'
    )
    try {
        if ([string]::IsNullOrEmpty($Message)) {
            Write-Host ''
        } else {
            Write-Host $Message -ForegroundColor $Color
        }
    } catch {
        Write-Host $Message
    }
    Add-ToolkitLogLine '' $Message
}

function Stop-ToolkitLog {
    param(
        [Parameter(Mandatory = $false)]
        [int]$ExitCode = 0
    )
    if (-not [string]::IsNullOrWhiteSpace($script:ToolkitLogPath)) {
        $secs = [math]::Round(([DateTime]::UtcNow - $script:ToolkitLogStartUtc).TotalSeconds, 1)
        Add-ToolkitLogLine '' ('Session End | ExitCode=' + $ExitCode + ' | ' + $secs + ' s')
    }
    if ($script:ToolkitTranscriptOn) {
        try { Stop-Transcript | Out-Null } catch {}
        $script:ToolkitTranscriptOn = $false
    }
}

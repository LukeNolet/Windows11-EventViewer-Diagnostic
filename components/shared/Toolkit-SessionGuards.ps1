# ============================================================================
# Component : Toolkit-SessionGuards
# Version   : 1.0.1
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: console/Toolkit-ScrollbackReplay.ps1 (Enter-/Exit-ToolkitAltBuffer)
# Purpose   : Session-only console and power guards. Nothing is written to the
#             registry or the power plan; everything is restored on exit.
#               - QuickEdit off while running (a stray click can't pause the run)
#               - Idle sleep blocked while running (SetThreadExecutionState)
#               - VT processing enabled on conhost.exe so escape codes work
#               - No-scroll alternate buffer (default on, -AllowScroll to skip)
#               - Windows Terminal taskbar progress (OSC 9;4)
#             Exit-ToolkitSessionGuards restores QuickEdit FIRST, then leaves
#             the alternate buffer and replays the session output, so the
#             operator can scroll back and select/copy text immediately.
# Source    : Merged from Windows11-EventViewer-Diagnostic v2.5.0
#             (Session-Guards.ps1) and Windows11-AuditMode-Sysprep v3.1.0
#             (Repair-ConsoleProgress.ps1).
#             1.0.1: VT support is checked on the console itself, not assumed from
#             WT_SESSION. A console window started from Windows Terminal (for
#             example with "start" or a second UAC prompt) inherits WT_SESSION
#             but is conhost.exe; without VT on, the no-scroll and taskbar escape
#             codes were printed as text there.
# ============================================================================
Set-StrictMode -Version 2.0

$script:ToolkitGuardWin32Loaded      = $false
$script:ToolkitGuardInputHandle      = [IntPtr]::Zero
$script:ToolkitGuardInputMode        = [uint32]0
$script:ToolkitGuardInputModeSaved   = $false
$script:ToolkitGuardOutputHandle     = [IntPtr]::Zero
$script:ToolkitGuardOutputMode       = [uint32]0
$script:ToolkitGuardOutputModeSaved  = $false
$script:ToolkitGuardSleepActive      = $false
$script:ToolkitGuardIsWindowsTerminal = (-not [string]::IsNullOrEmpty($env:WT_SESSION))
$script:ToolkitGuardVtOk             = $true

function Initialize-ToolkitGuardInterop {
    if ($script:ToolkitGuardWin32Loaded) { return }
    if ($null -ne ('ToolkitConsoleGuard' -as [type])) {
        $script:ToolkitGuardWin32Loaded = $true
        return
    }
    $csCode = @'
using System;
using System.Runtime.InteropServices;

public static class ToolkitConsoleGuard {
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
        $script:ToolkitGuardWin32Loaded = $true
    } catch {
        $script:ToolkitGuardWin32Loaded = $false
    }
}

function Set-ToolkitTaskbarProgress {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateRange(0, 4)]
        [int]$State,
        [Parameter(Mandatory = $false)]
        [int]$Percent = 0
    )
    if (-not $script:ToolkitGuardIsWindowsTerminal -or -not $script:ToolkitGuardVtOk) { return }
    $p = [Math]::Max(0, [Math]::Min(100, $Percent))
    try {
        [Console]::Write(('{0}]9;4;{1};{2}{3}' -f [char]27, $State, $p, [char]7))
    } catch {}
}

function Enter-ToolkitSessionGuards {
    param(
        [Parameter(Mandatory = $false)]
        [bool]$AllowScroll = $false,
        [Parameter(Mandatory = $false)]
        [bool]$NonInteractive = $false
    )
    Initialize-ToolkitGuardInterop
    $invalidHandle = New-Object System.IntPtr(-1)
    $quickEditOff = $false
    $vtReady = $false
    $vtKnown = $false

    if ($script:ToolkitGuardWin32Loaded) {
        # 1. Idle sleep guard
        try {
            $flags = [uint32]([ToolkitConsoleGuard]::ES_CONTINUOUS -bor [ToolkitConsoleGuard]::ES_SYSTEM_REQUIRED)
            $script:ToolkitGuardSleepActive = ([ToolkitConsoleGuard]::SetThreadExecutionState($flags) -ne 0)
        } catch {
            $script:ToolkitGuardSleepActive = $false
        }

        # 2. QuickEdit off (original input mode saved for exact restore)
        try {
            $hIn = [ToolkitConsoleGuard]::GetStdHandle([ToolkitConsoleGuard]::STD_INPUT_HANDLE)
            $mode = [uint32]0
            if ($hIn -ne [IntPtr]::Zero -and $hIn -ne $invalidHandle -and [ToolkitConsoleGuard]::GetConsoleMode($hIn, [ref]$mode)) {
                $script:ToolkitGuardInputHandle = $hIn
                $script:ToolkitGuardInputMode = $mode
                $clearMask = [uint32]([uint32]::MaxValue -bxor [ToolkitConsoleGuard]::ENABLE_QUICK_EDIT_MODE)
                $newMode = [uint32](([uint32]$mode -band $clearMask) -bor [ToolkitConsoleGuard]::ENABLE_EXTENDED_FLAGS)
                if ([ToolkitConsoleGuard]::SetConsoleMode($hIn, $newMode)) {
                    $script:ToolkitGuardInputModeSaved = $true
                    $quickEditOff = $true
                }
            }
        } catch {}

        # 3. VT processing so the alternate buffer and taskbar escape codes work. Checked
        #    on the console itself, also when WT_SESSION is set (see 1.0.1 above).
        try {
            $hOut = [ToolkitConsoleGuard]::GetStdHandle([ToolkitConsoleGuard]::STD_OUTPUT_HANDLE)
            $outMode = [uint32]0
            $vtBit = [ToolkitConsoleGuard]::ENABLE_VIRTUAL_TERMINAL_PROCESSING
            if ($hOut -ne [IntPtr]::Zero -and $hOut -ne $invalidHandle -and [ToolkitConsoleGuard]::GetConsoleMode($hOut, [ref]$outMode)) {
                $vtKnown = $true
                if (([uint32]$outMode -band $vtBit) -ne 0) {
                    $vtReady = $true
                } elseif ([ToolkitConsoleGuard]::SetConsoleMode($hOut, [uint32]([uint32]$outMode -bor $vtBit))) {
                    $script:ToolkitGuardOutputHandle = $hOut
                    $script:ToolkitGuardOutputMode = $outMode
                    $script:ToolkitGuardOutputModeSaved = $true
                    $vtReady = $true
                }
            }
        } catch {}
    }
    # Output redirected or the console API unavailable: fall back to what WT_SESSION says
    if (-not $vtKnown) { $vtReady = $script:ToolkitGuardIsWindowsTerminal }
    $script:ToolkitGuardVtOk = $vtReady

    # 4. No-scroll alternate buffer (interactive, VT-capable, not redirected, no /AllowScroll)
    $noScroll = $false
    $interactiveOut = $false
    try {
        $interactiveOut = (-not $NonInteractive) -and [Environment]::UserInteractive -and (-not [Console]::IsOutputRedirected)
    } catch {
        $interactiveOut = $false
    }
    if ((-not $AllowScroll) -and $interactiveOut -and $vtReady) {
        $noScroll = Enter-ToolkitAltBuffer
    }

    return [PSCustomObject]@{
        Host         = $(if ($script:ToolkitGuardIsWindowsTerminal) { 'Windows Terminal' } else { 'Console Host' })
        QuickEditOff = $quickEditOff
        SleepGuard   = $script:ToolkitGuardSleepActive
        NoScroll     = $noScroll
        VtReady      = $vtReady
    }
}

function Exit-ToolkitSessionGuards {
    param(
        [Parameter(Mandatory = $false)]
        [switch]$NoReplay
    )
    Set-ToolkitTaskbarProgress -State 0 -Percent 0

    # Restore QuickEdit before the replay so the operator can select text at once
    if ($script:ToolkitGuardWin32Loaded -and $script:ToolkitGuardInputModeSaved) {
        try {
            $restoreMode = [uint32]([uint32]$script:ToolkitGuardInputMode -bor [ToolkitConsoleGuard]::ENABLE_EXTENDED_FLAGS)
            [void][ToolkitConsoleGuard]::SetConsoleMode($script:ToolkitGuardInputHandle, $restoreMode)
        } catch {}
        $script:ToolkitGuardInputModeSaved = $false
    }

    # Leave the alternate buffer (needs VT still on) and replay the session output
    if ($NoReplay) {
        Exit-ToolkitAltBuffer -NoReplay
    } else {
        Exit-ToolkitAltBuffer
    }

    if ($script:ToolkitGuardWin32Loaded -and $script:ToolkitGuardOutputModeSaved) {
        try { [void][ToolkitConsoleGuard]::SetConsoleMode($script:ToolkitGuardOutputHandle, $script:ToolkitGuardOutputMode) } catch {}
        $script:ToolkitGuardOutputModeSaved = $false
    }

    if ($script:ToolkitGuardWin32Loaded -and $script:ToolkitGuardSleepActive) {
        try { [void][ToolkitConsoleGuard]::SetThreadExecutionState([ToolkitConsoleGuard]::ES_CONTINUOUS) } catch {}
        $script:ToolkitGuardSleepActive = $false
    }
}

# Session-Guards.ps1 -- Module 1: Session-Only Win32 Guards, Universal VT No-Scroll & Terminal Progress
# Version: 2.5.0 (Extracted from standalone Invoke-EventViewerDiagnostics.cmd)
# Encoding: Pure 7-bit ASCII, strict CRLF, zero BOM. Dot-source in PowerShell 5.1+ / 7.x.
# Requires: Toolkit-ScrollbackReplay.ps1 (dot-source it first; provides Enter-/Exit-ToolkitAltBuffer
#           and Wait-ToolkitExitKey).
Set-StrictMode -Version 2.0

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

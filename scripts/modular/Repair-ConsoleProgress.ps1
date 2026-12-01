# Repair-ConsoleProgress.ps1 -- Emergency Terminal Progress, VT Alt-Buffer & QuickEdit Reset
# Version: 2.5.0 (Standalone Recovery Utility for Windows Terminal & conhost.exe)
# Encoding: Pure 7-bit ASCII, strict CRLF, zero BOM.
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

function Repair-ConsoleProgress {
    [CmdletBinding()]
    param(
        [switch]$RestoreQuickEdit
    )

    $esc = [char]27
    $bel = [char]7

    # 1. Clear Windows Terminal OSC 9;4 taskbar progress and exit VT alternate screen buffer if active
    try {
        if (-not [Console]::IsOutputRedirected) {
            [Console]::Write("$esc]9;4;0;0$bel")
            [Console]::Write("$esc[?1049l")
            [Console]::Write("$esc[0m")
        }
    } catch {
        # Ignore non-interactive or redirected console hosts
    }

    # 2. Optionally re-enable QuickEdit + ExtendedFlags on STD_INPUT_HANDLE (-10)
    if ($RestoreQuickEdit) {
        if (-not ('EvdConsoleRepair' -as [type])) {
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class EvdConsoleRepair {
    public const int STD_INPUT_HANDLE = -10;
    public const uint ENABLE_QUICK_EDIT_MODE = 0x0040;
    public const uint ENABLE_EXTENDED_FLAGS = 0x0080;
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern IntPtr GetStdHandle(int nStdHandle);
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool GetConsoleMode(IntPtr hConsoleHandle, out uint lpMode);
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool SetConsoleMode(IntPtr hConsoleHandle, uint dwMode);
}
'@
        }
        $hIn = [EvdConsoleRepair]::GetStdHandle([EvdConsoleRepair]::STD_INPUT_HANDLE)
        [uint32]$mode = 0
        if ([EvdConsoleRepair]::GetConsoleMode($hIn, [ref]$mode)) {
            $restored = ($mode -bor [EvdConsoleRepair]::ENABLE_QUICK_EDIT_MODE -bor [EvdConsoleRepair]::ENABLE_EXTENDED_FLAGS)
            [void][EvdConsoleRepair]::SetConsoleMode($hIn, $restored)
        }
    }

    Write-Host "[OK] Terminal progress indicator (OSC 9;4) and VT alternate screen state reset."
}

if ($MyInvocation.InvocationName -ne '.') {
    Repair-ConsoleProgress @args
}

# ============================================================================
# Component : Toolkit-Confirm
# Version   : 1.0.1
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: optional console/Toolkit-Activity.ps1 (title and taskbar show
#             WAITING FOR INPUT while the prompt is open)
# Purpose   : Typed-word confirmation for actions that could cause problems on
#             the system (repairs, reboots, policy or firmware changes, Sysprep,
#             BitLocker suspension). The operator must type a caller-chosen word
#             such as REPAIR or RESTART and press ENTER. A single stray key,
#             ENTER on its own, or a timeout never confirms.
#               Read-ToolkitTypedConfirmation - returns $true or $false
#
# Rules
#   - Returns a plain [bool]. $true only when the typed text equals -Word
#     (case-insensitive, surrounding spaces ignored).
#   - ESC, an empty ENTER, a timeout, or -MaxAttempts wrong answers return
#     $false. Ctrl+C keeps its normal meaning (stops the script).
#   - Non-interactive runs (-NonInteractive $true, TOOLKIT_NONINTERACTIVE=1,
#     redirected input, no console) return $false, so unattended runs skip
#     risky steps by default. To pre-approve one step in an unattended run, set
#     the environment variable TOOLKIT_CONFIRM to the same word before starting
#     the tool (for example: set TOOLKIT_CONFIRM=REPAIR). Only that word is
#     approved; any other risky step is still skipped.
#   - Keys typed before the prompt appeared are discarded first, so type-ahead
#     cannot answer it.
#   - The prompt and the outcome are written with Write-Host, so they appear in
#     the log, the transcript and the scrollback replay. The typed text itself
#     is echoed on screen only.
# ============================================================================
Set-StrictMode -Version 2.0

function Test-ToolkitConfirmConsole {
    if ($env:TOOLKIT_NONINTERACTIVE -eq '1') { return $false }
    try {
        if (-not [Environment]::UserInteractive) { return $false }
        if ([Console]::IsInputRedirected) { return $false }
        [void][Console]::KeyAvailable
        return $true
    } catch {
        return $false
    }
}

function Read-ToolkitTypedConfirmation {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9]{3,24}$')]
        [string]$Word,

        [Parameter(Mandatory = $true)]
        [Alias('Action')]
        [string]$Prompt,

        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [string[]]$Details = @(),

        [Parameter(Mandatory = $false)]
        [ValidateRange(0, 3600)]
        [int]$TimeoutSeconds = 300,

        [Parameter(Mandatory = $false)]
        [ValidateRange(1, 10)]
        [int]$MaxAttempts = 3,

        [Parameter(Mandatory = $false)]
        [bool]$NonInteractive = $false
    )

    $wordUpper = $Word.ToUpperInvariant()
    $rule = '----------------------------------------------------------------------------'

    $interactive = (-not $NonInteractive) -and (Test-ToolkitConfirmConsole)
    if (-not $interactive) {
        $pre = [string]$env:TOOLKIT_CONFIRM
        if (-not [string]::IsNullOrWhiteSpace($pre) -and $pre.Trim().ToUpperInvariant() -eq $wordUpper) {
            Write-Host ('[CONFIRMED] ' + $Prompt + ' (pre-approved: TOOLKIT_CONFIRM=' + $wordUpper + ')') -ForegroundColor Yellow
            return $true
        }
        Write-Host ('[SKIPPED] ' + $Prompt) -ForegroundColor Yellow
        Write-Host ('          This step needs the typed word ' + $wordUpper + ' and the run is non-interactive.') -ForegroundColor Yellow
        Write-Host ('          To allow it unattended, set TOOLKIT_CONFIRM=' + $wordUpper + ' before starting the tool.') -ForegroundColor Yellow
        return $false
    }

    Write-Host ''
    Write-Host $rule -ForegroundColor Yellow
    Write-Host ' CONFIRMATION REQUIRED' -ForegroundColor Yellow
    Write-Host (' ' + $Prompt) -ForegroundColor White
    foreach ($d in @($Details)) {
        if (-not [string]::IsNullOrWhiteSpace($d)) { Write-Host ('   - ' + $d) -ForegroundColor Gray }
    }
    Write-Host $rule -ForegroundColor Yellow

    $waitCmd = Get-Command -Name Set-ToolkitActivityWaiting -CommandType Function -ErrorAction SilentlyContinue
    if ($null -ne $waitCmd) { try { Set-ToolkitActivityWaiting -Waiting $true } catch {} }
    try {
        return (Read-ToolkitConfirmAttempts -WordUpper $wordUpper -Prompt $Prompt -TimeoutSeconds $TimeoutSeconds -MaxAttempts $MaxAttempts)
    } finally {
        if ($null -ne $waitCmd) { try { Set-ToolkitActivityWaiting -Waiting $false } catch {} }
    }
}

function Read-ToolkitConfirmAttempts {
    param(
        [string]$WordUpper,
        [string]$Prompt,
        [int]$TimeoutSeconds,
        [int]$MaxAttempts
    )
    $attempt = 0
    while ($attempt -lt $MaxAttempts) {
        $attempt++
        $hint = ' Type ' + $wordUpper + ' and press ENTER to continue. ESC or ENTER alone cancels'
        if ($TimeoutSeconds -gt 0) { $hint += ' (cancels after ' + $TimeoutSeconds + 's)' }
        Write-Host ($hint + '.') -ForegroundColor Yellow
        $answer = Read-ToolkitConfirmLine -TimeoutSeconds $TimeoutSeconds -Label ('Type ' + $wordUpper + ': ')
        if ($null -eq $answer) {
            Write-Host '[CANCELLED] No confirmation given. The step was skipped.' -ForegroundColor Yellow
            return $false
        }
        $clean = $answer.Trim()
        if ($clean.Length -eq 0) {
            Write-Host '[CANCELLED] Nothing was typed. The step was skipped.' -ForegroundColor Yellow
            return $false
        }
        if ($clean.ToUpperInvariant() -eq $wordUpper) {
            Write-Host ('[CONFIRMED] ' + $Prompt) -ForegroundColor Green
            return $true
        }
        $left = $MaxAttempts - $attempt
        if ($left -gt 0) {
            Write-Host ('[WARN] That does not match ' + $wordUpper + '. ' + $left + ' attempt(s) left.') -ForegroundColor Yellow
        }
    }
    Write-Host '[CANCELLED] The word did not match. The step was skipped.' -ForegroundColor Yellow
    return $false
}

# Reads one line with ESC-to-cancel and an optional timeout. Returns the typed
# text, or $null on ESC / timeout. Falls back to Read-Host when the console key
# APIs are not available (for example in the PowerShell ISE).
function Read-ToolkitConfirmLine {
    param(
        [int]$TimeoutSeconds = 0,
        [string]$Label = '> '
    )
    try {
        while ([Console]::KeyAvailable) { [void][Console]::ReadKey($true) }
    } catch {
        try { return [string](Read-Host $Label.TrimEnd(':', ' ')) } catch { return $null }
    }

    [Console]::Write($Label)
    $sb = New-Object System.Text.StringBuilder
    $deadline = $null
    if ($TimeoutSeconds -gt 0) { $deadline = (Get-Date).AddSeconds($TimeoutSeconds) }
    while ($true) {
        if (-not [Console]::KeyAvailable) {
            if ($null -ne $deadline -and (Get-Date) -ge $deadline) {
                [Console]::WriteLine('')
                return $null
            }
            Start-Sleep -Milliseconds 50
            continue
        }
        $k = [Console]::ReadKey($true)
        if ($k.Key -eq [ConsoleKey]::Enter) {
            [Console]::WriteLine('')
            return $sb.ToString()
        }
        if ($k.Key -eq [ConsoleKey]::Escape) {
            [Console]::WriteLine('')
            return $null
        }
        if ($k.Key -eq [ConsoleKey]::Backspace) {
            if ($sb.Length -gt 0) {
                [void]$sb.Remove($sb.Length - 1, 1)
                [Console]::Write(([string][char]8 + ' ' + [string][char]8))
            }
            continue
        }
        $ch = $k.KeyChar
        if ([int]$ch -ge 32 -and [int]$ch -lt 127 -and $sb.Length -lt 64) {
            [void]$sb.Append($ch)
            [Console]::Write([string]$ch)
        }
    }
}

# ============================================================================
# Component : Toolkit-TimedChoice
# Version   : 1.1.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: Test-ToolkitInteractiveSession (core/Toolkit-SafeHelpers.ps1);
#             optional console/Toolkit-Activity.ps1 (WAITING FOR INPUT state)
# Purpose   : Single-key menu prompt with a timeout and a default, using the
#             inbox %SystemRoot%\System32\choice.exe.
# Fix       : Earlier copies ran `& choice.exe ... | Out-Host`. Piping makes
#             PowerShell read choice.exe's output line by line, and the prompt
#             has no newline, so it only appeared AFTER the keypress/timeout
#             and the menu looked frozen. choice.exe now runs through
#             Start-Process -NoNewWindow -Wait, writing straight to the console,
#             and the answer comes from its exit code. The chosen value is
#             echoed with Write-Host so it also appears in logs and the
#             scrollback replay.
# ============================================================================
Set-StrictMode -Version 2.0

function Read-ToolkitTimedChoice {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Prompt,
        [Parameter(Mandatory = $true)]
        [string]$Choices,
        [Parameter(Mandatory = $true)]
        [string]$DefaultChoice,
        [Parameter(Mandatory = $false)]
        [ValidateRange(1, 9999)]
        [int]$TimeoutSeconds = 30,
        [Parameter(Mandatory = $false)]
        [bool]$NonInteractive = $false
    )
    if ($NonInteractive -or -not (Test-ToolkitInteractiveSession)) {
        return $DefaultChoice
    }
    $choiceExe = Join-Path $env:SystemRoot 'System32\choice.exe'
    if (-not (Test-Path -LiteralPath $choiceExe)) {
        return $DefaultChoice
    }
    # choice.exe /M text cannot contain double quotes
    $safePrompt = $Prompt.Replace([string][char]34, "'")
    $argLine = '/C ' + $Choices + ' /T ' + $TimeoutSeconds + ' /D ' + $DefaultChoice + ' /N /M ' + [char]34 + $safePrompt + [char]34
    $code = -1
    $waitCmd = Get-Command -Name Set-ToolkitActivityWaiting -CommandType Function -ErrorAction SilentlyContinue
    if ($null -ne $waitCmd) { try { Set-ToolkitActivityWaiting -Waiting $true } catch {} }
    try {
        $proc = Start-Process -FilePath $choiceExe -ArgumentList $argLine -NoNewWindow -Wait -PassThru -ErrorAction Stop
        $code = [int]$proc.ExitCode
    } catch {
        $code = -1
    } finally {
        if ($null -ne $waitCmd) { try { Set-ToolkitActivityWaiting -Waiting $false } catch {} }
    }
    $picked = $DefaultChoice
    if ($code -ge 1 -and $code -le $Choices.Length) {
        $picked = $Choices.Substring($code - 1, 1)
    }
    Write-Host ('  Selected: ' + $picked) -ForegroundColor DarkGray
    return $picked
}

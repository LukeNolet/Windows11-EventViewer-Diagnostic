# ============================================================================
# Component : Toolkit-BoundedCommand
# Version   : 1.1.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: nothing
# Purpose   : Run a console program with a hard time limit and capture its output.
#               Invoke-ToolkitBoundedCommand - stdout lines, stderr text, exit code,
#                                              TimedOut (the program is stopped).
#             Invoke-ToolkitNativeCommand has no time limit and
#             Invoke-ToolkitProcessWithActivity never stops the program, so read-only
#             commands that can hang (dsregcmd, nltest, gpresult, w32tm, sc, netsh)
#             use this one. Output is read asynchronously, so a full pipe cannot block.
#             A relative program name is looked up in System32 first.
#             1.1.0: writes the command line, exit code and duration to the run log
#             (Write-ToolkitTrace from Toolkit-Log, when present; never on screen).
# Source    : Windows11-Intune-MDM-Diagnostic 1.0.0, renamed with the Toolkit-
#             prefix. Written there first, moved here so later tools reuse it.
# ============================================================================
Set-StrictMode -Version 2.0

# --- Bounded native command execution ----------------------------------------
# Invoke-ToolkitNativeCommand has no timeout and Invoke-ToolkitProcessWithActivity
# never stops the program, so short read-only commands (dsregcmd, nltest,
# gpresult, w32tm, sc, netsh) run here with a hard timeout instead. Output is
# read asynchronously so a full pipe cannot block the program.
function Invoke-ToolkitBoundedCommand {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [Parameter(Mandatory = $false)][string[]]$Arguments = @(),
        [Parameter(Mandatory = $false)][ValidateRange(1, 3600)][int]$TimeoutSeconds = 60
    )
    $result = [ordered]@{
        FilePath = $FilePath; Arguments = ($Arguments -join ' '); ExitCode = -1; TimedOut = $false
        Output = @(); ErrorText = ''; Started = $false; DurationSeconds = 0
    }
    $exe = $FilePath
    if (-not [System.IO.Path]::IsPathRooted($exe)) {
        $candidate = Join-Path ([Environment]::SystemDirectory) $exe
        if (Test-Path -LiteralPath $candidate) { $exe = $candidate }
    }
    if (-not (Test-Path -LiteralPath $exe)) {
        $result.ErrorText = 'Not found: ' + $FilePath
        return [PSCustomObject]$result
    }
    $quoted = New-Object System.Collections.Generic.List[string]
    foreach ($a in @($Arguments)) {
        if ($null -eq $a) { continue }
        if ($a -match '[\s"]') { $quoted.Add('"' + ($a -replace '"', '\"') + '"') } else { $quoted.Add($a) }
    }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.Arguments = ($quoted.ToArray() -join ' ')
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    try {
        [void]$p.Start()
        $result.Started = $true
        $outTask = $p.StandardOutput.ReadToEndAsync()
        $errTask = $p.StandardError.ReadToEndAsync()
        if (-not $p.WaitForExit($TimeoutSeconds * 1000)) {
            $result.TimedOut = $true
            try { $p.Kill() } catch {}
            try { [void]$p.WaitForExit(5000) } catch {}
        } else {
            $p.WaitForExit()
            $result.ExitCode = $p.ExitCode
        }
        $outText = ''
        $errText = ''
        try { if ($outTask.Wait(5000)) { $outText = $outTask.Result } } catch {}
        try { if ($errTask.Wait(5000)) { $errText = $errTask.Result } } catch {}
        $result.Output = @($outText -split "`r?`n" | Where-Object { $_ -ne $null })
        $result.ErrorText = $errText.Trim()
    } catch {
        $result.ErrorText = $_.Exception.Message
    } finally {
        $sw.Stop()
        $result.DurationSeconds = [Math]::Round($sw.Elapsed.TotalSeconds, 1)
        try { $p.Dispose() } catch {}
    }
    if (Test-Path -LiteralPath 'Function:\Write-ToolkitTrace') {
        Write-ToolkitTrace 'CMD' ($FilePath + ' ' + ($Arguments -join ' ') + ' => exit ' + $result.ExitCode + ', timed out=' + $result.TimedOut + ', ' + @($result.Output).Count + ' line(s), ' + $result.DurationSeconds + ' s')
    }
    return [PSCustomObject]$result
}

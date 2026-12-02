# ============================================================================
# Component : Toolkit-Activity
# Version   : 1.1.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: optional console/Toolkit-SessionGuards.ps1 (Set-ToolkitTaskbarProgress,
#             used for the Windows Terminal tab/taskbar indicator when loaded);
#             optional logging/Toolkit-Log.ps1 (1.1.0: every step is also written to
#             the run log through Write-ToolkitTrace, never on screen)
# Purpose   : Show that a tool is running and how far it has got WITHOUT
#             Write-Progress. Write-Progress draws a block at the top of the
#             window that does not survive the no-scroll alternate buffer,
#             leaves artifacts on conhost, is lost from logs, and does not move
#             while a native program (dism.exe, sfc.exe, chkdsk.exe) is busy.
#
#             Four indicators, all optional and all safe to call when the
#             console is redirected or non-interactive:
#               1. Step lines   "[06:14:02] Step 3 of 7: DISM ScanHealth"
#                               (Write-Host, so they are logged and replayed)
#               2. Live status  one line redrawn in place with a spinner,
#                               the step, the label, percent if known and the
#                               elapsed time. Never logged (it is transient).
#               3. Heartbeat    the window title changes every second
#                               "[/ RUNNING 03:12 3/7 42%] Tool - Label"
#                               from a background runspace, so the operator can
#                               see the script is alive even while the main
#                               thread is blocked in a long cmdlet or exe.
#               4. Taskbar      Windows Terminal tab/taskbar progress (OSC 9;4):
#                               percent when known, indeterminate otherwise,
#                               warning state (yellow) while waiting for input.
#
#   Start-ToolkitActivity            -Name <tool> [-TotalSteps <n>] [-NoHeartbeat]
#   Set-ToolkitActivityStep          -Step <n> -Label <text> [-Percent <0-100>]
#   Write-ToolkitActivityStatus      [-Text <text>] [-Percent <0-100>]
#   Clear-ToolkitActivityStatus
#   Set-ToolkitActivityWaiting       [-Waiting <bool>] [-Reason <text>]
#   Invoke-ToolkitProcessWithActivity -FilePath <exe> [-ArgumentList <string|string[]>]
#                                     [-Label <text>] [-LogPath <file>] [-Quiet]
#   Stop-ToolkitActivity             [-Result Completed|Failed|Cancelled]
#   Format-ToolkitDuration           -Duration <TimeSpan>
#
# Invoke-ToolkitProcessWithActivity runs a console program with its output
# redirected to a temporary file and follows that file: lines the program
# overwrites with carriage returns (progress bars such as
# "[=====   42.0%   ]" or "Verification 42% complete.") update the live status
# line and the percent instead of flooding the screen; every other line is
# printed once with Write-Host. sfc.exe writes UTF-16 when redirected and dism
# writes the OEM code page; both are detected. The program is never killed:
# if the script is stopped with Ctrl+C the program keeps running and a warning
# says so.
#
# 1.0.2: arguments are quoted with the Windows (CommandLineToArgvW) rules, so a
# value ending in a backslash ("C:\Mount Dir\") no longer swallows its closing
# quote; an exit code that cannot be read is reported as -1, never as 0.
#
# Call Stop-ToolkitActivity in the outermost finally block, BEFORE
# Exit-ToolkitSessionGuards, so the title and taskbar are restored first.
# ============================================================================
Set-StrictMode -Version 2.0

$script:ToolkitActivityState = [hashtable]::Synchronized(@{
    Name       = ''
    Label      = ''
    Step       = 0
    Total      = 0
    Percent    = -1
    Waiting    = $false
    Running    = $false
    StartedUtc = [DateTime]::UtcNow
    StepUtc    = [DateTime]::UtcNow
})
$script:ToolkitActivityLineVisible = $false
$script:ToolkitActivityLineWidth   = 0
$script:ToolkitActivitySpin        = 0
$script:ToolkitActivityOrigTitle   = $null
$script:ToolkitActivityHeartbeat   = $null
$script:ToolkitActivityTaskbarOk   = $false
$script:ToolkitActivityLastTaskbar = ''

function Format-ToolkitDuration {
    param(
        [Parameter(Mandatory = $true)]
        [TimeSpan]$Duration
    )
    $total = [int64][Math]::Floor($Duration.TotalSeconds)
    if ($total -lt 0) { $total = 0 }
    $h = [int64][Math]::Floor($total / 3600)
    $m = [int64][Math]::Floor(($total % 3600) / 60)
    $s = [int64]($total % 60)
    if ($h -gt 0) { return ('{0}h {1:00}m {2:00}s' -f $h, $m, $s) }
    if ($m -gt 0) { return ('{0}m {1:00}s' -f $m, $s) }
    return ('{0}s' -f $s)
}

function Test-ToolkitActivityLiveConsole {
    if ($env:TOOLKIT_NONINTERACTIVE -eq '1') { return $false }
    try {
        if (-not [Environment]::UserInteractive) { return $false }
        if ([Console]::IsOutputRedirected) { return $false }
        return $true
    } catch {
        return $false
    }
}

function Set-ToolkitActivityTaskbar {
    param([int]$State, [int]$Percent = 0)
    if (-not $script:ToolkitActivityTaskbarOk) { return }
    $key = [string]$State + ':' + [string]$Percent
    if ($key -eq $script:ToolkitActivityLastTaskbar) { return }
    $script:ToolkitActivityLastTaskbar = $key
    try { Set-ToolkitTaskbarProgress -State $State -Percent $Percent } catch {}
}

function Update-ToolkitActivityTaskbar {
    $st = $script:ToolkitActivityState
    if (-not $st.Running) { return }
    if ($st.Waiting) {
        $p = [Math]::Max(0, [int]$st.Percent)
        Set-ToolkitActivityTaskbar -State 4 -Percent $p
    } elseif ($st.Percent -ge 0) {
        Set-ToolkitActivityTaskbar -State 1 -Percent ([int]$st.Percent)
    } else {
        Set-ToolkitActivityTaskbar -State 3 -Percent 0
    }
}

function Start-ToolkitActivityHeartbeat {
    if ($null -ne $script:ToolkitActivityHeartbeat) { return }
    $body = {
        param($S)
        $frames = @('|', '/', '-', '\')
        $i = 0
        while ($S.Running) {
            try {
                $el = [DateTime]::UtcNow - $S.StartedUtc
                $sec = [int64][Math]::Floor($el.TotalSeconds)
                if ($sec -ge 3600) {
                    $clock = '{0}:{1:00}:{2:00}' -f [int64][Math]::Floor($sec / 3600), [int64][Math]::Floor(($sec % 3600) / 60), ($sec % 60)
                } else {
                    $clock = '{0:00}:{1:00}' -f [int64][Math]::Floor($sec / 60), ($sec % 60)
                }
                $tag = 'RUNNING'
                if ($S.Waiting) { $tag = 'WAITING FOR INPUT' }
                $extra = ''
                if ($S.Total -gt 0 -and $S.Step -gt 0) { $extra += ' ' + $S.Step + '/' + $S.Total }
                if ($S.Percent -ge 0) { $extra += ' ' + $S.Percent + '%' }
                $t = '[' + $frames[$i % 4] + ' ' + $tag + ' ' + $clock + $extra + '] ' + $S.Name
                if (-not [string]::IsNullOrEmpty($S.Label)) { $t += ' - ' + $S.Label }
                [Console]::Title = $t
            } catch {}
            $i++
            Start-Sleep -Milliseconds 1000
        }
    }
    try {
        $ps = [PowerShell]::Create()
        [void]$ps.AddScript($body.ToString()).AddArgument($script:ToolkitActivityState)
        $handle = $ps.BeginInvoke()
        $script:ToolkitActivityHeartbeat = @{ PS = $ps; Handle = $handle }
    } catch {
        $script:ToolkitActivityHeartbeat = $null
    }
}

function Stop-ToolkitActivityHeartbeat {
    $hb = $script:ToolkitActivityHeartbeat
    if ($null -eq $hb) { return }
    $script:ToolkitActivityHeartbeat = $null
    try {
        [void]$hb.Handle.AsyncWaitHandle.WaitOne(2000)
        if (-not $hb.Handle.IsCompleted) { [void]$hb.PS.Stop() }
    } catch {}
    try { $hb.PS.Dispose() } catch {}
}

function Start-ToolkitActivity {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,
        [Parameter(Mandatory = $false)]
        [ValidateRange(0, 1000)]
        [int]$TotalSteps = 0,
        [Parameter(Mandatory = $false)]
        [switch]$NoHeartbeat
    )
    $st = $script:ToolkitActivityState
    $st.Name = $Name
    $st.Label = 'Starting'
    $st.Step = 0
    $st.Total = $TotalSteps
    $st.Percent = -1
    $st.Waiting = $false
    $st.StartedUtc = [DateTime]::UtcNow
    $st.StepUtc = [DateTime]::UtcNow
    $st.Running = $true

    if ($null -eq $script:ToolkitActivityOrigTitle) {
        try { $script:ToolkitActivityOrigTitle = [Console]::Title } catch { $script:ToolkitActivityOrigTitle = $null }
    }
    $script:ToolkitActivityTaskbarOk = ($null -ne (Get-Command -Name Set-ToolkitTaskbarProgress -CommandType Function -ErrorAction SilentlyContinue))
    $script:ToolkitActivityLastTaskbar = ''
    Update-ToolkitActivityTaskbar
    if (-not $NoHeartbeat) { Start-ToolkitActivityHeartbeat }
}

function Clear-ToolkitActivityStatus {
    if (-not $script:ToolkitActivityLineVisible) { return }
    $script:ToolkitActivityLineVisible = $false
    try {
        $w = [Math]::Max(1, $script:ToolkitActivityLineWidth)
        [Console]::Write(([string][char]13 + (' ' * $w) + [string][char]13))
    } catch {}
}

function Set-ToolkitActivityStep {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateRange(0, 1000)]
        [int]$Step,
        [Parameter(Mandatory = $true)]
        [string]$Label,
        [Parameter(Mandatory = $false)]
        [ValidateRange(-1, 100)]
        [int]$Percent = -1
    )
    $st = $script:ToolkitActivityState
    Clear-ToolkitActivityStatus
    $st.Step = $Step
    $st.Label = $Label
    $st.Waiting = $false
    $st.StepUtc = [DateTime]::UtcNow
    if ($Percent -ge 0) {
        $st.Percent = $Percent
    } elseif ($st.Total -gt 0 -and $Step -gt 0) {
        $st.Percent = [int][Math]::Floor(100.0 * ($Step - 1) / $st.Total)
    } else {
        $st.Percent = -1
    }
    $head = '[' + (Get-Date).ToString('HH:mm:ss') + '] '
    if ($st.Total -gt 0 -and $Step -gt 0) {
        $head += 'Step ' + $Step + ' of ' + $st.Total + ': '
    }
    Write-Host ''
    Write-Host ($head + $Label) -ForegroundColor Cyan
    if (Test-Path -LiteralPath 'Function:\Write-ToolkitTrace') {
        Write-ToolkitTrace 'STEP' ('step ' + $Step + '/' + $st.Total + ': ' + $Label)
    }
    Update-ToolkitActivityTaskbar
}

function Write-ToolkitActivityStatus {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $false)]
        [string]$Text = '',
        [Parameter(Mandatory = $false)]
        [double]$Percent = -1
    )
    $st = $script:ToolkitActivityState
    if ($Percent -ge 0) {
        $st.Percent = [int][Math]::Min(100, [Math]::Floor($Percent))
        Update-ToolkitActivityTaskbar
    }
    if (-not (Test-ToolkitActivityLiveConsole)) { return }

    $frames = @('|', '/', '-', '\')
    $script:ToolkitActivitySpin++
    $spin = $frames[$script:ToolkitActivitySpin % 4]
    $line = '  [' + $spin + '] '
    if ($st.Total -gt 0 -and $st.Step -gt 0) { $line += $st.Step.ToString() + '/' + $st.Total + ' ' }
    $label = $Text
    if ([string]::IsNullOrEmpty($label)) { $label = [string]$st.Label }
    $line += $label
    if ($Percent -ge 0) {
        $line += '  ' + $Percent.ToString('0.0', [System.Globalization.CultureInfo]::InvariantCulture) + '%'
    } elseif ($st.Percent -ge 0 -and [string]::IsNullOrEmpty($Text)) {
        $line += '  ' + $st.Percent + '%'
    }
    $line += '  ' + (Format-ToolkitDuration -Duration ([DateTime]::UtcNow - $st.StepUtc))
    if ($st.Waiting) { $line += '  (waiting for input)' }

    $width = 79
    try {
        $ww = [int][Console]::WindowWidth
        if ($ww -gt 20) { $width = $ww - 1 }
    } catch {}
    if ($line.Length -gt $width) { $line = $line.Substring(0, $width) }
    $pad = [Math]::Max($line.Length, $script:ToolkitActivityLineWidth)
    try {
        [Console]::Write(([string][char]13 + $line.PadRight($pad)))
        $script:ToolkitActivityLineVisible = $true
        $script:ToolkitActivityLineWidth = $pad
    } catch {}
}

function Set-ToolkitActivityWaiting {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $false)]
        [bool]$Waiting = $true,
        [Parameter(Mandatory = $false)]
        [string]$Reason = ''
    )
    $st = $script:ToolkitActivityState
    Clear-ToolkitActivityStatus
    $st.Waiting = $Waiting
    Update-ToolkitActivityTaskbar
}

function Stop-ToolkitActivity {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $false)]
        [ValidateSet('Completed', 'Failed', 'Cancelled', 'Silent')]
        [string]$Result = 'Completed'
    )
    $st = $script:ToolkitActivityState
    Clear-ToolkitActivityStatus
    $wasRunning = [bool]$st.Running
    $st.Running = $false
    Stop-ToolkitActivityHeartbeat
    if ($wasRunning) {
        Set-ToolkitActivityTaskbar -State 0 -Percent 0
        if ($Result -ne 'Silent') {
            $took = Format-ToolkitDuration -Duration ([DateTime]::UtcNow - $st.StartedUtc)
            $color = 'Gray'
            if ($Result -eq 'Failed') { $color = 'Red' } elseif ($Result -eq 'Cancelled') { $color = 'Yellow' }
            Write-Host ('[' + (Get-Date).ToString('HH:mm:ss') + '] ' + $st.Name + ' ' + $Result.ToLowerInvariant() + ' after ' + $took + '.') -ForegroundColor $color
        }
    }
    if ($null -ne $script:ToolkitActivityOrigTitle) {
        try { [Console]::Title = $script:ToolkitActivityOrigTitle } catch {}
        $script:ToolkitActivityOrigTitle = $null
    }
}

function ConvertTo-ToolkitArgumentString {
    param([object]$ArgumentList)
    if ($null -eq $ArgumentList) { return '' }
    if ($ArgumentList -is [string]) { return $ArgumentList }
    $parts = New-Object System.Collections.Generic.List[string]
    foreach ($a in @($ArgumentList)) {
        $s = [string]$a
        if ($s.Length -eq 0) { $parts.Add('""'); continue }
        if ($s.IndexOfAny([char[]]@(' ', "`t", '"')) -ge 0) {
            # CommandLineToArgvW / C runtime rules: backslashes are literal unless they
            # come before a quote. Before an embedded quote they are doubled and the
            # quote is escaped; before the closing quote they are doubled.
            $sb = New-Object System.Text.StringBuilder
            [void]$sb.Append([char]34)
            $bs = 0
            foreach ($ch in $s.ToCharArray()) {
                if ($ch -eq [char]92) { $bs++; continue }
                if ($ch -eq [char]34) {
                    [void]$sb.Append([char]92, (2 * $bs) + 1)
                    [void]$sb.Append([char]34)
                    $bs = 0
                    continue
                }
                if ($bs -gt 0) { [void]$sb.Append([char]92, $bs); $bs = 0 }
                [void]$sb.Append($ch)
            }
            if ($bs -gt 0) { [void]$sb.Append([char]92, 2 * $bs) }
            [void]$sb.Append([char]34)
            $s = $sb.ToString()
        }
        $parts.Add($s)
    }
    return ($parts.ToArray() -join ' ')
}

function Get-ToolkitOemEncoding {
    try {
        $cp = [System.Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage
        return [System.Text.Encoding]::GetEncoding($cp)
    } catch {
        return [System.Text.Encoding]::Default
    }
}

function Invoke-ToolkitProcessWithActivity {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,
        [Parameter(Mandatory = $false)]
        [object]$ArgumentList = $null,
        [Parameter(Mandatory = $false)]
        [string]$Label = '',
        [Parameter(Mandatory = $false)]
        [string]$LogPath = '',
        [Parameter(Mandatory = $false)]
        [ValidateRange(10, 3600)]
        [int]$HeartbeatLineSeconds = 60,
        [Parameter(Mandatory = $false)]
        [switch]$Quiet
    )
    $st = $script:ToolkitActivityState
    if ([string]::IsNullOrEmpty($Label)) { $Label = [System.IO.Path]::GetFileName($FilePath) }
    $prevLabel = $st.Label
    $prevPercent = $st.Percent
    $st.Label = $Label
    $st.Percent = -1
    Update-ToolkitActivityTaskbar

    $tmpBase = Join-Path ([System.IO.Path]::GetTempPath()) ('tk_proc_' + [Guid]::NewGuid().ToString('N'))
    $outFile = $tmpBase + '.out'
    $errFile = $tmpBase + '.err'
    $argString = ConvertTo-ToolkitArgumentString -ArgumentList $ArgumentList
    $lines = New-Object System.Collections.Generic.List[string]
    $lastPercent = -1.0
    $started = [DateTime]::UtcNow
    $exitCode = -1
    $proc = $null
    $fs = $null
    $live = Test-ToolkitActivityLiveConsole
    $percentRe = New-Object System.Text.RegularExpressions.Regex('(\d{1,3}(?:[.,]\d+)?)\s*%')
    $progressOnlyRe = New-Object System.Text.RegularExpressions.Regex('^\s*(\[[=\-\s]*\d{1,3}(?:[.,]\d+)?\s*%[=\-\s]*\]|\d{1,3}(?:[.,]\d+)?\s*%)\s*$')

    try {
        [System.IO.File]::WriteAllText($outFile, '')
        [System.IO.File]::WriteAllText($errFile, '')
        $spArgs = @{
            FilePath               = $FilePath
            NoNewWindow            = $true
            PassThru               = $true
            RedirectStandardOutput = $outFile
            RedirectStandardError  = $errFile
            ErrorAction            = 'Stop'
        }
        if (-not [string]::IsNullOrEmpty($argString)) { $spArgs['ArgumentList'] = $argString }
        $proc = Start-Process @spArgs
        $null = $proc.Handle

        $fs = [System.IO.File]::Open($outFile, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]'ReadWrite, Delete')
        $buf = New-Object byte[] 65536
        $decoder = $null
        $pending = ''
        $lastDraw = [DateTime]::MinValue
        $lastBeat = [DateTime]::UtcNow
        $done = $false
        $lastTemplate = ''

        while (-not $done) {
            $exited = $proc.HasExited
            $n = 0
            do {
                $n = $fs.Read($buf, 0, $buf.Length)
                if ($n -gt 0) {
                    if ($null -eq $decoder) {
                        $zeros = 0
                        $odd = 0
                        for ($i = 1; $i -lt $n; $i += 2) { $odd++; if ($buf[$i] -eq 0) { $zeros++ } }
                        if ($odd -gt 0 -and ($zeros / $odd) -gt 0.3) {
                            $decoder = [System.Text.Encoding]::Unicode.GetDecoder()
                        } else {
                            $decoder = (Get-ToolkitOemEncoding).GetDecoder()
                        }
                    }
                    $chars = New-Object char[] ($n + 4)
                    $c = $decoder.GetChars($buf, 0, $n, $chars, 0)
                    $pending += (New-Object string($chars, 0, $c))
                }
            } while ($n -gt 0)

            if ($pending.Length -gt 0 -and $pending[0] -eq [char]0xFEFF) { $pending = $pending.Substring(1) }

            # Complete lines end with LF. Inside a line, segments before a CR were
            # overwritten on screen by the program: they are progress, not output.
            $nl = $pending.LastIndexOf([char]10)
            if ($nl -ge 0) {
                $complete = $pending.Substring(0, $nl)
                $pending = $pending.Substring($nl + 1)
                foreach ($raw in $complete.Split([char]10)) {
                    $segs = @($raw.Split([char]13) | Where-Object { $_.Trim().Length -gt 0 })
                    if ($segs.Count -eq 0) { continue }
                    for ($j = 0; $j -lt $segs.Count; $j++) {
                        $m = $percentRe.Matches($segs[$j])
                        if ($m.Count -gt 0) {
                            $v = 0.0
                            if ([double]::TryParse($m[$m.Count - 1].Groups[1].Value.Replace(',', '.'), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$v) -and $v -le 100) {
                                if ($j -lt $segs.Count - 1 -or $progressOnlyRe.IsMatch($segs[$j])) { $lastPercent = $v }
                            }
                        }
                    }
                    $content = $segs[$segs.Count - 1]
                    if ($progressOnlyRe.IsMatch($content)) { continue }
                    # A short line with one percent value that repeats the previous
                    # line's wording ("Verification 5% complete." then 6%, 7% ...)
                    # is progress written line by line; show it once, then only
                    # update the percent.
                    $pm = $percentRe.Matches($content)
                    if ($pm.Count -eq 1 -and $content.Trim().Length -le 100) {
                        $template = $percentRe.Replace($content.Trim(), '#')
                        $v = 0.0
                        if ([double]::TryParse($pm[0].Groups[1].Value.Replace(',', '.'), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$v) -and $v -le 100) {
                            if ($template -eq $lastTemplate -or $segs.Count -gt 1) {
                                $lastPercent = $v
                                $lastTemplate = $template
                                continue
                            }
                            $lastTemplate = $template
                        }
                    } else {
                        $lastTemplate = ''
                    }
                    $text = $content.TrimEnd()
                    $lines.Add($text)
                    if (-not $Quiet) {
                        Clear-ToolkitActivityStatus
                        Write-Host ('  ' + $text) -ForegroundColor Gray
                    }
                }
            }
            if ($pending.Length -gt 0) {
                $segs = @($pending.Split([char]13) | Where-Object { $_.Trim().Length -gt 0 })
                if ($segs.Count -gt 0) {
                    $m = $percentRe.Matches($segs[$segs.Count - 1])
                    if ($m.Count -gt 0) {
                        $v = 0.0
                        if ([double]::TryParse($m[$m.Count - 1].Groups[1].Value.Replace(',', '.'), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$v) -and $v -le 100) {
                            $lastPercent = $v
                        }
                    }
                }
                # Keep only the newest CR segment so the buffer stays small.
                $cr = $pending.LastIndexOf([char]13)
                if ($cr -gt 0 -and $cr -lt $pending.Length - 1) { $pending = $pending.Substring($cr) }
            }

            $now = [DateTime]::UtcNow
            if ($lastPercent -ge 0) { $st.Percent = [int][Math]::Floor($lastPercent) }
            Update-ToolkitActivityTaskbar
            if ($live) {
                if (($now - $lastDraw).TotalMilliseconds -ge 250) {
                    Write-ToolkitActivityStatus -Text $Label -Percent $lastPercent
                    $lastDraw = $now
                }
            } elseif (($now - $lastBeat).TotalSeconds -ge $HeartbeatLineSeconds) {
                $msg = '  ... ' + $Label + ' still running (' + (Format-ToolkitDuration -Duration ($now - $started))
                if ($lastPercent -ge 0) { $msg += ', ' + $lastPercent.ToString('0.0', [System.Globalization.CultureInfo]::InvariantCulture) + '%' }
                Write-Host ($msg + ')') -ForegroundColor DarkGray
                $lastBeat = $now
            }

            if ($exited) {
                $done = $true
            } else {
                Start-Sleep -Milliseconds 200
            }
        }

        if ($pending.Trim().Length -gt 0) {
            $segs = @($pending.Split([char]13) | Where-Object { $_.Trim().Length -gt 0 })
            if ($segs.Count -gt 0 -and -not $progressOnlyRe.IsMatch($segs[$segs.Count - 1])) {
                $text = $segs[$segs.Count - 1].TrimEnd()
                $lines.Add($text)
                if (-not $Quiet) { Clear-ToolkitActivityStatus; Write-Host ('  ' + $text) -ForegroundColor Gray }
            }
        }

        $proc.WaitForExit()
        # Never turn an unreadable exit code into 0 (success): keep -1 instead
        $ec = $proc.ExitCode
        if ($null -ne $ec) { $exitCode = [int]$ec }
    } finally {
        Clear-ToolkitActivityStatus
        if ($null -ne $fs) { try { $fs.Dispose() } catch {} }
        # Ctrl+C reaches the program too; give it a moment to exit, so its redirected
        # output files are no longer open and can be deleted below.
        if ($null -ne $proc -and -not $proc.HasExited) {
            try { [void]$proc.WaitForExit(3000) } catch {}
        }
        if ($null -ne $proc -and -not $proc.HasExited) {
            Write-Host ('[WARN] ' + $Label + ' is still running in the background (process id ' + $proc.Id + '). Let it finish before running repairs again.') -ForegroundColor Yellow
        }
        $errText = ''
        try {
            if (Test-Path -LiteralPath $errFile) {
                $errText = [System.IO.File]::ReadAllText($errFile, (Get-ToolkitOemEncoding))
            }
        } catch {}
        if (-not [string]::IsNullOrEmpty($LogPath)) {
            try {
                $logLines = New-Object System.Collections.Generic.List[string]
                $logLines.Add('Command : ' + $FilePath + ' ' + $argString)
                $logLines.Add('Started : ' + $started.ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss'))
                foreach ($l in $lines) { $logLines.Add($l) }
                if ($errText.Trim().Length -gt 0) { $logLines.Add('--- stderr ---'); $logLines.Add($errText.TrimEnd()) }
                $logLines.Add('ExitCode: ' + $exitCode)
                [System.IO.File]::AppendAllLines($LogPath, [string[]]$logLines.ToArray(), (New-Object System.Text.UTF8Encoding($false)))
            } catch {}
        }
        foreach ($f in @($outFile, $errFile)) {
            try { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue } catch {}
        }
        $st.Label = $prevLabel
        if ($lastPercent -lt 0) { $st.Percent = $prevPercent }
    }

    $errLines = @()
    if ($errText.Trim().Length -gt 0) {
        $errLines = @($errText -split "`r?`n" | Where-Object { $_.Trim().Length -gt 0 })
        if (-not $Quiet) {
            foreach ($e in $errLines) { Write-Host ('  ' + $e) -ForegroundColor Yellow }
        }
    }
    $duration = [DateTime]::UtcNow - $started
    return [PSCustomObject]@{
        ExitCode    = $exitCode
        Output      = [string[]]$lines.ToArray()
        ErrorOutput = [string[]]$errLines
        LastPercent = $lastPercent
        Duration    = $duration
        DurationText = (Format-ToolkitDuration -Duration $duration)
    }
}

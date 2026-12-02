# ============================================================================
# Component : Toolkit-LocalAiStack
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: SafeHelpers, BoundedCommand (Toolkit-Log optional, for the run log)
# Purpose   : Read-only evidence for a local AI stack (NVIDIA GPU, WSL 2, Docker
#             Desktop, Ollama in a container). Nothing is started, stopped,
#             changed or uploaded.
#               Get-ToolkitLocalAiEventChannels - optional event channels worth
#                                                 exporting (Hyper-V, DxgKrnl, WSL)
#               Get-ToolkitLocalAiProviderNames - System-log providers to rate
#               Get-ToolkitGpuBugcheckInfo      - 0x116 / 0x117 / 0x141 / 0x142
#                                                 found in a bugcheck message
#               Test-ToolkitLocalAiPresence     - NVIDIA, WSL, Docker detected?
#               Invoke-ToolkitLocalAiSnapshot   - every snapshot, one status row
#                                                 each, raw output to files
#               Format-ToolkitLocalAiText       - plain-text report section
#             Snapshots: nvidia-smi -q | wsl --version, --status, -l -v | the
#             .wslconfig file | TdrDelay, TdrDdiDelay, TdrLevel, TdrLimitTime,
#             TdrLimitCount and HwSchMode (registry, read-only) | docker info,
#             docker ps -a, docker logs of an Ollama container (opt-in) | the WSL
#             kernel log (dmesg) of a distribution that is ALREADY running.
#             Rules:
#               - Every program runs with a hard time limit (Toolkit-
#                 BoundedCommand) and an overall budget; a hung runner ends as
#                 timed-out, never as a hung script.
#               - WSL is never started: dmesg is read only when a distribution
#                 is already running (starting a distribution boots the VM).
#               - docker inspect, docker config.json, environment variables and
#                 "docker desktop diagnose --upload" are never used. URL
#                 passwords in output are masked.
#               - Container logs can hold prompts and file names, so they are
#                 collected only with -IncludeDockerLogs.
#               - A tool that is not installed is one "not-installed" row.
#             Status per row: ok, not-installed, not-running, needs-admin,
#             needs-user, needs-system, timed-out, not-applicable, skipped,
#             failed. "Needs" says whose rights a row wants: any, admin, user
#             (per-user state: WSL distributions, .wslconfig and Docker belong
#             to the signed-in user, so SYSTEM gets needs-user) or system.
#             Event channel names are checked at run time by the caller (wevtutil
#             gl): a channel that does not exist on this PC is skipped.
# Source    : Written for the Event Viewer diagnostic tool (research thread
#             "Research adding local AI diagnostics"); new component because the
#             probes (timeouts, UTF-16 wsl output, running-distribution check,
#             Docker error mapping) are self-contained and reusable by any tool.
# ============================================================================
Set-StrictMode -Version 2.0

function Get-ToolkitLocalAiEventChannels {
    # Optional channels, in addition to System / Application. Not every PC has them; the
    # caller skips a channel that wevtutil gl cannot find. Admin = usually needs Administrator.
    $rows = @(
        @('Microsoft-Windows-Hyper-V-Compute-Admin', 'HyperV', 'Host Compute Service (WSL 2 and containers run in its utility VM)'),
        @('Microsoft-Windows-Hyper-V-Compute-Operational', 'HyperV', 'Host Compute Service operational detail'),
        @('Microsoft-Windows-Hyper-V-Worker-Admin', 'HyperV', 'VM worker process: VM start, stop and fault events'),
        @('Microsoft-Windows-Hyper-V-VID-Admin', 'HyperV', 'Virtualization Infrastructure Driver: memory and start failures'),
        @('Microsoft-Windows-Hyper-V-VmSwitch-Operational', 'HyperV', 'Virtual switch (WSL and Docker networking)'),
        @('Microsoft-Windows-Hyper-V-Hypervisor-Operational', 'HyperV', 'Hypervisor events'),
        @('Microsoft-Windows-DxgKrnl-Admin', 'Gpu', 'DirectX graphics kernel: GPU scheduler and TDR detail'),
        @('Microsoft-Windows-DxgKrnl-Operational', 'Gpu', 'DirectX graphics kernel operational detail'),
        @('Microsoft-Windows-LxssManager/Operational', 'Wsl', 'WSL service')
    )
    $out = New-Object System.Collections.Generic.List[object]
    foreach ($r in $rows) { $out.Add([PSCustomObject]@{ Channel = $r[0]; Group = $r[1]; Why = $r[2]; Admin = $true }) }
    return @($out.ToArray())
}

function Get-ToolkitLocalAiProviderNames {
    # System / Application log providers that carry GPU and local AI faults (not channels:
    # nvlddmkm and Display write into the System log).
    return @('Display', 'nvlddmkm', 'Microsoft-Windows-DxgKrnl', 'Microsoft-Windows-WHEA-Logger', 'Docker Desktop', 'com.docker.service')
}

function Get-ToolkitGpuBugcheckInfo {
    # Finds GPU stop codes in the text of a bugcheck event (System 1001 / BugCheck, Kernel-Power
    # BugcheckCode): 0x116, 0x117, 0x141 and 0x142. Returns zero or more rows.
    param([Parameter(Mandatory = $false)][AllowEmptyString()][string]$Text = '')
    $known = [ordered]@{
        '0x116' = @('VIDEO_TDR_FAILURE', 'The GPU did not recover after a timeout (TDR); the driver could not reset it.')
        '0x117' = @('VIDEO_TDR_TIMEOUT_DETECTED', 'The GPU stopped responding and the driver recovery did not finish in time.')
        '0x141' = @('VIDEO_ENGINE_TIMEOUT_DETECTED', 'A GPU engine timed out and Windows could not reset it.')
        '0x142' = @('VIDEO_TDR_APPLICATION_BLOCKED', 'A program is blocked from the GPU after repeated resets.')
    }
    $out = New-Object System.Collections.Generic.List[object]
    if ([string]::IsNullOrEmpty($Text)) { return @() }
    foreach ($k in $known.Keys) {
        $hex = $k.Substring(2)
        # 0x00000117, 0x117 or a decimal 279 style value is not matched on purpose (too many false hits)
        if ($Text -match ('(?i)(?<![0-9a-f])0x0*' + $hex + '(?![0-9a-f])')) {
            $out.Add([PSCustomObject]@{ Code = $k; Name = $known[$k][0]; Meaning = $known[$k][1] })
        }
    }
    return @($out.ToArray())
}

function Resolve-ToolkitLocalAiProgram {
    param([Parameter(Mandatory = $true)][string]$Name)
    $dirs = New-Object System.Collections.Generic.List[string]
    $dirs.Add([Environment]::SystemDirectory)
    $pf = $env:ProgramFiles
    if ($env:ProgramW6432) { $pf = $env:ProgramW6432 }
    if ($Name -eq 'nvidia-smi.exe' -and $pf) { $dirs.Add((Join-Path $pf 'NVIDIA Corporation\NVSMI')) }
    if ($Name -eq 'docker.exe' -and $pf) { $dirs.Add((Join-Path $pf 'Docker\Docker\resources\bin')) }
    foreach ($d in $dirs) {
        try {
            $p = Join-Path $d $Name
            if (Test-Path -LiteralPath $p) { return $p }
        } catch {}
    }
    try {
        $c = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($null -ne $c -and $c.Source) { return [string]$c.Source }
    } catch {}
    return ''
}

function Test-ToolkitLocalAiPresence {
    # Cheap detection, no program is run. WSL counts as present when wsl.exe exists AND the WSL
    # service key or the per-user distribution key exists (wsl.exe is a stub on PCs without WSL).
    $nvidia = Resolve-ToolkitLocalAiProgram -Name 'nvidia-smi.exe'
    $wslExe = Resolve-ToolkitLocalAiProgram -Name 'wsl.exe'
    $docker = Resolve-ToolkitLocalAiProgram -Name 'docker.exe'
    $wslKeys = $false
    try {
        $wslKeys = (Test-Path -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\LxssManager') -or (Test-Path -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss')
    } catch {}
    $hasWsl = ($wslExe -ne '') -and $wslKeys
    $nvAdapter = $false
    try {
        $nvAdapter = (@(Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop | Where-Object { [string]$_.Name -match '(?i)NVIDIA' }).Count -gt 0)
    } catch {}
    return [PSCustomObject]@{
        Nvidia = ($nvidia -ne ''); NvidiaPath = $nvidia; NvidiaAdapter = $nvAdapter
        Wsl = $hasWsl; WslPath = $wslExe
        Docker = ($docker -ne ''); DockerPath = $docker
        Any = (($nvidia -ne '') -or $hasWsl -or ($docker -ne ''))
    }
}

function ConvertTo-ToolkitLocalAiCleanLines {
    # wsl.exe writes UTF-16: strip NUL characters and the BOM. Masks passwords inside URLs
    # (proxy settings in docker info). Returns a string array.
    param([object[]]$Lines = @(), [string]$ExtraText = '')
    $out = New-Object System.Collections.Generic.List[string]
    $all = New-Object System.Collections.Generic.List[string]
    foreach ($l in @($Lines)) { if ($null -ne $l) { $all.Add([string]$l) } }
    if ($ExtraText) { foreach ($l in ($ExtraText -split "`r?`n")) { $all.Add($l) } }
    foreach ($l in $all) {
        $t = ($l -replace "`0", '') -replace [string][char]0xFEFF, ''
        $t = $t -replace '(?i)(\b[a-z][a-z0-9+.\-]*://)[^/@\s:]+:[^/@\s]+@', '$1***:***@'
        $out.Add($t.TrimEnd())
    }
    # drop trailing empty lines
    while ($out.Count -gt 0 -and $out[$out.Count - 1] -eq '') { $out.RemoveAt($out.Count - 1) }
    return @($out.ToArray())
}

function Get-ToolkitLocalAiContext {
    $isSystem = $false
    $isAdmin = $false
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $isSystem = [bool]$id.IsSystem
        $pr = New-Object Security.Principal.WindowsPrincipal($id)
        $isAdmin = $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or $isSystem
    } catch {}
    $kind = 'StandardUser'
    if ($isSystem) { $kind = 'SYSTEM' } elseif ($isAdmin) { $kind = 'ElevatedUser' }
    return [PSCustomObject]@{ IsSystem = $isSystem; IsAdmin = $isAdmin; ContextKind = $kind }
}

function Invoke-ToolkitLocalAiSnapshot {
    param(
        [Parameter(Mandatory = $false)][string]$OutDir = '',
        [Parameter(Mandatory = $false)][ValidateRange(3, 300)][int]$TimeoutSec = 20,
        [Parameter(Mandatory = $false)][ValidateRange(10, 5000)][int]$LogTail = 200,
        [Parameter(Mandatory = $false)][ValidateRange(10, 3600)][int]$TotalTimeoutSec = 240,
        [switch]$IncludeDockerLogs,
        [Parameter(Mandatory = $false)][ValidateSet('Nvidia', 'Wsl', 'Docker', 'Registry')][string[]]$Skip = @()
    )
    $ctx = Get-ToolkitLocalAiContext
    $presence = Test-ToolkitLocalAiPresence
    $items = New-Object System.Collections.Generic.List[object]
    $budget = [System.Diagnostics.Stopwatch]::StartNew()
    $highlights = New-Object System.Collections.Generic.List[string]

    $trace = {
        param([string]$Msg)
        if (Test-Path -LiteralPath 'Function:\Write-ToolkitTrace') { try { Write-ToolkitTrace 'LOCALAI' $Msg } catch {} }
    }
    if ($OutDir) { try { [void](New-Item -ItemType Directory -Path $OutDir -Force -ErrorAction Stop) } catch { $OutDir = '' } }
    $utf8 = New-Object System.Text.UTF8Encoding($true)

    # One row per snapshot. Lines are kept in memory (already capped) for the report; Raw goes to a file.
    $addRow = {
        param([string]$Name, [string]$Group, [string]$Needs, [string]$Status, [string]$Reason, [string[]]$Lines, [string]$FileName, [double]$Seconds)
        $file = ''
        if ($OutDir -and $FileName -and $Status -eq 'ok' -and @($Lines).Count -gt 0) {
            try {
                $path = Join-Path $OutDir $FileName
                [System.IO.File]::WriteAllLines($path, [string[]]@($Lines), $utf8)
                $file = $FileName
            } catch { $Reason = ($Reason + ' File not written: ' + $_.Exception.Message).Trim() }
        }
        $items.Add([PSCustomObject]@{ Name = $Name; Group = $Group; Needs = $Needs; Status = $Status; Reason = $Reason; Lines = @($Lines); File = $file; Seconds = $Seconds })
        & $trace ($Name + ' => ' + $Status + $(if ($Reason) { ' (' + $Reason + ')' } else { '' }))
    }

    # Rights gate: SYSTEM has no WSL, Docker or .wslconfig of its own (per-user state).
    $gate = {
        param([string]$Needs)
        if ($Needs -eq 'user' -and $ctx.IsSystem) { return 'needs-user' }
        if ($Needs -eq 'admin' -and -not $ctx.IsAdmin) { return 'needs-admin' }
        if ($Needs -eq 'system' -and -not $ctx.IsSystem) { return 'needs-system' }
        return ''
    }
    $userHint = 'Per-user state: run as the signed-in user (not SYSTEM).'

    # Run one program with the time limit and map the result to a status.
    $run = {
        param([string]$Exe, [string[]]$ArgList, [string]$Kind)
        $r = [ordered]@{ Status = 'ok'; Reason = ''; Lines = @(); Seconds = 0; Exit = 0 }
        if ($budget.Elapsed.TotalSeconds -ge $TotalTimeoutSec) {
            $r.Status = 'timed-out'; $r.Reason = 'Overall time budget (' + $TotalTimeoutSec + ' s) used up before this command started.'
            return [PSCustomObject]$r
        }
        $left = [int][Math]::Max(3, [Math]::Min($TimeoutSec, [Math]::Floor($TotalTimeoutSec - $budget.Elapsed.TotalSeconds)))
        $b = Invoke-ToolkitBoundedCommand -FilePath $Exe -Arguments $ArgList -TimeoutSeconds $left
        $r.Seconds = $b.DurationSeconds
        $r.Exit = $b.ExitCode
        $r.Lines = @(ConvertTo-ToolkitLocalAiCleanLines -Lines @($b.Output) -ExtraText ([string]$b.ErrorText))
        $text = ($r.Lines -join ' ')
        if (-not $b.Started) { $r.Status = 'not-installed'; $r.Reason = 'Program not found.'; return [PSCustomObject]$r }
        if ($b.TimedOut) { $r.Status = 'timed-out'; $r.Reason = 'No answer within ' + $left + ' s; the command was stopped.'; return [PSCustomObject]$r }
        if ($b.ExitCode -ne 0) {
            $first = ''
            foreach ($l in $r.Lines) { if ($l.Trim()) { $first = $l.Trim(); break } }
            if ($first.Length -gt 200) { $first = $first.Substring(0, 200) }
            if ($text -match '(?i)access is denied|permission denied|requires elevation|elevated|administrator') {
                $r.Status = 'needs-admin'; $r.Reason = 'Access denied (exit ' + $b.ExitCode + '). Run elevated or as a member of the docker-users group. ' + $first
            } elseif ($Kind -eq 'docker' -and $text -match '(?i)cannot connect to the docker daemon|error during connect|pipe.*(not found|cannot find)|daemon is not running|dockerDesktopLinuxEngine|failed to connect') {
                $r.Status = 'not-running'; $r.Reason = 'Docker engine is not running or not reachable. ' + $first
            } elseif ($Kind -eq 'wsl' -and $text -match '(?i)no installed distributions|not installed|optional component|WSL_E_|has no installed') {
                $r.Status = 'not-installed'; $r.Reason = $first
            } elseif ($Kind -eq 'wsl' -and $text -match '(?i)invalid command line|unknown option|--version') {
                $r.Status = 'not-applicable'; $r.Reason = 'This wsl.exe does not support this option (older in-box WSL). ' + $first
            } else {
                $r.Status = 'failed'; $r.Reason = 'Exit ' + $b.ExitCode + '. ' + $first
            }
        }
        return [PSCustomObject]$r
    }
    $tail = {
        param([string[]]$Lines)
        $l = @($Lines)
        if ($l.Count -gt $LogTail) { return (@('... (' + ($l.Count - $LogTail) + ' older line(s) not kept; -LogTail ' + $LogTail + ')') + @($l[($l.Count - $LogTail)..($l.Count - 1)])) }
        return $l
    }

    # --- NVIDIA ---------------------------------------------------------------
    if ($Skip -contains 'Nvidia') {
        & $addRow 'nvidia-smi -q' 'Nvidia' 'any' 'skipped' 'Skipped by request.' @() '' 0
    } elseif (-not $presence.Nvidia) {
        $why = 'nvidia-smi.exe not found (no NVIDIA driver).'
        if ($presence.NvidiaAdapter) { $why = 'An NVIDIA adapter is listed but nvidia-smi.exe is missing (driver not installed or not complete).' }
        & $addRow 'nvidia-smi -q' 'Nvidia' 'any' 'not-installed' $why @() '' 0
    } else {
        $r = & $run $presence.NvidiaPath @('-q') 'nvidia'
        $lines = $r.Lines
        if ($r.Status -eq 'ok' -and $lines.Count -gt 0) {
            foreach ($l in $lines) { if ($l -match '(?i)\bXid\b|GPU is lost|Unable to determine the device handle|No devices were found') { $highlights.Add('nvidia-smi: ' + $l.Trim()) } }
        }
        & $addRow 'nvidia-smi -q' 'Nvidia' 'any' $r.Status $r.Reason $lines 'nvidia_smi_q.txt' $r.Seconds
    }

    # --- Registry (TDR, hardware scheduling) -----------------------------------
    if ($Skip -contains 'Registry') {
        & $addRow 'GraphicsDrivers registry values' 'Registry' 'any' 'skipped' 'Skipped by request.' @() '' 0
    } else {
        $gd = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'
        $regLines = New-Object System.Collections.Generic.List[string]
        $regLines.Add('Key: HKLM\SYSTEM\CurrentControlSet\Control\GraphicsDrivers (read-only)')
        $notes = @{
            TdrLevel = 'Recovery action; 3 = recover (default), 0 = off'
            TdrDelay = 'Seconds the GPU may be busy before a reset; default 2'
            TdrDdiDelay = 'Seconds a thread may stay in the driver; default 5'
            TdrLimitTime = 'Window in seconds for TdrLimitCount; default 60'
            TdrLimitCount = 'Resets allowed in that window before a bugcheck; default 5'
            HwSchMode = 'Hardware-accelerated GPU scheduling; 2 = on, 1 = off, not set = driver default'
        }
        $anySet = $false
        foreach ($n in @('TdrLevel', 'TdrDelay', 'TdrDdiDelay', 'TdrLimitTime', 'TdrLimitCount', 'HwSchMode')) {
            $v = $null
            try { $v = Get-ToolkitRegValue -Path $gd -Name $n -DefaultValue $null } catch {}
            if ($null -eq $v) { $regLines.Add($n + ' = (not set)  [' + $notes[$n] + ']') } else { $anySet = $true; $regLines.Add($n + ' = ' + [string]$v + '  [' + $notes[$n] + ']') }
        }
        $reason = $(if ($anySet) { 'At least one value is set (an override of the Windows default).' } else { 'No override set: Windows defaults apply.' })
        & $addRow 'GraphicsDrivers registry values' 'Registry' 'any' 'ok' $reason @($regLines.ToArray()) 'graphics_registry.txt' 0
    }

    # --- WSL ----------------------------------------------------------------------
    if ($Skip -contains 'Wsl') {
        & $addRow 'WSL (all)' 'Wsl' 'user' 'skipped' 'Skipped by request.' @() '' 0
    } elseif (-not $presence.Wsl) {
        & $addRow 'WSL (all)' 'Wsl' 'user' 'not-installed' 'WSL is not installed (no wsl.exe with a WSL service or distribution key).' @() '' 0
    } else {
        $g = & $gate 'user'
        if ($g) {
            & $addRow 'WSL (all)' 'Wsl' 'user' $g $userHint @() '' 0
        } else {
            foreach ($spec in @(
                    @('wsl --version', @('--version'), 'wsl_version.txt'),
                    @('wsl --status', @('--status'), 'wsl_status.txt'),
                    @('wsl -l -v', @('-l', '-v'), 'wsl_list.txt'))) {
                $r = & $run $presence.WslPath $spec[1] 'wsl'
                & $addRow $spec[0] 'Wsl' 'user' $r.Status $r.Reason $r.Lines $spec[2] $r.Seconds
            }
            # .wslconfig (per-user file; its path is the profile of the account running the script)
            $cfgPath = ''
            try { if ($env:USERPROFILE) { $cfgPath = Join-Path $env:USERPROFILE '.wslconfig' } } catch {}
            if (-not $cfgPath -or -not (Test-Path -LiteralPath $cfgPath)) {
                & $addRow '.wslconfig' 'Wsl' 'user' 'ok' 'No .wslconfig file for this account: WSL defaults apply.' @() '' 0
            } else {
                try {
                    $fi = Get-Item -LiteralPath $cfgPath -ErrorAction Stop
                    if ($fi.Length -gt 65536) {
                        & $addRow '.wslconfig' 'Wsl' 'user' 'failed' ('File is larger than 64 KB (' + $fi.Length + ' bytes); not read.') @() '' 0
                    } else {
                        $cl = @(ConvertTo-ToolkitLocalAiCleanLines -Lines @(Get-Content -LiteralPath $cfgPath -ErrorAction Stop))
                        & $addRow '.wslconfig' 'Wsl' 'user' 'ok' ('Profile of the account running this script (' + $ctx.ContextKind + ').') $cl 'wslconfig.txt' 0
                    }
                } catch {
                    $st = $(if ($_.Exception.Message -match '(?i)denied') { 'needs-admin' } else { 'failed' })
                    & $addRow '.wslconfig' 'Wsl' 'user' $st $_.Exception.Message @() '' 0
                }
            }
            # WSL kernel log: only from a distribution that is already running (never start one)
            $running = New-Object System.Collections.Generic.List[string]
            $lr = & $run $presence.WslPath @('--list', '--running', '--quiet') 'wsl'
            if ($lr.Status -eq 'ok') {
                foreach ($l in $lr.Lines) { $t = $l.Trim(); if ($t -match '^[A-Za-z0-9][A-Za-z0-9_.\-]*$') { $running.Add($t) } }
            }
            if ($running.Count -eq 0) {
                $why = 'No WSL distribution is running; dmesg is not read because that would start the WSL VM.'
                if ($lr.Status -eq 'timed-out') { $why = 'Could not list running distributions (timed out); dmesg skipped.' }
                & $addRow 'WSL kernel log (dmesg)' 'Wsl' 'user' 'not-running' $why @() '' 0
            } else {
                $dist = $running[0]
                $dr = & $run $presence.WslPath @('-d', $dist, '-u', 'root', '--exec', 'dmesg') 'wsl'
                $dl = & $tail $dr.Lines
                if ($dr.Status -eq 'ok') {
                    foreach ($l in $dr.Lines) {
                        if ($l -match '(?i)NVRM|\bXid\b|dxgkrnl|dxg:|Out of memory|oom-kill|Killed process|segfault|hv_storvsc.*error|call trace') {
                            if ($highlights.Count -lt 60) { $highlights.Add('WSL dmesg: ' + $l.Trim()) }
                        }
                    }
                }
                & $addRow 'WSL kernel log (dmesg)' 'Wsl' 'user' $dr.Status ($dr.Reason + ' (read from the running distribution "' + $dist + '"; WSL distributions share one kernel)').Trim() $dl 'wsl_dmesg.txt' $dr.Seconds
            }
        }
    }

    # --- Docker ----------------------------------------------------------------
    if ($Skip -contains 'Docker') {
        & $addRow 'Docker (all)' 'Docker' 'user' 'skipped' 'Skipped by request.' @() '' 0
    } elseif (-not $presence.Docker) {
        & $addRow 'Docker (all)' 'Docker' 'user' 'not-installed' 'docker.exe not found (Docker Desktop is not installed).' @() '' 0
    } else {
        $g = & $gate 'user'
        if ($g) {
            & $addRow 'Docker (all)' 'Docker' 'user' $g $userHint @() '' 0
        } else {
            $r = & $run $presence.DockerPath @('info') 'docker'
            & $addRow 'docker info' 'Docker' 'user' $r.Status $r.Reason $r.Lines 'docker_info.txt' $r.Seconds
            $engineUp = ($r.Status -eq 'ok')
            if (-not $engineUp -and $r.Status -in @('not-running', 'timed-out', 'needs-admin')) {
                $why = 'Skipped: docker info said ' + $r.Status + '.'
                & $addRow 'docker ps -a' 'Docker' 'user' $r.Status $why @() '' 0
                if ($IncludeDockerLogs) { & $addRow 'docker logs (Ollama container)' 'Docker' 'user' $r.Status $why @() '' 0 }
            } else {
                # Pipe-separated, no environment, no mounts: id|name|image|status|ports
                $r2 = & $run $presence.DockerPath @('ps', '-a', '--format', '{{.ID}}|{{.Names}}|{{.Image}}|{{.Status}}|{{.Ports}}') 'docker'
                $psLines = @()
                if ($r2.Status -eq 'ok') { $psLines = @('ID|NAME|IMAGE|STATUS|PORTS') + @($r2.Lines) }
                & $addRow 'docker ps -a' 'Docker' 'user' $r2.Status $r2.Reason $psLines 'docker_ps_a.txt' $r2.Seconds
                if ($IncludeDockerLogs) {
                    $names = New-Object System.Collections.Generic.List[string]
                    if ($r2.Status -eq 'ok') {
                        foreach ($l in $r2.Lines) {
                            $p = $l -split '\|'
                            if ($p.Count -ge 3 -and ($p[1] -match '(?i)ollama' -or $p[2] -match '(?i)ollama') -and $p[1] -match '^[A-Za-z0-9][A-Za-z0-9_.\-]*$') { $names.Add($p[1]) }
                        }
                    }
                    if ($names.Count -eq 0) {
                        & $addRow 'docker logs (Ollama container)' 'Docker' 'user' 'not-installed' 'No container with "ollama" in its name or image was found.' @() '' 0
                    } else {
                        $n = 0
                        foreach ($cn in $names) {
                            $n++
                            if ($n -gt 3) { break }
                            $lr2 = & $run $presence.DockerPath @('logs', '--timestamps', '--tail', [string]$LogTail, $cn) 'docker'
                            $safe = ($cn -replace '[^A-Za-z0-9_.\-]', '_')
                            & $addRow ('docker logs ' + $cn) 'Docker' 'user' $lr2.Status $lr2.Reason $lr2.Lines ('docker_logs_' + $safe + '.txt') $lr2.Seconds
                        }
                    }
                } else {
                    & $addRow 'docker logs (Ollama container)' 'Docker' 'user' 'skipped' 'Opt-in (-IncludeDockerLogs): container logs can hold prompts and file names.' @() '' 0
                }
            }
        }
    }

    $budget.Stop()
    $rows = @($items.ToArray())
    return [PSCustomObject]@{
        Presence = $presence; Context = $ctx.ContextKind; Items = $rows; Highlights = @($highlights.ToArray())
        TimeoutSec = $TimeoutSec; LogTail = $LogTail; IncludeDockerLogs = [bool]$IncludeDockerLogs
        Detected = [bool]$presence.Any; Seconds = [Math]::Round($budget.Elapsed.TotalSeconds, 1)
        OkCount = @($rows | Where-Object { $_.Status -eq 'ok' }).Count
        NotOkCount = @($rows | Where-Object { $_.Status -notin @('ok', 'not-installed', 'skipped') }).Count
    }
}

function Format-ToolkitLocalAiText {
    # Plain-text lines for a report: status table, highlights and short key facts per item.
    param([Parameter(Mandatory = $true)]$Result, [int]$MaxKeyLines = 25)
    $out = New-Object System.Collections.Generic.List[string]
    $p = $Result.Presence
    $out.Add('Detected        : NVIDIA=' + $(if ($p.Nvidia) { 'yes' } else { 'no' }) + ' | WSL=' + $(if ($p.Wsl) { 'yes' } else { 'no' }) + ' | Docker=' + $(if ($p.Docker) { 'yes' } else { 'no' }) + ' | run as ' + $Result.Context + ' | per-command limit ' + $Result.TimeoutSec + ' s | ' + $Result.Seconds + ' s total')
    $out.Add('Status table (Needs = whose rights the row wants; not-installed / skipped are normal):')
    foreach ($i in @($Result.Items)) {
        $out.Add('  - ' + $i.Name + ' | Needs=' + $i.Needs + ' | Status=' + $i.Status + $(if ($i.Reason) { ' | ' + $i.Reason } else { '' }) + $(if ($i.File) { ' | file ' + $i.File } else { '' }))
    }
    if (@($Result.Highlights).Count -gt 0) {
        $out.Add('GPU / WSL fault lines (NVRM, Xid, dxg, out-of-memory):')
        foreach ($h in @($Result.Highlights | Select-Object -First 40)) { $out.Add('  ! ' + $h) }
    }
    foreach ($i in @($Result.Items)) {
        if ($i.Status -ne 'ok') { continue }
        $keep = @()
        switch -Regex ($i.Name) {
            '^nvidia-smi' { $keep = @($i.Lines | Where-Object { $_ -match '(?i)^\s*(Driver Version|CUDA Version|Product Name|Attached GPUs|Compute Mode|Performance State|Retired Pages|Pending|Current)\s*[:\s]' } | Select-Object -First $MaxKeyLines) }
            '^GraphicsDrivers' { $keep = @($i.Lines) }
            '^wsl (--version|--status|-l)' { $keep = @($i.Lines | Select-Object -First 20) }
            '^\.wslconfig' { $keep = @($i.Lines | Select-Object -First 40) }
            '^docker ps' { $keep = @($i.Lines | Select-Object -First 30) }
            '^docker info' { $keep = @($i.Lines | Where-Object { $_ -match '(?i)^\s*(Server Version|Operating System|OSType|Total Memory|CPUs|Runtimes|Default Runtime|Name):' } | Select-Object -First 12) }
            default { }
        }
        if ($keep.Count -gt 0) {
            $out.Add('--- ' + $i.Name + ' (key lines; full output in the file named above) ---')
            foreach ($k in $keep) { $out.Add('  ' + $k) }
        }
    }
    return @($out.ToArray())
}

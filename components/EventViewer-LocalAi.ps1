# ============================================================================
# Component : EventViewer-LocalAi
# Version   : 2.14.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Optional local AI evidence (NVIDIA, WSL 2, Docker Desktop, Ollama):
#             the options (switches and environment variables), the extra .evtx
#             channels, the read-only snapshot step (shared Toolkit-LocalAiStack)
#             and the SECTION 18 lines of the AI report.
#             Embedded unchanged into both launchers by tools/sync-components.mjs.
# ============================================================================
# ============================================================================
# MODULE 7B: LOCAL AI STACK (OPTIONAL, READ-ONLY, AUTO-SKIPPED WITHOUT NVIDIA / WSL / DOCKER)
# ============================================================================
$script:EvdLocalAi = $null

function Get-EvdLocalAiOptions {
    # Switches come from the launcher (/SkipLocalAi -> EVD_SKIP_LOCAL_AI, /IncludeDockerLogs ->
    # EVD_DOCKER_LOGS). The numbers have no launcher switch; set them in the environment before the run:
    #   TOOLKIT_LOCALAI_LOGTAIL (10-5000 lines, default 200), TOOLKIT_LOCALAI_TIMEOUT (3-300 s per command, default 20).
    param(
        [Parameter(Mandatory = $false)][AllowEmptyCollection()][System.Collections.Generic.List[string]]$Notes
    )
    $logTail = 200
    $timeout = 20
    $tailEnv = [string]$env:TOOLKIT_LOCALAI_LOGTAIL
    $timeEnv = [string]$env:TOOLKIT_LOCALAI_TIMEOUT
    $n = 0
    if (-not [string]::IsNullOrWhiteSpace($tailEnv)) {
        if ([int]::TryParse($tailEnv.Trim(), [ref]$n) -and $n -ge 10 -and $n -le 5000) { $logTail = $n }
        elseif ($null -ne $Notes) { $Notes.Add('TOOLKIT_LOCALAI_LOGTAIL "' + $tailEnv + '" is not a number from 10 to 5000; the default 200 is used.') }
    }
    if (-not [string]::IsNullOrWhiteSpace($timeEnv)) {
        if ([int]::TryParse($timeEnv.Trim(), [ref]$n) -and $n -ge 3 -and $n -le 300) { $timeout = $n }
        elseif ($null -ne $Notes) { $Notes.Add('TOOLKIT_LOCALAI_TIMEOUT "' + $timeEnv + '" is not a number from 3 to 300; the default 20 s is used.') }
    }
    return [pscustomobject]@{
        Skip              = ($env:EVD_SKIP_LOCAL_AI -eq '1')
        IncludeDockerLogs = ($env:EVD_DOCKER_LOGS -eq '1')
        LogTail           = $logTail
        TimeoutSec        = $timeout
    }
}

function Get-EvdLocalAiEvtxChannels {
    # Extra .evtx channels (Hyper-V, DxgKrnl, WSL) for PCs where NVIDIA, WSL or Docker was detected.
    # Empty when skipped or when none of them is present. Each channel is still checked with wevtutil gl.
    param([Parameter(Mandatory = $true)]$Options)
    if ($Options.Skip) { return @() }
    $p = $null
    try { $p = Test-ToolkitLocalAiPresence } catch { return @() }
    if ($null -eq $p -or -not $p.Any) { return @() }
    return @(Get-ToolkitLocalAiEventChannels | ForEach-Object { [string]$_.Channel })
}

function Invoke-EvdLocalAiCollection {
    # One numbered step. OutDir '' = no files (export mode 2): the report section still gets the status
    # table, fault lines and key facts. Sets $script:EvdLocalAi; never throws.
    param(
        [Parameter(Mandatory = $true)]$Options,
        [Parameter(Mandatory = $false)][string]$OutDir = '',
        [Parameter(Mandatory = $false)][AllowEmptyCollection()][System.Collections.Generic.List[string]]$Notes
    )
    $script:EvdLocalAi = $null
    if ($Options.Skip) { return $null }
    Enter-EvdStep -Label 'Collecting local AI stack evidence (NVIDIA, WSL, Docker; read-only)'
    try {
        $res = Invoke-ToolkitLocalAiSnapshot -OutDir $OutDir -TimeoutSec $Options.TimeoutSec -LogTail $Options.LogTail -IncludeDockerLogs:$Options.IncludeDockerLogs
        $script:EvdLocalAi = $res
        if (-not $res.Detected) {
            Write-Host '  - [SKIP] Local AI stack: no NVIDIA driver, WSL or Docker found on this PC' -ForegroundColor DarkGray
        } else {
            Write-Host ('  - [OK]   Local AI stack: ' + $res.OkCount + ' snapshot(s) collected in ' + $res.Seconds + ' s' + $(if ($OutDir) { ' (companion\local_ai)' } else { '' })) -ForegroundColor Green
            foreach ($i in @($res.Items)) {
                if ($i.Status -in @('ok', 'skipped')) { continue }
                if ($i.Status -eq 'not-installed') { continue }
                Write-Host ('  - [WARN] ' + $i.Name + ': ' + $i.Status + $(if ($i.Reason) { ' (' + $i.Reason + ')' } else { '' })) -ForegroundColor Yellow
                if ($null -ne $Notes) { $Notes.Add('Local AI snapshot "' + $i.Name + '": ' + $i.Status + $(if ($i.Reason) { ' - ' + $i.Reason } else { '' })) }
            }
        }
        Write-Host ''
        return $res
    } catch {
        if ($null -ne $Notes) { $Notes.Add('Local AI snapshot failed: ' + $_.Exception.Message) }
        Write-ToolkitError $_ 'Invoke-EvdLocalAiCollection'
        Write-Host '  - [WARN] Local AI snapshot failed; see the log. The rest of the run is not affected.' -ForegroundColor Yellow
        Write-Host ''
        return $null
    }
}

function Get-EvdGpuFaultLines {
    # GPU stop codes in bugcheck events (1001) and counts of Display / nvlddmkm / DxgKrnl events in the
    # rated events of the window. Works on any PC; empty list = nothing found.
    param([Parameter(Mandatory = $false)][AllowEmptyCollection()][object[]]$Events = @())
    $lines = New-Object System.Collections.Generic.List[string]
    $codes = @{}
    foreach ($ev in @($Events)) {
        if ($null -eq $ev) { continue }
        $eid = [string](Get-ToolkitSafeProperty -InputObject $ev -PropertyName 'EventId' -DefaultValue '')
        $prov = [string](Get-ToolkitSafeProperty -InputObject $ev -PropertyName 'ProviderName' -DefaultValue '')
        $msg = [string](Get-ToolkitSafeProperty -InputObject $ev -PropertyName 'Message' -DefaultValue '')
        $when = [string](Get-ToolkitSafeProperty -InputObject $ev -PropertyName 'TimeCreated' -DefaultValue '')
        if ($eid -eq '1001' -and $prov -match '(?i)WER-SystemErrorReporting|BugCheck') {
            foreach ($g in @(Get-ToolkitGpuBugcheckInfo -Text $msg)) {
                if (-not $codes.ContainsKey($g.Code)) { $codes[$g.Code] = [pscustomobject]@{ Info = $g; Count = 0; Last = '' } }
                $codes[$g.Code].Count++
                if ($when -and ($codes[$g.Code].Last -eq '' -or $when -gt $codes[$g.Code].Last)) { $codes[$g.Code].Last = $when }
            }
        }
    }
    foreach ($k in @($codes.Keys | Sort-Object)) {
        $c = $codes[$k]
        $lines.Add('GPU bugcheck ' + $k + ' ' + $c.Info.Name + ' x' + $c.Count + $(if ($c.Last) { ', last ' + $c.Last } else { '' }) + ': ' + $c.Info.Meaning)
    }
    $byProv = @{}
    foreach ($ev in @($Events)) {
        if ($null -eq $ev) { continue }
        $prov = [string](Get-ToolkitSafeProperty -InputObject $ev -PropertyName 'ProviderName' -DefaultValue '')
        if ($prov -match '(?i)^(Display|nvlddmkm|Microsoft-Windows-DxgKrnl)$') {
            $eid = [string](Get-ToolkitSafeProperty -InputObject $ev -PropertyName 'EventId' -DefaultValue '')
            $key = $prov + ' ' + $eid
            if ($byProv.ContainsKey($key)) { $byProv[$key]++ } else { $byProv[$key] = 1 }
        }
    }
    foreach ($k in @($byProv.Keys | Sort-Object)) { $lines.Add('GPU driver events in the rated list: ' + $k + ' x' + $byProv[$k] + $(if ($k -match '^Display 4101') { ' (display driver stopped responding and recovered: TDR)' } else { '' })) }
    return @($lines.ToArray())
}

function Get-EvdLocalAiReportLines {
    # Body of SECTION 18 (the header line is written by the report).
    param([Parameter(Mandatory = $false)][AllowEmptyCollection()][object[]]$Events = @())
    $out = New-Object System.Collections.Generic.List[string]
    $gpu = @(Get-EvdGpuFaultLines -Events $Events)
    if ($gpu.Count -gt 0) { foreach ($g in $gpu) { $out.Add($g) } } else { $out.Add('GPU faults        : no GPU bugcheck (0x116, 0x117, 0x141, 0x142) and no Display / nvlddmkm / DxgKrnl event in the rated list.') }
    if ($null -eq $script:EvdLocalAi) {
        $out.Add('Local AI snapshot: not collected in this run (/SkipLocalAi, console-only export mode, or the step failed; see SECTION 16 notes).')
    } elseif (-not $script:EvdLocalAi.Detected) {
        $out.Add('Local AI snapshot: no NVIDIA driver, WSL or Docker was found on this PC, so nothing was collected. That is normal on a PC that does not run local AI.')
    } else {
        foreach ($l in @(Format-ToolkitLocalAiText -Result $script:EvdLocalAi)) { $out.Add($l) }
    }
    return @($out.ToArray())
}

# ============================================================================
# Component : IntuneMdm-Repair
# Version   : 1.2.1
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Remediation (Repair mode): staged, approved, WhatIf-aware actions.
#             Embedded unchanged into the launcher by tools/sync-components.mjs.
# ============================================================================
# ===========================================================================
# Remediation (Repair mode). Runs only steps that the plan marked eligible,
# in stage order, each behind its -Allow* switch, -WhatIf / -Confirm and a
# typed word. Stops at the first failed step. Never deletes anything.
# ===========================================================================
$script:ImdEnrollProvider = 'Microsoft-Windows-DeviceManagement-Enterprise-Diagnostics-Provider'
$script:ImdEnrollChannel = 'Microsoft-Windows-DeviceManagement-Enterprise-Diagnostics-Provider/Admin'
$script:ImdRetryMaxPerRun = 1
$script:ImdRetryMaxPerDay = 3

# --- Enrollment retry counter (survives between runs) --------------------------
function Get-ImdRetryStatePath {
    param([string]$BaseDir)
    return (Join-Path $BaseDir 'EnrollmentRetryState.json')
}

function Get-ImdRetryHistory {
    param([string]$Path)
    $list = New-Object System.Collections.Generic.List[datetime]
    if ([string]::IsNullOrEmpty($Path) -or -not (Test-Path -LiteralPath $Path)) { return @() }
    try {
        $j = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json
        foreach ($t in @($j.Attempts)) {
            # PowerShell 7 ConvertFrom-Json already turns ISO 8601 strings into DateTime values.
            if ($t -is [datetime]) { $list.Add([datetime]$t); continue }
            $d = [datetime]::MinValue
            if ([datetime]::TryParseExact([string]$t, 'yyyy-MM-ddTHH:mm:ss', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$d)) { $list.Add($d) }
        }
    } catch {}
    return @($list.ToArray())
}

# Pure decision used by the tests: at most one retry per run and three per 24 hours.
function Test-ImdRetryAllowed {
    param([AllowEmptyCollection()][datetime[]]$History = @(), [int]$AttemptsThisRun = 0, [datetime]$Now = (Get-Date))
    if ($AttemptsThisRun -ge $script:ImdRetryMaxPerRun) {
        return [PSCustomObject]@{ Allowed = $false; Reason = ('Already retried ' + $AttemptsThisRun + ' time(s) in this run (maximum ' + $script:ImdRetryMaxPerRun + ').') }
    }
    $recent = @($History | Where-Object { $_ -gt $Now.AddHours(-24) })
    if ($recent.Count -ge $script:ImdRetryMaxPerDay) {
        return [PSCustomObject]@{ Allowed = $false; Reason = ($recent.Count.ToString() + ' enrollment retries in the last 24 hours (maximum ' + $script:ImdRetryMaxPerDay + '). Stop retrying and escalate.') }
    }
    return [PSCustomObject]@{ Allowed = $true; Reason = ($recent.Count.ToString() + ' retries in the last 24 hours.') }
}

function Add-ImdRetryAttempt {
    param([string]$Path, [datetime]$When = (Get-Date))
    $hist = @(Get-ImdRetryHistory -Path $Path | Where-Object { $_ -gt $When.AddDays(-7) })
    $all = @($hist) + @($When)
    $obj = [PSCustomObject]@{ Note = 'Written by the Intune MDM diagnostic tool. Enrollment retries are limited to 1 per run and 3 per 24 hours.'; Attempts = @($all | ForEach-Object { $_.ToString('yyyy-MM-ddTHH:mm:ss') }) }
    try { Write-ImdTextFile -Path $Path -Text (ConvertTo-ImdJson $obj 3) } catch {}
}

# --- Watching for enrollment events 75 / 76 after a retry ---------------------------
function Get-ImdEnrollmentOutcomeEvents {
    param([datetime]$Since)
    $rows = @()
    try {
        $rows = @(Get-WinEvent -FilterHashtable @{ LogName = $script:ImdEnrollChannel; Id = @(75, 76); StartTime = $Since } -MaxEvents 20 -ErrorAction Stop)
    } catch { $rows = @() }
    return $rows
}

function Wait-ImdEnrollmentOutcome {
    param([datetime]$Since, [int]$Minutes = 5)
    $deadline = (Get-Date).AddMinutes($Minutes)
    $result = [ordered]@{ Outcome = 'NoResult'; EventId = $null; Time = ''; HResult = ''; Message = ''; WaitedSeconds = 0 }
    $start = Get-Date
    while ((Get-Date) -lt $deadline) {
        $evs = @(Get-ImdEnrollmentOutcomeEvents -Since $Since)
        if ($evs.Count -gt 0) {
            $e = @($evs | Sort-Object TimeCreated -Descending)[0]
            $msg = ''
            try { $msg = [string]$e.Message } catch {}
            $result.EventId = [int]$e.Id; $result.Time = Format-ImdDate $e.TimeCreated
            $result.Message = (($msg -replace '\s+', ' ').Trim())
            $result.HResult = Format-ToolkitHResultList @(Get-ToolkitHResultsFromText -Text $msg)
            if ($e.Id -eq 75) { $result.Outcome = 'Succeeded' } else { $result.Outcome = 'Failed' }
            break
        }
        $left = [int]($deadline - (Get-Date)).TotalSeconds
        Write-ToolkitActivityStatus -Text ('Waiting for enrollment event 75 (success) or 76 (failure), ' + $left + ' s left')
        Start-Sleep -Seconds 10
    }
    $result.WaitedSeconds = [int]((Get-Date) - $start).TotalSeconds
    return [PSCustomObject]$result
}

# --- Individual actions -------------------------------------------------------------------
function Invoke-ImdServiceStart {
    param([string]$Name)
    try {
        Start-Service -Name $Name -ErrorAction Stop
        $s = Get-Service -Name $Name -ErrorAction Stop
        return [PSCustomObject]@{ Ok = ([string]$s.Status -eq 'Running'); Detail = ('Status now ' + [string]$s.Status) }
    } catch { return [PSCustomObject]@{ Ok = $false; Detail = $_.Exception.Message } }
}

# Reset-AppxPackage runs in Windows PowerShell 5.1 (the Appx module) as the
# current user. Reset deletes the app's local data; Repair (Settings) keeps it.
function Invoke-ImdCompanyPortalReset {
    $cmdText = "`$ErrorActionPreference='Stop'; `$p = @(Get-AppxPackage -Name Microsoft.CompanyPortal); if (`$p.Count -eq 0) { throw 'Company Portal is not installed for this user.' }; `$p | Reset-AppxPackage; 'RESET-OK'"
    $ps5 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $r = Invoke-ToolkitBoundedCommand -FilePath $ps5 -Arguments @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command', $cmdText) -TimeoutSeconds 300
    $ok = ($r.ExitCode -eq 0 -and ((@($r.Output) -join ' ') -match 'RESET-OK'))
    return [PSCustomObject]@{ Ok = $ok; Detail = $(if ($ok) { 'Reset-AppxPackage completed. Sign in to Company Portal again.' } else { ($r.ErrorText + ' ' + (@($r.Output) -join ' ')).Trim() }) }
}

function Invoke-ImdComponentRepair {
    $sys = [Environment]::SystemDirectory
    $d = Invoke-ToolkitProcessWithActivity -FilePath (Join-Path $sys 'dism.exe') -ArgumentList '/Online /Cleanup-Image /RestoreHealth' -Label 'DISM RestoreHealth'
    if ($d.ExitCode -ne 0) { return [PSCustomObject]@{ Ok = $false; Detail = ('DISM /RestoreHealth exit code ' + $d.ExitCode + '. SFC was not started. See %windir%\Logs\DISM\dism.log.') } }
    $s = Invoke-ToolkitProcessWithActivity -FilePath (Join-Path $sys 'sfc.exe') -ArgumentList '/scannow' -Label 'SFC scannow'
    $v = ConvertFrom-ToolkitSfcVerify -Lines @($s.Output) -ExitCode $s.ExitCode
    $t = (@($s.Output) -join ' ')
    $ok = ($v -eq 'NoViolations' -or $t -match '(?i)successfully repaired')
    return [PSCustomObject]@{ Ok = $ok; Detail = ('DISM RestoreHealth OK (' + $d.DurationText + '); SFC: ' + $(if ($t -match '(?i)successfully repaired') { 'repaired files' } else { $v }) + ' (' + $s.DurationText + ')') }
}

function Invoke-ImdEnrollmentRetry {
    param([Parameter(Mandatory = $true)]$Task, [int]$MonitorMinutes = 5, [string]$RetryStatePath = '')
    $since = (Get-Date).AddSeconds(-5)
    try {
        Start-ScheduledTask -TaskPath $Task.TaskPath -TaskName $Task.TaskName -ErrorAction Stop
    } catch {
        return [PSCustomObject]@{ Ok = $false; Detail = ('Start-ScheduledTask failed: ' + $_.Exception.Message); Outcome = $null }
    }
    if ($RetryStatePath) { Add-ImdRetryAttempt -Path $RetryStatePath }
    $o = Wait-ImdEnrollmentOutcome -Since $since -Minutes $MonitorMinutes
    $info = $null
    try { $info = Get-ScheduledTaskInfo -TaskPath $Task.TaskPath -TaskName $Task.TaskName -ErrorAction Stop } catch {}
    $taskResult = ''
    if ($null -ne $info) { $taskResult = ConvertTo-ToolkitHResult (Get-ToolkitSafeProperty $info 'LastTaskResult' $null) }
    $detail = 'Outcome ' + $o.Outcome
    if ($o.EventId) { $detail += ' (event ' + $o.EventId + ' at ' + $o.Time + ')' }
    if ($o.HResult) { $detail += '; ' + $o.HResult }
    if ($taskResult) { $detail += '; task last result ' + $taskResult }
    if ($o.Outcome -eq 'NoResult') { $detail += '. No event 75 or 76 within ' + $MonitorMinutes + ' minute(s): run -Mode Verify later.' }
    return [PSCustomObject]@{ Ok = ($o.Outcome -eq 'Succeeded'); Detail = $detail; Outcome = $o }
}

function Invoke-ImdRestart {
    $msg = 'Restart requested by the Intune MDM diagnostic tool to finish pending Windows changes. Save your work. An administrator can cancel with: shutdown /a'
    $r = Invoke-ToolkitBoundedCommand -FilePath 'shutdown.exe' -Arguments @('/r', '/t', '300', '/c', $msg) -TimeoutSeconds 30
    return [PSCustomObject]@{ Ok = ($r.ExitCode -eq 0); Detail = $(if ($r.ExitCode -eq 0) { 'Restart scheduled in 5 minutes (cancel with shutdown /a).' } else { 'shutdown.exe exit ' + $r.ExitCode + ' ' + $r.ErrorText }) }
}

# --- Repair driver ----------------------------------------------------------------------------
function Invoke-ImdRepairMode {
    param(
        [Parameter(Mandatory = $true)]$Evidence,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()]$Plan,
        [Parameter(Mandatory = $true)]$Switches,
        [string]$RetryStatePath = '',
        [int]$MonitorMinutes = 5
    )
    $summary = [ordered]@{ Attempted = 0; Succeeded = 0; Failed = 0; Skipped = 0; Stopped = $false; RestartScheduled = $false; Steps = @() }
    $steps = New-Object System.Collections.Generic.List[object]
    $retriesThisRun = 0
    foreach ($s in @($Plan | Where-Object { $_.Action })) {
        if ($summary.Stopped) { break }
        $rec = [ordered]@{ Stage = $s.Stage; Title = $s.Title; Result = ''; Detail = '' }
        if (-not $s.Eligible) {
            $rec.Result = 'NotEligible'; $rec.Detail = $s.Reason
            Write-ImdLine -Tag SKIP -Text ('Stage ' + $s.Stage + ' ' + $s.Title + ': ' + $s.Reason)
            Add-ImdActionRecord -Stage ('Stage ' + $s.Stage) -Action $s.Title -Target [Environment]::MachineName -Outcome 'NotEligible' -Detail $s.Reason
            $summary.Skipped++; $steps.Add([PSCustomObject]$rec); continue
        }
        $allowed = $false; $switchName = $s.Gate
        $action = [string]$s.Action
        $details = @($s.Reason)
        $target = [Environment]::MachineName
        $task = $null
        if ($action -like 'StartService:*') { $allowed = [bool]$Switches.AllowServiceStart; $target = $action.Substring(13) }
        elseif ($action -eq 'ResetCompanyPortal') { $allowed = [bool]$Switches.AllowCompanyPortalReset; $details += 'Reset deletes Company Portal app data for this user; Repair in Settings keeps it.' }
        elseif ($action -eq 'ComponentRepair') { $allowed = [bool]$Switches.AllowComponentRepair; $details += 'DISM /RestoreHealth can take 15-60 minutes; SFC /scannow follows.' }
        elseif ($action -eq 'Restart') { $allowed = [bool]$Switches.AllowRestart; $details += 'Windows restarts 5 minutes after you confirm (shutdown /a cancels).' }
        elseif ($action -eq 'EnrollmentRetry') {
            $allowed = [bool]$Switches.AllowEnrollmentRetry
            $task = @($Evidence.Tasks | Where-Object { $_.Role -eq 'AutoEnrollment' -and -not $_.Orphaned }) | Select-Object -First 1
            $gate = Test-ImdRetryAllowed -History @(Get-ImdRetryHistory -Path $RetryStatePath) -AttemptsThisRun $retriesThisRun
            if (-not $gate.Allowed) {
                $rec.Result = 'RetryLimit'; $rec.Detail = $gate.Reason
                Write-ImdLine -Tag SKIP -Text ('Enrollment retry: ' + $gate.Reason)
                Add-ImdActionRecord -Stage 'Stage 4' -Action $s.Title -Target $target -Outcome 'RetryLimit' -Detail $gate.Reason
                $summary.Skipped++; $steps.Add([PSCustomObject]$rec); continue
            }
            $details += ('Runs the existing task once: ' + $task.TaskPath + $task.TaskName)
            $details += ('Then watches ' + $script:ImdEnrollChannel + ' for event 75 or 76 for up to ' + $MonitorMinutes + ' minute(s).')
        }
        $ok = Test-ImdActionApproved -Stage ('Stage ' + $s.Stage) -Action $s.Title -Target $target -Allowed $allowed -AllowSwitch $switchName -Word $s.Word -Details $details
        if (-not $ok) { $rec.Result = 'NotApproved'; $summary.Skipped++; $steps.Add([PSCustomObject]$rec); continue }
        $summary.Attempted++
        Write-ImdLine -Tag ACTION -Text ('Stage ' + $s.Stage + ': ' + $s.Title)
        $r = $null
        if ($action -like 'StartService:*') { $r = Invoke-ImdServiceStart -Name $target }
        elseif ($action -eq 'ResetCompanyPortal') { $r = Invoke-ImdCompanyPortalReset }
        elseif ($action -eq 'ComponentRepair') { $r = Invoke-ImdComponentRepair }
        elseif ($action -eq 'EnrollmentRetry') { $retriesThisRun++; $r = Invoke-ImdEnrollmentRetry -Task $task -MonitorMinutes $MonitorMinutes -RetryStatePath $RetryStatePath }
        elseif ($action -eq 'Restart') { $r = Invoke-ImdRestart; if ($r.Ok) { $summary.RestartScheduled = $true } }
        $rec.Detail = $r.Detail
        if ($r.Ok) {
            $rec.Result = 'Succeeded'; $summary.Succeeded++
            Write-ImdLine -Tag PASS -Text ($s.Title + ': ' + $r.Detail)
            Add-ImdActionRecord -Stage ('Stage ' + $s.Stage) -Action $s.Title -Target $target -Outcome 'Succeeded' -Detail $r.Detail
        } else {
            $rec.Result = 'Failed'; $summary.Failed++; $summary.Stopped = $true
            Write-ImdLine -Tag FAIL -Text ($s.Title + ': ' + $r.Detail + ' Later stages were not run.')
            Add-ImdActionRecord -Stage ('Stage ' + $s.Stage) -Action $s.Title -Target $target -Outcome 'Failed' -Detail $r.Detail
        }
        $steps.Add([PSCustomObject]$rec)
    }
    $summary.Steps = @($steps.ToArray())
    return [PSCustomObject]$summary
}

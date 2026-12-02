# ============================================================================
# Component : Toolkit-ScheduledTaskState
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: SafeHelpers, HResult
# Purpose   : Read-only inventory of the scheduled tasks under one task folder.
#               Get-ToolkitScheduledTaskState - TaskPath, TaskName, State, Enabled,
#                   LastRunTime, NextRunTime, LastTaskResult and its hex form, the
#                   first action (Executable, ExecutableExists, Arguments), Principal.
#                   Returns Tasks and Error. Nothing is started, changed or removed.
# Source    : Windows11-Intune-MDM-Diagnostic 1.0.0, renamed with the Toolkit-
#             prefix. Written there first, moved here so later tools reuse it.
# ============================================================================
Set-StrictMode -Version 2.0

function Get-ToolkitScheduledTaskState {
    param([Parameter(Mandatory = $true)][string]$TaskPath)
    $rows = New-Object System.Collections.Generic.List[object]
    $tasks = @()
    $err = ''
    try { $tasks = @(Get-ScheduledTask -TaskPath $TaskPath -ErrorAction Stop) } catch {
        if ($_.Exception.Message -notmatch '(?i)no matching|not found|cannot find') { $err = $_.Exception.Message }
    }
    foreach ($t in $tasks) {
        $info = $null
        try { $info = Get-ScheduledTaskInfo -TaskName $t.TaskName -TaskPath $t.TaskPath -ErrorAction Stop } catch {}
        $exe = ''; $taskArgs = ''
        try {
            $a = @($t.Actions) | Select-Object -First 1
            if ($null -ne $a) { $exe = [string](Get-ToolkitSafeProperty $a 'Execute' ''); $taskArgs = [string](Get-ToolkitSafeProperty $a 'Arguments' '') }
        } catch {}
        $exeExpanded = [Environment]::ExpandEnvironmentVariables($exe)
        $exeExists = $null
        if ($exeExpanded) {
            $exeExists = Test-Path -LiteralPath $exeExpanded
            if (-not $exeExists -and -not [System.IO.Path]::IsPathRooted($exeExpanded)) { $exeExists = Test-Path -LiteralPath (Join-Path ([Environment]::SystemDirectory) $exeExpanded) }
        }
        $last = $null; $lastRun = ''; $nextRun = ''
        if ($null -ne $info) {
            $last = Get-ToolkitSafeProperty $info 'LastTaskResult' $null
            $lr = Get-ToolkitSafeProperty $info 'LastRunTime' $null; if ($null -ne $lr) { try { $lastRun = ([datetime]$lr).ToString('yyyy-MM-dd HH:mm:ss') } catch {} }
            $nr = Get-ToolkitSafeProperty $info 'NextRunTime' $null; if ($null -ne $nr) { try { $nextRun = ([datetime]$nr).ToString('yyyy-MM-dd HH:mm:ss') } catch {} }
        }
        $principal = ''
        try { $principal = [string]$t.Principal.UserId; if (-not $principal) { $principal = [string]$t.Principal.GroupId } } catch {}
        $rows.Add([PSCustomObject]@{
            TaskPath = $t.TaskPath; TaskName = $t.TaskName; State = [string]$t.State; Enabled = ([string]$t.State -ne 'Disabled')
            LastRunTime = $lastRun; NextRunTime = $nextRun; LastTaskResult = $last; LastTaskResultHex = (ConvertTo-ToolkitHResult $last)
            Executable = $exe; ExecutableExists = $exeExists; Arguments = $taskArgs; Principal = $principal
        })
    }
    return [PSCustomObject]@{ Tasks = @($rows.ToArray()); Error = $err }
}

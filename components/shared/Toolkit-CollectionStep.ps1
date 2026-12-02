# ============================================================================
# Component : Toolkit-CollectionStep
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: nothing (takes the object from ExecutionContext,
#             Get-ToolkitExecutionContext, or any object with IsAdmin,
#             IsSystem and ContextKind)
# Purpose   : Run each diagnostic step only where the session has the rights
#             it needs, and record what was and was not collected.
#               New-ToolkitCoverage           - an empty coverage log
#               Get-ToolkitRightsCheck        - Met, Partial or NotMet for a
#                                               Requires value in a context
#               Invoke-ToolkitCollectionStep  - run a script block, or skip it,
#                                               and add one coverage row
#               Add-ToolkitCoverageNote       - mark a step that ran as Partial
#                                               (for example some keys denied)
#               Get-ToolkitCoverageSummary    - counts, Complete flag, the rows
#                                               not fully collected, and how to
#                                               get them
#               Format-ToolkitCoverageText    - plain-text table for reports
#             Requires values:
#               None          - any context
#               Admin         - skipped unless elevated or SYSTEM
#               System        - skipped unless running as SYSTEM
#               User          - skipped when running as SYSTEM (per-user state)
#               AdminForFull  - runs anyway; Partial unless elevated or SYSTEM
#               SystemForFull - runs anyway; Partial unless SYSTEM
#               UserForFull   - runs anyway; Partial when running as SYSTEM
#             A step that throws "access denied" (UnauthorizedAccessException,
#             SecurityException such as "Requested registry access is not
#             allowed", or a PermissionDenied error) is recorded as AccessDenied,
#             any other error as Failed; the tool keeps going either way.
# ============================================================================
Set-StrictMode -Version 2.0

function New-ToolkitCoverage {
    return [PSCustomObject]@{ Rows = (New-Object System.Collections.Generic.List[object]) }
}

function Get-ToolkitRightsCheck {
    param([string]$Requires = 'None', [Parameter(Mandatory = $true)]$Context)
    $isSystem = [bool]$Context.IsSystem
    $isAdmin = ([bool]$Context.IsAdmin) -or $isSystem
    $how = ''
    $state = 'Met'
    switch ($Requires) {
        'Admin' { if (-not $isAdmin) { $state = 'NotMet'; $how = 'Run elevated (Run as administrator) or as SYSTEM.' } }
        'System' { if (-not $isSystem) { $state = 'NotMet'; $how = 'Run as SYSTEM (for example from Intune, an RMM agent or a scheduled task).' } }
        'User' { if ($isSystem) { $state = 'NotMet'; $how = 'Run once more as the signed-in user (not SYSTEM).' } }
        'AdminForFull' { if (-not $isAdmin) { $state = 'Partial'; $how = 'Run elevated (Run as administrator) or as SYSTEM for the full result.' } }
        'SystemForFull' { if (-not $isSystem) { $state = 'Partial'; $how = 'Run as SYSTEM for the full result.' } }
        'UserForFull' { if ($isSystem) { $state = 'Partial'; $how = 'Run once more as the signed-in user for the user part.' } }
        default { }
    }
    return [PSCustomObject]@{ State = $state; HowToGetFull = $how }
}

function Invoke-ToolkitCollectionStep {
    param(
        [Parameter(Mandatory = $true)]$Coverage,
        [Parameter(Mandatory = $true)][string]$Name,
        [string]$Area = '',
        [ValidateSet('None', 'Admin', 'System', 'User', 'AdminForFull', 'SystemForFull', 'UserForFull')][string]$Requires = 'None',
        [Parameter(Mandatory = $true)]$Context,
        [Parameter(Mandatory = $true)][scriptblock]$ScriptBlock,
        [string]$PartialNote = ''
    )
    $chk = Get-ToolkitRightsCheck -Requires $Requires -Context $Context
    $row = [ordered]@{
        Area = $Area; Name = $Name; Requires = $Requires; Context = [string]$Context.ContextKind; Status = ''
        Reason = ''; HowToGetFull = $chk.HowToGetFull; DurationSeconds = 0
    }
    if ($chk.State -eq 'NotMet') {
        $row.Status = 'Skipped'
        switch ($Requires) {
            'Admin' { $row.Reason = 'Needs Administrator.' }
            'System' { $row.Reason = 'Needs SYSTEM.' }
            'User' { $row.Reason = 'Per-user state; not visible to SYSTEM.' }
        }
        $Coverage.Rows.Add([PSCustomObject]$row)
        return $null
    }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $result = $null
    try {
        $result = & $ScriptBlock
        if ($chk.State -eq 'Partial') {
            $row.Status = 'Partial'
            if ($PartialNote) { $row.Reason = $PartialNote } else { $row.Reason = 'Collected with the rights of this session only.' }
        } else { $row.Status = 'Collected' }
    } catch {
        $msg = $_.Exception.Message
        # Registry reads throw SecurityException "Requested registry access is not allowed";
        # the provider may wrap it, so the inner exception and the error category count too.
        $inner = $_.Exception.InnerException
        $denied = ($_.Exception -is [System.UnauthorizedAccessException]) -or ($_.Exception -is [System.Security.SecurityException]) -or
            ($null -ne $inner -and (($inner -is [System.UnauthorizedAccessException]) -or ($inner -is [System.Security.SecurityException]))) -or
            ([string]$_.CategoryInfo.Category -eq 'PermissionDenied') -or
            ($msg -match '(?i)access (is )?denied|access is not allowed|0x80070005|unauthorized|PermissionDenied')
        if ($denied) {
            $row.Status = 'AccessDenied'
            if (-not $row.HowToGetFull) { $row.HowToGetFull = 'Run elevated or as SYSTEM.' }
        } else { $row.Status = 'Failed' }
        $row.Reason = $msg
        $result = $null
    }
    $sw.Stop()
    $row.DurationSeconds = [Math]::Round($sw.Elapsed.TotalSeconds, 1)
    $Coverage.Rows.Add([PSCustomObject]$row)
    return $result
}

function Add-ToolkitCoverageNote {
    param([Parameter(Mandatory = $true)]$Coverage, [Parameter(Mandatory = $true)][string]$Name, [string]$Reason = '', [string]$HowToGetFull = '')
    for ($i = $Coverage.Rows.Count - 1; $i -ge 0; $i--) {
        $r = $Coverage.Rows[$i]
        if ($r.Name -ne $Name) { continue }
        if ($r.Status -eq 'Collected') { $r.Status = 'Partial' }
        if ($Reason) { if ($r.Reason) { $r.Reason = $r.Reason + ' ' + $Reason } else { $r.Reason = $Reason } }
        if ($HowToGetFull -and -not $r.HowToGetFull) { $r.HowToGetFull = $HowToGetFull }
        return $true
    }
    return $false
}

function Get-ToolkitCoverageSummary {
    param([Parameter(Mandatory = $true)]$Coverage)
    $rows = @($Coverage.Rows.ToArray())
    $count = { param($s) @($rows | Where-Object { $_.Status -eq $s }).Count }
    $missing = @($rows | Where-Object { $_.Status -ne 'Collected' })
    $how = @($missing | Where-Object { $_.HowToGetFull } | ForEach-Object { $_.HowToGetFull } | Select-Object -Unique)
    return [PSCustomObject]@{
        Total = $rows.Count; Collected = (& $count 'Collected'); Partial = (& $count 'Partial'); Skipped = (& $count 'Skipped')
        AccessDenied = (& $count 'AccessDenied'); Failed = (& $count 'Failed'); Complete = ($missing.Count -eq 0)
        NotFullyCollected = $missing; HowToGetFull = $how
    }
}

function Format-ToolkitCoverageText {
    param([Parameter(Mandatory = $true)]$Coverage)
    $s = Get-ToolkitCoverageSummary -Coverage $Coverage
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('Collection coverage: ' + $s.Collected + ' collected, ' + $s.Partial + ' partial, ' + $s.Skipped + ' skipped, ' + $s.AccessDenied + ' access denied, ' + $s.Failed + ' failed (of ' + $s.Total + ').')
    foreach ($r in @($s.NotFullyCollected)) {
        $t = '  [' + $r.Status + '] ' + $(if ($r.Area) { $r.Area + ': ' } else { '' }) + $r.Name
        if ($r.Reason) { $t += ' - ' + $r.Reason }
        if ($r.HowToGetFull) { $t += ' -> ' + $r.HowToGetFull }
        $lines.Add($t)
    }
    return @($lines.ToArray())
}

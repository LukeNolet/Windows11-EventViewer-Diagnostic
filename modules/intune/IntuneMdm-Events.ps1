# ============================================================================
# Component : IntuneMdm-Events
# Version   : 1.2.1
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Phase G: Event Viewer evidence and event meanings.
#             Embedded unchanged into the launcher by tools/sync-components.mjs.
# ============================================================================
# ===========================================================================
# Phase G - Event Viewer
# ===========================================================================
$script:ImdChannelPatterns = @(
    'Microsoft-Windows-DeviceManagement-Enterprise-Diagnostics-Provider/*',
    'Microsoft-Windows-ModernDeployment-Diagnostics-Provider/*',
    'Microsoft-Windows-User Device Registration/Admin',
    'Microsoft-Windows-AAD/Operational',
    'Microsoft-Windows-Crypto-NCrypt/Operational',
    'Microsoft-Windows-TaskScheduler/Operational',
    'Microsoft-Windows-AppXDeploymentServer/Operational',
    'Application',
    'System'
)
$script:ImdWantedChannels = @(
    'Microsoft-Windows-DeviceManagement-Enterprise-Diagnostics-Provider/Admin',
    'Microsoft-Windows-DeviceManagement-Enterprise-Diagnostics-Provider/Operational',
    'Microsoft-Windows-DeviceManagement-Enterprise-Diagnostics-Provider/Enrollment',
    'Microsoft-Windows-DeviceManagement-Enterprise-Diagnostics-Provider/Sync',
    'Microsoft-Windows-ModernDeployment-Diagnostics-Provider/Autopilot',
    'Microsoft-Windows-ModernDeployment-Diagnostics-Provider/ManagementService',
    'Microsoft-Windows-User Device Registration/Admin',
    'Microsoft-Windows-AAD/Operational',
    'Microsoft-Windows-Crypto-NCrypt/Operational',
    'Microsoft-Windows-TaskScheduler/Operational',
    'Microsoft-Windows-AppXDeploymentServer/Operational',
    'Application',
    'System'
)

# Provider-qualified event meanings. Only 75 and 76 (and the Task Scheduler
# IDs) are described on Microsoft Learn; the other IDs are read from the event
# message text and labelled that way.
function Get-ImdEventMeaning {
    param([string]$Provider, [int]$Id)
    $p = $Provider.ToLowerInvariant()
    if ($p -like '*devicemanagement-enterprise-diagnostics-provider*') {
        switch ($Id) {
            75 { return 'Auto MDM Enroll: Succeeded (Microsoft Learn)' }
            76 { return 'Auto MDM Enroll: Failed, error code in the event (Microsoft Learn)' }
            286 { return 'Management session retry scheduling (meaning from the event text)' }
            404 { return 'CSP command failure (meaning from the event text; one CSP failure is not proof that enrollment failed)' }
            454 { return 'CSP command failure (meaning from the event text; one CSP failure is not proof that enrollment failed)' }
            813 { return 'Policy processing (meaning from the event text)' }
        }
        return ''
    }
    if ($p -like '*taskscheduler*') {
        switch ($Id) {
            107 { return 'Task triggered on a schedule (Microsoft Learn: auto-enrollment task trigger)' }
            102 { return 'Task completed; logged whether enrollment succeeded or not (Microsoft Learn)' }
            7016 { return 'Task could not start (Microsoft Learn: outdated enrollment entries or another MDM)' }
        }
        return ''
    }
    if ($p -eq 'application error' -and $Id -eq 1000) { return 'Application crash (faulting application and module in the event)' }
    if ($p -eq 'windows error reporting' -and $Id -eq 1001) { return 'Windows Error Reporting bucket for a crash' }
    if ($p -eq 'service control manager' -and ($Id -eq 7031 -or $Id -eq 7034)) { return 'A service terminated unexpectedly' }
    return ''
}

function Test-ImdRelevantEvent {
    param([string]$LogName, [string]$Provider, [int]$Id, [int]$Level, [string]$Message)
    $msg = [string]$Message
    if ($LogName -like 'Microsoft-Windows-DeviceManagement-Enterprise*' -or $LogName -like 'Microsoft-Windows-ModernDeployment*' -or $LogName -like 'Microsoft-Windows-User Device Registration*') {
        return ($Level -le 3 -or @(75, 76, 286, 404, 454, 813) -contains $Id)
    }
    if ($LogName -eq 'Microsoft-Windows-AAD/Operational') { return ($Level -le 3) }
    if ($LogName -eq 'Microsoft-Windows-Crypto-NCrypt/Operational') { return ($Level -le 3) }
    if ($LogName -eq 'Microsoft-Windows-TaskScheduler/Operational') { return ($msg -match '(?i)EnterpriseMgmt') }
    if ($LogName -eq 'Microsoft-Windows-AppXDeploymentServer/Operational') { return ($Level -le 3 -and $msg -match '(?i)CompanyPortal') }
    if ($LogName -eq 'Application') {
        if (($Provider -eq 'Application Error' -and $Id -eq 1000) -or ($Provider -eq 'Windows Error Reporting' -and $Id -eq 1001)) {
            return ($msg -match '(?i)DmEnrollmentSvc|dmwappush|IntuneManagementExtension|omadmclient|deviceenroller|windows\.internal\.management|CompanyPortal|svchost\.exe_DmEnrollmentSvc')
        }
        return $false
    }
    if ($LogName -eq 'System') {
        if ($Provider -eq 'Service Control Manager' -and ($Id -eq 7031 -or $Id -eq 7034)) {
            return ($msg -match '(?i)Device Management Enrollment|Device Management Wireless|Intune Management Extension|DmEnrollmentSvc|dmwappushservice|IntuneManagementExtension')
        }
        return $false
    }
    return $false
}

function ConvertTo-ImdEventRow {
    param($Event, [datetime]$RunStart, $LastBoot)
    $msg = ''
    try { $msg = [string]$Event.Message } catch {}
    if ([string]::IsNullOrEmpty($msg)) {
        try { $msg = (@($Event.Properties | ForEach-Object { [string]$_.Value }) -join ' | ') } catch {}
    }
    $flat = ($msg -replace '\s+', ' ').Trim()
    if ($flat.Length -gt 600) { $flat = $flat.Substring(0, 600) + '...' }
    $faultModule = ''; $exceptionCode = ''; $faultApp = ''
    if ($Event.ProviderName -eq 'Application Error' -and $Event.Id -eq 1000) {
        try {
            $props = @($Event.Properties | ForEach-Object { [string]$_.Value })
            if ($props.Count -ge 7) { $faultApp = $props[0]; $faultModule = $props[3]; $exceptionCode = ConvertTo-ToolkitHResult $props[6] }
        } catch {}
        if (-not $faultModule -and $msg -match '(?i)Faulting module name:\s*([^,\r\n]+)') { $faultModule = $Matches[1].Trim() }
        if (-not $exceptionCode -and $msg -match '(?i)Exception code:\s*(0x[0-9a-f]+)') { $exceptionCode = ConvertTo-ToolkitHResult $Matches[1] }
        if ($msg -match '(?i)svchost\.exe_(\w+)') { $faultApp = $faultApp + ' (' + $Matches[1] + ')' }
    }
    $hr = @(Get-ToolkitHResultsFromText -Text $msg)
    if ($exceptionCode -and -not ($hr -contains $exceptionCode)) { $hr = @($hr) + @($exceptionCode) }
    $afterBoot = $null
    if ($null -ne $LastBoot) { $afterBoot = ($Event.TimeCreated -gt [datetime]$LastBoot) }
    return [PSCustomObject]@{
        TimeCreated = Format-ImdDate $Event.TimeCreated; TimeValue = $Event.TimeCreated; LogName = $Event.LogName; Provider = $Event.ProviderName
        Id = [int]$Event.Id; Level = [string]$Event.LevelDisplayName; LevelValue = [int]$Event.Level; Meaning = (Get-ImdEventMeaning -Provider $Event.ProviderName -Id $Event.Id)
        HResults = ($hr -join ' '); HResultNames = (Format-ToolkitHResultList $hr); FaultingApplication = $faultApp; FaultingModule = $faultModule
        ExceptionCode = $exceptionCode; NewThisRun = ($Event.TimeCreated -ge $RunStart); AfterLastBoot = $afterBoot
        AgeDays = [Math]::Round(((Get-Date) - $Event.TimeCreated).TotalDays, 1); Message = $flat
    }
}

function Get-ImdEnrollmentEvents {
    param([int]$LookbackDays = 30, [datetime]$RunStart = (Get-Date), $LastBoot = $null, [int]$MaxPerChannel = 1500)
    $channels = Get-ToolkitEventChannelList -Patterns $script:ImdChannelPatterns -Wanted $script:ImdWantedChannels
    $rows = New-Object System.Collections.Generic.List[object]
    $start = (Get-Date).AddDays(-1 * $LookbackDays)
    $notes = New-Object System.Collections.Generic.List[string]
    foreach ($ch in @($channels.Present)) {
        if (-not $ch.Enabled -and $ch.RecordCount -eq 0) { continue }
        $filter = @{ LogName = $ch.LogName; StartTime = $start }
        if ($ch.LogName -eq 'Application') { $filter['ProviderName'] = @('Application Error', 'Windows Error Reporting'); $filter['Id'] = @(1000, 1001) }
        if ($ch.LogName -eq 'System') { $filter['ProviderName'] = 'Service Control Manager'; $filter['Id'] = @(7031, 7034) }
        $events = @()
        try { $events = @(Get-WinEvent -FilterHashtable $filter -MaxEvents $MaxPerChannel -ErrorAction Stop) } catch {
            if ($_.Exception.Message -notmatch '(?i)No events were found') { $notes.Add($ch.LogName + ': ' + $_.Exception.Message) }
        }
        foreach ($ev in $events) {
            $msg = ''
            try { $msg = [string]$ev.Message } catch {}
            if (Test-ImdRelevantEvent -LogName $ev.LogName -Provider $ev.ProviderName -Id $ev.Id -Level $ev.Level -Message $msg) {
                $rows.Add((ConvertTo-ImdEventRow -Event $ev -RunStart $RunStart -LastBoot $LastBoot))
            }
        }
    }
    return [PSCustomObject]@{ Rows = @($rows.ToArray() | Sort-Object TimeValue -Descending); Channels = $channels; Notes = @($notes.ToArray()); LookbackDays = $LookbackDays }
}

function Get-ImdServiceCrashSummary {
    param([AllowEmptyCollection()]$Rows, [string]$ServiceName = 'DmEnrollmentSvc', [datetime]$Now = (Get-Date))
    $hits = @($Rows | Where-Object {
        ($_.Provider -eq 'Application Error' -and ($_.FaultingApplication -match ('(?i)' + $ServiceName) -or $_.Message -match ('(?i)svchost\.exe_' + $ServiceName))) -or
        ($_.Provider -eq 'Service Control Manager' -and $_.Message -match ('(?i)' + $ServiceName + '|Device Management Enrollment'))
    })
    if ($hits.Count -eq 0) { return [PSCustomObject]@{ Service = $ServiceName; Count = 0; Status = 'NONE'; LastSeen = ''; Modules = @(); ExceptionCodes = @() } }
    $sorted = @($hits | Sort-Object TimeValue -Descending)
    $days = @($sorted | ForEach-Object { ([datetime]$_.TimeValue).Date } | Select-Object -Unique).Count
    $status = Get-ToolkitRecencyStatus -LastSeen $sorted[0].TimeValue -Count $sorted.Count -ActiveDays $days -Now $Now
    if (@($sorted | Where-Object { $_.NewThisRun }).Count -gt 0) { $status = 'NEW' }
    return [PSCustomObject]@{
        Service = $ServiceName; Count = $sorted.Count; Status = $status; LastSeen = $sorted[0].TimeCreated
        Modules = @($sorted | Where-Object { $_.FaultingModule } | ForEach-Object { $_.FaultingModule } | Select-Object -Unique)
        ExceptionCodes = @($sorted | Where-Object { $_.ExceptionCode } | ForEach-Object { $_.ExceptionCode } | Select-Object -Unique)
    }
}

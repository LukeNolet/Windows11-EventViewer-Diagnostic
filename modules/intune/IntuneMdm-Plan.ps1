# ============================================================================
# Component : IntuneMdm-Plan
# Version   : 1.2.1
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Remediation plan (Plan mode) and verification against the success criteria.
#             Embedded unchanged into the launcher by tools/sync-components.mjs.
# ============================================================================
# ===========================================================================
# Remediation plan (Plan mode) - ordered by increasing risk
# ===========================================================================
function New-ImdPlanStep {
    param([int]$Stage, [string]$Title, [bool]$Eligible, [string]$Reason, [string]$Gate = '', [string]$Word = '', [string]$Risk = 'Low', [string[]]$Manual = @(), [string]$Action = '')
    return [PSCustomObject]@{ Stage = $Stage; Title = $Title; Eligible = $Eligible; Reason = $Reason; Gate = $Gate; Word = $Word; Risk = $Risk; Manual = @($Manual); Action = $Action }
}

function New-ImdRemediationPlan {
    param([Parameter(Mandatory = $true)]$Evidence, [Parameter(Mandatory = $true)][AllowEmptyCollection()]$Classifications)
    $cats = @{}
    foreach ($c in @($Classifications)) { $cats[$c.Category] = $c }
    $intune = @($Evidence.Enrollments | Where-Object { $_.IsIntuneCandidate })
    $healthy = @($intune | Where-Object { Test-ImdEnrollmentHealthy $_ })
    $steps = New-Object System.Collections.Generic.List[object]

    # Stage 1 - low-risk recovery
    $stopped = @($Evidence.Services | Where-Object { $_.Assessment -eq 'StoppedButExpectedRunning' })
    foreach ($s in $stopped) {
        $steps.Add((New-ImdPlanStep -Stage 1 -Title ('Start the ' + $s.Name + ' service') -Eligible $true -Reason ($s.Name + ' should be running and its start type is ' + $s.StartMode) -Gate '-AllowServiceStart' -Word 'REPAIR' -Action ('StartService:' + $s.Name)))
    }
    $steps.Add((New-ImdPlanStep -Stage 1 -Title 'Ask for a management sync' -Eligible ($healthy.Count -gt 0) -Reason $(if ($healthy.Count -gt 0) { 'A complete enrollment exists; a sync refreshes policy and the check-in time.' } else { 'No complete enrollment to sync.' }) -Manual @('As the signed-in user: Settings > Accounts > Access work or school > (work account) > Info > Sync', 'Or Company Portal > Settings > Sync', 'Or, as an administrator: Intune admin center > Devices > (device) > Sync')))
    $steps.Add((New-ImdPlanStep -Stage 1 -Title 'Re-run -Mode Verify after any change' -Eligible $true -Reason 'Newly generated enrollment events (marked NEW) are the evidence that a change worked.'))

    # Stage 2 - Company Portal (only with healthy enrollment, user context)
    if ($cats.ContainsKey('Company Portal application failure')) {
        $ctxOk = (-not $Evidence.Context.IsSystem) -and ($Evidence.Context.IsIntendedUser -ne $false)
        $eligible = ($healthy.Count -gt 0) -and $ctxOk
        $reason = 'Enrollment is healthy and the tool runs as the intended user.'
        if ($healthy.Count -eq 0) { $reason = 'Refused: MDM enrollment is not healthy; fix enrollment first.' }
        elseif (-not $ctxOk) { $reason = 'Refused: Company Portal can only be reset in the intended user''s own context (not SYSTEM, not another user).' }
        $steps.Add((New-ImdPlanStep -Stage 2 -Title 'Reset Company Portal for the intended user' -Eligible $eligible -Reason $reason -Gate '-AllowCompanyPortalReset' -Word 'REPAIR' -Action 'ResetCompanyPortal' -Manual @('Settings > Apps > Installed apps > Company Portal > Advanced options > Repair (keeps data), then Reset only if Repair does not help')))
    }

    # Stage 3 - Windows components
    $comp = $null; if ($cats.ContainsKey('Windows component corruption')) { $comp = $cats['Windows component corruption'] }
    $steps.Add((New-ImdPlanStep -Stage 3 -Title 'DISM /RestoreHealth then SFC /scannow' -Eligible ($null -ne $comp -and $comp.Confidence -eq 'High') -Reason $(if ($null -ne $comp) { 'Component damage: ' + (@($comp.Supporting) -join '; ') } else { 'Not justified: no component damage was found. Do not run DISM or SFC as a general fix.' }) -Gate '-AllowComponentRepair' -Word 'REPAIR' -Risk 'Medium' -Action 'ComponentRepair'))

    # Stage 4 - enrollment recovery
    $blockers = New-Object System.Collections.Generic.List[string]
    if ($healthy.Count -gt 0) { $blockers.Add('a complete enrollment already exists') }
    if ($Evidence.Join.AzureAdJoined -ne 'YES') { $blockers.Add('the device is not Microsoft Entra (hybrid) joined') }
    if ($Evidence.Join.DeviceAuthStatus -ne 'SUCCESS') { $blockers.Add('DeviceAuthStatus is not SUCCESS') }
    if ($cats.ContainsKey('Intune licensing or enrollment scope failure') -and $cats['Intune licensing or enrollment scope failure'].Confidence -eq 'High') { $blockers.Add('licensing or MDM scope must be fixed by an administrator first') }
    if ($Evidence.Network.Tested -and -not $Evidence.Network.AllRequiredOk) { $blockers.Add('required endpoints are not reachable') }
    $task = @($Evidence.Tasks | Where-Object { $_.Role -eq 'AutoEnrollment' -and -not $_.Orphaned })
    if ($task.Count -eq 0) { $blockers.Add('no existing auto-enrollment scheduled task was found to retry (a supported noninteractive method could not be established)') }
    $retryEligible = ($blockers.Count -eq 0)
    $manual = @(
        'Technician-assisted enrollment as the intended user: Settings > Accounts > Access work or school, or Company Portal sign-in (Entra joined device).',
        'Hybrid joined device: Group Policy "Enable automatic MDM enrollment using default Microsoft Entra credentials" creates the auto-enrollment task.',
        'Before retrying: verify Intune license, MDM user scope, enrollment restrictions and the Autopilot record (Graph mode).'
    )
    $steps.Add((New-ImdPlanStep -Stage 4 -Title 'Run the existing auto-enrollment task once and watch for event 75 / 76' -Eligible $retryEligible -Reason $(if ($retryEligible) { 'Entra joined, DeviceAuthStatus SUCCESS, no blocking scope or network finding, and the auto-enrollment task exists.' } else { 'Not eligible: ' + ($blockers.ToArray() -join '; ') }) -Gate '-AllowEnrollmentRetry' -Word 'ENROLL' -Risk 'Medium' -Action 'EnrollmentRetry' -Manual $manual))

    # Restart (only when Windows reports one pending)
    if ($Evidence.PendingReboot) {
        $steps.Add((New-ImdPlanStep -Stage 4 -Title 'Restart in 5 minutes (a restart is pending)' -Eligible $true -Reason 'Windows reports a pending restart; a remote support session normally reconnects after the restart.' -Gate '-AllowRestart' -Word 'RESTART' -Action 'Restart'))
    }

    # Stage 5 - advanced (never automatic)
    $adv = @(
        'Prerequisites before any destructive recovery: a second administrative access path (local admin or LAPS), a verified user data backup, and the BitLocker recovery key available to an authorized person.',
        'Autopilot Reset: restores the device to its original settings and removes personal files, apps and settings (Intune remote action).',
        'Intune Wipe: restores factory settings and removes all data and settings.',
        'Reset this PC (local): Windows recovery option; plan re-enrollment through Autopilot afterwards.',
        'Fresh Start: reinstalls Windows and removes OEM apps; with "Retain user data" the device stays Entra joined and re-enrolls at sign-in.',
        'A fresh Autopilot deployment is preferable to manual registry or task cleanup when the local enrollment state cannot be recovered with a supported method.'
    )
    $steps.Add((New-ImdPlanStep -Stage 5 -Title 'Advanced recovery recommendation (manual only)' -Eligible $false -Reason 'Never performed by this tool.' -Risk 'High' -Manual $adv))
    return @($steps.ToArray())
}

# ===========================================================================
# Verification against the success criteria
# ===========================================================================
function Get-ImdRecoveryVerdict {
    param([Parameter(Mandatory = $true)]$Evidence, [Parameter(Mandatory = $true)][AllowEmptyCollection()]$Classifications)
    $intune = @($Evidence.Enrollments | Where-Object { $_.IsIntuneCandidate })
    $healthy = @($intune | Where-Object { Test-ImdEnrollmentHealthy $_ })
    $cats = @($Classifications | ForEach-Object { $_.Category })
    $cloud = $Evidence.Cloud
    $cloudOk = ($null -ne $cloud -and (Get-ToolkitSafeProperty $cloud 'TenantVerified' $false) -eq $true)
    $md = $null; if ($cloudOk) { $md = Get-ToolkitSafeProperty $cloud 'ManagedDevice' $null }
    $c = New-Object System.Collections.Generic.List[object]
    $add = { param($name, $state, $detail) $c.Add([PSCustomObject]@{ Criterion = $name; State = $state; Detail = $detail }) }
    & $add 'Microsoft Entra join healthy' $(if ($Evidence.Join.AzureAdJoined -eq 'YES') { 'Pass' } else { 'Fail' }) ('AzureAdJoined=' + $Evidence.Join.AzureAdJoined)
    & $add 'DeviceAuthStatus SUCCESS' $(if ($Evidence.Join.DeviceAuthStatus -eq 'SUCCESS') { 'Pass' } else { 'Fail' }) $Evidence.Join.DeviceAuthStatus
    if ($Evidence.Join.UserFieldsValid) { & $add 'Intended user authentication' $(if ($Evidence.Join.AzureAdPrt -eq 'YES') { 'Pass' } else { 'Fail' }) ('AzureAdPrt=' + $Evidence.Join.AzureAdPrt) }
    else { & $add 'Intended user authentication' 'NotVerified' 'Run -Mode Verify once as the signed-in user (SYSTEM cannot see the user PRT)' }
    & $add 'Valid MDM certificate with accessible private key' $(if ($healthy.Count -gt 0) { 'Pass' } else { 'Fail' }) ($healthy.Count.ToString() + ' complete enrollment(s)')
    & $add 'Local enrollment records consistent' $(if ($cats -contains 'Inconsistent local enrollment state') { 'Fail' } else { 'Pass' }) ''
    $ev75 = @(Get-ImdSignature $Evidence '*DeviceManagement-Enterprise-Diagnostics-Provider*' 75 | Where-Object { Test-ToolkitCurrentStatus $_.Status })
    $recentSync = $false
    if ($null -ne $md) { try { $recentSync = (([datetime](Get-ToolkitSafeProperty $md 'LastSyncDateTime' '')) -gt (Get-Date).AddHours(-24)) } catch { $recentSync = $false } }
    & $add 'Successful management session' $(if ($recentSync) { 'Pass' } elseif ($ev75.Count -gt 0) { 'Indicated' } elseif ($cloudOk) { 'Fail' } else { 'NotVerified' }) $(if ($recentSync) { 'Intune last check-in within 24 hours' } elseif ($ev75.Count -gt 0) { 'Event 75 is current (local evidence only)' } else { '' })
    if ($cloudOk) {
        & $add 'Matching Intune cloud record' $(if ($null -ne $md) { 'Pass' } else { 'Fail' }) ([string](Get-ToolkitSafeProperty $cloud 'Verdict' ''))
        $corr = Get-ToolkitSafeProperty $cloud 'Correlation' $null
        & $add 'Identity matches Entra device and serial' $(if ($null -ne $corr -and (Get-ToolkitSafeProperty $corr 'IdentityMatches' $null) -eq $true) { 'Pass' } else { 'Fail' }) ''
        & $add 'Intune last check-in updates' $(if ($recentSync) { 'Pass' } else { 'Fail' }) $(if ($null -ne $md) { [string](Get-ToolkitSafeProperty $md 'LastSyncDateTime' '') } else { '' })
        & $add 'Corporate ownership' $(if ($null -ne $md -and [string](Get-ToolkitSafeProperty $md 'Ownership' '') -eq 'company') { 'Pass' } else { 'Fail' }) $(if ($null -ne $md) { [string](Get-ToolkitSafeProperty $md 'Ownership' '') } else { '' })
        if ($Evidence.Context.ExpectedUserUPN) { & $add 'Primary user correct' $(if ($null -ne $md -and [string](Get-ToolkitSafeProperty $md 'PrimaryUserUpn' '') -ieq $Evidence.Context.ExpectedUserUPN) { 'Pass' } else { 'Fail' }) '' }
        else { & $add 'Primary user correct' 'NotVerified' 'No -ExpectedUserUPN given' }
    } else {
        foreach ($n in @('Matching Intune cloud record', 'Identity matches Entra device and serial', 'Intune last check-in updates', 'Corporate ownership', 'Primary user correct')) { & $add $n 'NotVerified' 'Needs Graph mode results (-GraphResultPath)' }
    }
    & $add 'Company Portal recognizes the managed device' 'ManualCheck' 'Open Company Portal as the user: the device should not ask to be set up for corporate use'
    $compliance = 'NotVerified'
    if ($null -ne $md) { $compliance = [string](Get-ToolkitSafeProperty $md 'ComplianceState' '') }
    $list = @($c.ToArray())
    $localFail = @($list | Where-Object { $_.State -eq 'Fail' -and @('Microsoft Entra join healthy', 'DeviceAuthStatus SUCCESS', 'Valid MDM certificate with accessible private key', 'Local enrollment records consistent', 'Intended user authentication') -contains $_.Criterion })
    $anyFail = @($list | Where-Object { $_.State -eq 'Fail' })
    $verdict = 'NOT RECOVERED'
    if ($localFail.Count -eq 0) {
        if ($cloudOk -and $anyFail.Count -eq 0 -and @($list | Where-Object { $_.State -eq 'NotVerified' -and $_.Criterion -ne 'Primary user correct' }).Count -eq 0) { $verdict = 'FULL RECOVERY VERIFIED' }
        elseif (-not $cloudOk) { $verdict = 'LOCAL RECOVERY - CLOUD VERIFICATION REQUIRED' }
        else { $verdict = 'LOCAL RECOVERY - CLOUD RECORD NOT YET CORRECT' }
    }
    return [PSCustomObject]@{ Verdict = $verdict; Criteria = $list; Compliance = $compliance; ComplianceNote = 'Compliance is reported on its own because evaluation can take longer than enrollment.' }
}

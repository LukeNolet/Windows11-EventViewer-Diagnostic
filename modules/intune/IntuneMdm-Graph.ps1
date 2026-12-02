# ============================================================================
# Component : IntuneMdm-Graph
# Version   : 1.2.1
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Phase M extended inventory note and Phase L optional Microsoft Graph check (admin workstation).
#             Embedded unchanged into the launcher by tools/sync-components.mjs.
# ============================================================================
# ===========================================================================
# Phase M - Extended management inventory (read-only)
# Everything else Windows keeps about how the PC is joined and managed:
# edition, Entra / hybrid join registry, device registration tasks, MDM
# policy state, Intune Management Extension apps and scripts, MSI LOB apps,
# co-management, the MDM WMI bridge, Defender and firewall, Group Policy
# health and the user's work accounts. Each step is run through
# Invoke-ImdStep, which skips or degrades it when the session lacks rights.
# ===========================================================================

# ===========================================================================
# Phase L - Optional Microsoft Graph check (run on an ADMIN WORKSTATION)
# Read-only delegated scopes, Process-scoped sign-in, nothing stored on disk
# except the results (no tokens, no secrets). Never run on the affected PC
# unless that PC is also the administrator's workstation.
# ===========================================================================
$script:ImdGraphScopes = @('DeviceManagementManagedDevices.Read.All', 'DeviceManagementServiceConfig.Read.All', 'Device.Read.All', 'LicenseAssignment.Read.All')

function Test-ImdIncompleteManagedDevice {
    param($Device)
    $os = [string](Get-ToolkitSafeProperty $Device 'osVersion' '')
    $sync = Get-ToolkitSafeProperty $Device 'lastSyncDateTime' $null
    $noSync = ($null -eq $sync -or [string]$sync -eq '' -or [string]$sync -like '0001-01-01*')
    return (($os -eq '' -or $os -eq '0.0.0.0') -or $noSync)
}

# Correlation is by hardware serial and by Entra device ID. Display names are
# never treated as identity, and the five identifiers (Intune managed device
# ID, Entra device ID, Entra object ID, enrollment GUID, Autopilot ID) are
# kept separate.
function Resolve-ImdGraphCorrelation {
    param([AllowEmptyCollection()]$ManagedDevices, [AllowEmptyCollection()]$EntraDevices, [AllowEmptyCollection()]$AutopilotIdentities, [string]$SerialNumber = '', [string]$EntraDeviceId = '')
    $bySerial = @()
    if ($SerialNumber) { $bySerial = @($ManagedDevices | Where-Object { [string](Get-ToolkitSafeProperty $_ 'serialNumber' '') -eq $SerialNumber }) }
    $byDeviceId = @()
    if ($EntraDeviceId) { $byDeviceId = @($ManagedDevices | Where-Object { [string](Get-ToolkitSafeProperty $_ 'azureADDeviceId' '') -eq $EntraDeviceId }) }
    $candidates = @(@($bySerial) + @($byDeviceId) | Sort-Object { [string](Get-ToolkitSafeProperty $_ 'id' '') } -Unique)
    $complete = @($candidates | Where-Object { -not (Test-ImdIncompleteManagedDevice $_) })
    $incomplete = @($candidates | Where-Object { Test-ImdIncompleteManagedDevice $_ })
    $matched = $null
    $both = @($complete | Where-Object { $EntraDeviceId -and [string](Get-ToolkitSafeProperty $_ 'azureADDeviceId' '') -eq $EntraDeviceId })
    if ($both.Count -ge 1) { $matched = @($both | Sort-Object { [string](Get-ToolkitSafeProperty $_ 'lastSyncDateTime' '') } -Descending)[0] }
    elseif ($complete.Count -eq 1) { $matched = $complete[0] }
    $ap = @()
    if ($SerialNumber) { $ap = @($AutopilotIdentities | Where-Object { [string](Get-ToolkitSafeProperty $_ 'serialNumber' '') -eq $SerialNumber }) }
    $entra = @()
    if ($EntraDeviceId) { $entra = @($EntraDevices | Where-Object { [string](Get-ToolkitSafeProperty $_ 'deviceId' '') -eq $EntraDeviceId }) }
    $identityMatch = $null
    if ($null -ne $matched) {
        $identityMatch = ((-not $EntraDeviceId -or [string](Get-ToolkitSafeProperty $matched 'azureADDeviceId' '') -eq $EntraDeviceId) -and (-not $SerialNumber -or [string](Get-ToolkitSafeProperty $matched 'serialNumber' '') -eq $SerialNumber))
    }
    return [PSCustomObject]@{
        CandidateCount = $candidates.Count; CompleteCount = $complete.Count; IncompleteCount = $incomplete.Count
        DuplicateRecords = ($candidates.Count -gt 1); MatchedManagedDevice = $matched; IdentityMatches = $identityMatch
        IncompleteRecords = $incomplete; AutopilotIdentities = $ap; EntraDevices = $entra
    }
}

function Get-ImdGraphChecklist {
    return @(
        'MDM user scope: Intune admin center > Devices > Enrollment > Windows > Automatic Enrollment: MDM user scope is All, or Some with the user''s group (MAM user scope must not override it).',
        'Enrollment restrictions: Windows (MDM) is allowed for the user''s assignment, and the device limit is not reached.',
        'Entra ID > Devices > Device settings: users may join devices, and the maximum devices per user is not exceeded.',
        'The user has an Intune license (assigned and provisioned).',
        'Autopilot: the device''s Autopilot record has the intended deployment profile assigned (Devices > Enrollment > Windows Autopilot > Devices).',
        'Stale records: incomplete Intune records for this serial number are understood before anything is deleted (deletion is never done by this tool).'
    )
}

function Invoke-ImdGraphMode {
    param([string]$TenantId, [string]$SerialNumber, [string]$EntraDeviceId, [string]$UserUpn, [string]$EndpointFindingsPath, [string]$OutputDir)
    $result = [ordered]@{
        Mode = 'Graph'; CollectedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss zzz'); GraphAvailable = $false; TenantVerified = $false
        ConnectedTenantId = ''; SerialNumber = $SerialNumber; EntraDeviceId = $EntraDeviceId; UserUpn = $UserUpn
        Correlation = $null; ManagedDevice = $null; EntraDevice = $null; AutopilotIdentity = $null; License = $null
        IncompleteRecords = @(); EnrollmentRestrictions = @(); PermissionProblems = @(); Errors = @(); Checklist = @(Get-ImdGraphChecklist); Verdict = ''
    }
    $errs = New-Object System.Collections.Generic.List[string]
    $perm = New-Object System.Collections.Generic.List[string]
    if ($EndpointFindingsPath -and (Test-Path -LiteralPath $EndpointFindingsPath)) {
        try {
            $ef = Get-Content -LiteralPath $EndpointFindingsPath -Raw | ConvertFrom-Json
            if (-not $SerialNumber) { $SerialNumber = [string]$ef.Evidence.SerialNumber; $result.SerialNumber = $SerialNumber }
            if (-not $EntraDeviceId) { $EntraDeviceId = [string]$ef.Evidence.Join.DeviceId; $result.EntraDeviceId = $EntraDeviceId }
            if (-not $UserUpn) { $UserUpn = [string]$ef.Evidence.Context.ExpectedUserUPN; $result.UserUpn = $UserUpn }
            if (-not $TenantId) { $TenantId = [string]$ef.Evidence.Join.TenantId }
        } catch { $errs.Add('Endpoint Findings.json could not be read: ' + $_.Exception.Message) }
    }
    if ([string]::IsNullOrEmpty($TenantId)) {
        $errs.Add('-ExpectedTenantId is required in Graph mode, so the connected tenant can be verified before any query.')
        $result.Errors = @($errs.ToArray()); $result.Verdict = 'GRAPH NOT RUN - TENANT NOT SPECIFIED'
        return [PSCustomObject]$result
    }
    if ($null -eq (Get-Module -ListAvailable -Name 'Microsoft.Graph.Authentication')) {
        $errs.Add('The Microsoft.Graph.Authentication module is not installed on this workstation (Install-Module Microsoft.Graph.Authentication -Scope CurrentUser). Use the checklist instead.')
        $result.Errors = @($errs.ToArray()); $result.Verdict = 'GRAPH UNAVAILABLE - USE THE ADMINISTRATOR CHECKLIST'
        return [PSCustomObject]$result
    }
    try {
        Import-Module Microsoft.Graph.Authentication -ErrorAction Stop
        Connect-MgGraph -TenantId $TenantId -Scopes $script:ImdGraphScopes -ContextScope Process -NoWelcome -ErrorAction Stop
        $ctx = Get-MgContext
        $result.ConnectedTenantId = [string]$ctx.TenantId
        $result.GraphAvailable = $true
    } catch {
        $errs.Add('Connect-MgGraph failed: ' + $_.Exception.Message)
        $result.Errors = @($errs.ToArray()); $result.Verdict = 'GRAPH UNAVAILABLE - USE THE ADMINISTRATOR CHECKLIST'
        return [PSCustomObject]$result
    }
    try {
        if ($result.ConnectedTenantId -ne $TenantId) {
            $errs.Add('Connected tenant ' + $result.ConnectedTenantId + ' does not match the expected tenant. No queries were made.')
            $result.Verdict = 'GRAPH STOPPED - WRONG TENANT'
        } else {
        $result.TenantVerified = $true
        $md = Invoke-ToolkitGraphGet -Uri 'https://graph.microsoft.com/v1.0/deviceManagement/managedDevices'
        if (-not $md.Ok) { if ($md.Status -eq 403) { $perm.Add('managedDevices: 403 (needs DeviceManagementManagedDevices.Read.All)') } else { $errs.Add('managedDevices: ' + $md.Error) } }
        $apr = Invoke-ToolkitGraphGet -Uri 'https://graph.microsoft.com/v1.0/deviceManagement/windowsAutopilotDeviceIdentities'
        if (-not $apr.Ok) { if ($apr.Status -eq 403) { $perm.Add('windowsAutopilotDeviceIdentities: 403 (needs DeviceManagementServiceConfig.Read.All)') } else { $errs.Add('windowsAutopilotDeviceIdentities: ' + $apr.Error) } }
        $ed = $null
        if ($EntraDeviceId) {
            $ed = Invoke-ToolkitGraphGet -Uri ("https://graph.microsoft.com/v1.0/devices?`$filter=deviceId eq '" + $EntraDeviceId + "'")
            if (-not $ed.Ok) { if ($ed.Status -eq 403) { $perm.Add('devices: 403 (needs Device.Read.All and a directory reader role)') } else { $errs.Add('devices: ' + $ed.Error) } }
        }
        $corr = Resolve-ImdGraphCorrelation -ManagedDevices $md.Items -EntraDevices $(if ($null -ne $ed) { $ed.Items } else { @() }) -AutopilotIdentities $apr.Items -SerialNumber $SerialNumber -EntraDeviceId $EntraDeviceId
        $result.Correlation = [PSCustomObject]@{ CandidateCount = $corr.CandidateCount; CompleteCount = $corr.CompleteCount; IncompleteCount = $corr.IncompleteCount; DuplicateRecords = $corr.DuplicateRecords; IdentityMatches = $corr.IdentityMatches }
        if ($null -ne $corr.MatchedManagedDevice) {
            $m = $corr.MatchedManagedDevice
            $result.ManagedDevice = [PSCustomObject]@{
                IntuneManagedDeviceId = [string](Get-ToolkitSafeProperty $m 'id' ''); EntraDeviceId = [string](Get-ToolkitSafeProperty $m 'azureADDeviceId' '')
                DeviceName = [string](Get-ToolkitSafeProperty $m 'deviceName' ''); SerialNumber = [string](Get-ToolkitSafeProperty $m 'serialNumber' '')
                Ownership = [string](Get-ToolkitSafeProperty $m 'managedDeviceOwnerType' ''); ComplianceState = [string](Get-ToolkitSafeProperty $m 'complianceState' '')
                ManagementAgent = [string](Get-ToolkitSafeProperty $m 'managementAgent' ''); EnrolledDateTime = [string](Get-ToolkitSafeProperty $m 'enrolledDateTime' '')
                LastSyncDateTime = [string](Get-ToolkitSafeProperty $m 'lastSyncDateTime' ''); OsVersion = [string](Get-ToolkitSafeProperty $m 'osVersion' '')
                PrimaryUserUpn = [string](Get-ToolkitSafeProperty $m 'userPrincipalName' ''); EnrollmentType = [string](Get-ToolkitSafeProperty $m 'deviceEnrollmentType' '')
            }
        }
        $result.IncompleteRecords = @($corr.IncompleteRecords | ForEach-Object { [PSCustomObject]@{ IntuneManagedDeviceId = [string](Get-ToolkitSafeProperty $_ 'id' ''); OsVersion = [string](Get-ToolkitSafeProperty $_ 'osVersion' ''); LastSyncDateTime = [string](Get-ToolkitSafeProperty $_ 'lastSyncDateTime' ''); EnrolledDateTime = [string](Get-ToolkitSafeProperty $_ 'enrolledDateTime' '') } })
        if (@($corr.EntraDevices).Count -gt 0) {
            $e = @($corr.EntraDevices)[0]
            $result.EntraDevice = [PSCustomObject]@{
                EntraObjectId = [string](Get-ToolkitSafeProperty $e 'id' ''); EntraDeviceId = [string](Get-ToolkitSafeProperty $e 'deviceId' '')
                AccountEnabled = Get-ToolkitSafeProperty $e 'accountEnabled' $null; TrustType = [string](Get-ToolkitSafeProperty $e 'trustType' '')
                IsManaged = Get-ToolkitSafeProperty $e 'isManaged' $null; IsCompliant = Get-ToolkitSafeProperty $e 'isCompliant' $null
                ApproximateLastSignIn = [string](Get-ToolkitSafeProperty $e 'approximateLastSignInDateTime' ''); OperatingSystemVersion = [string](Get-ToolkitSafeProperty $e 'operatingSystemVersion' '')
                Ownership = [string](Get-ToolkitSafeProperty $e 'deviceOwnership' '')
            }
        }
        if (@($corr.AutopilotIdentities).Count -gt 0) {
            $a = @($corr.AutopilotIdentities)[0]
            $result.AutopilotIdentity = [PSCustomObject]@{
                AutopilotId = [string](Get-ToolkitSafeProperty $a 'id' ''); SerialNumber = [string](Get-ToolkitSafeProperty $a 'serialNumber' '')
                EnrollmentState = [string](Get-ToolkitSafeProperty $a 'enrollmentState' ''); GroupTag = [string](Get-ToolkitSafeProperty $a 'groupTag' '')
                LastContacted = [string](Get-ToolkitSafeProperty $a 'lastContactedDateTime' ''); ManagedDeviceId = [string](Get-ToolkitSafeProperty $a 'managedDeviceId' '')
                EntraDeviceIdOnRecord = [string](Get-ToolkitSafeProperty $a 'azureActiveDirectoryDeviceId' ''); RecordCount = @($corr.AutopilotIdentities).Count
            }
        }
        if ($UserUpn) {
            $lic = Invoke-ToolkitGraphGet -Uri ('https://graph.microsoft.com/v1.0/users/' + [uri]::EscapeDataString($UserUpn) + '/licenseDetails')
            if ($lic.Ok) {
                $plans = @($lic.Items | ForEach-Object { @(Get-ToolkitSafeProperty $_ 'servicePlans' @()) } | Where-Object { [string](Get-ToolkitSafeProperty $_ 'servicePlanName' '') -match '(?i)INTUNE' })
                $active = @($plans | Where-Object { [string](Get-ToolkitSafeProperty $_ 'provisioningStatus' '') -eq 'Success' })
                $result.License = [PSCustomObject]@{ Skus = @($lic.Items | ForEach-Object { [string](Get-ToolkitSafeProperty $_ 'skuPartNumber' '') }); IntunePlans = @($plans | ForEach-Object { [string](Get-ToolkitSafeProperty $_ 'servicePlanName' '') + '=' + [string](Get-ToolkitSafeProperty $_ 'provisioningStatus' '') }); IntuneLicensed = ($active.Count -gt 0); Note = 'Intune service plans are found by name (servicePlanName contains INTUNE).' }
            } elseif ($lic.Status -eq 403) { $perm.Add('licenseDetails: 403 (needs LicenseAssignment.Read.All and a supported role)') } else { $errs.Add('licenseDetails: ' + $lic.Error) }
        }
        $cfg = Invoke-ToolkitGraphGet -Uri 'https://graph.microsoft.com/v1.0/deviceManagement/deviceEnrollmentConfigurations'
        if ($cfg.Ok) {
            $result.EnrollmentRestrictions = @($cfg.Items | ForEach-Object {
                $t = [string](Get-ToolkitSafeProperty $_ '@odata.type' '')
                $win = Get-ToolkitSafeProperty $_ 'windowsRestriction' $null
                [PSCustomObject]@{ Type = $t; DisplayName = [string](Get-ToolkitSafeProperty $_ 'displayName' ''); Priority = Get-ToolkitSafeProperty $_ 'priority' $null
                    Limit = Get-ToolkitSafeProperty $_ 'limit' $null
                    WindowsPlatformBlocked = $(if ($null -ne $win) { Get-ToolkitSafeProperty $win 'platformBlocked' $null } else { $null })
                    WindowsPersonalBlocked = $(if ($null -ne $win) { Get-ToolkitSafeProperty $win 'personalDeviceEnrollmentBlocked' $null } else { $null }) }
            })
        } elseif ($cfg.Status -eq 403) { $perm.Add('deviceEnrollmentConfigurations: 403 (needs DeviceManagementServiceConfig.Read.All)') } else { $errs.Add('deviceEnrollmentConfigurations: ' + $cfg.Error) }

        if ($null -ne $result.ManagedDevice -and $corr.IdentityMatches -eq $true) { $result.Verdict = 'CLOUD RECORD FOUND' }
        elseif ($corr.CandidateCount -gt 0) { $result.Verdict = 'CLOUD RECORDS INCOMPLETE OR AMBIGUOUS' }
        else { $result.Verdict = 'NO MATCHING CLOUD RECORD' }
        }
    } finally {
        try { Disconnect-MgGraph -ErrorAction SilentlyContinue | Out-Null } catch {}
        $result.PermissionProblems = @($perm.ToArray()); $result.Errors = @($errs.ToArray())
    }
    return [PSCustomObject]$result
}

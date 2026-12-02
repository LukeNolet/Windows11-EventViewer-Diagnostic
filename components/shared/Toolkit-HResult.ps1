# ============================================================================
# Component : Toolkit-HResult
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: nothing
# Purpose   : Convert, find and name Windows error codes.
#               ConvertTo-ToolkitHResult    - signed / unsigned decimal or hex -> 0xXXXXXXXX
#               Get-ToolkitHResultsFromText - every 0x........ code in a text, once each
#               Get-ToolkitHResultInfo      - Name, Meaning, Area, Documented
#               Format-ToolkitHResultList   - "0x80180024 MENROLL_E_PROV_SSLCERTNOTFOUND; ..."
#             The table holds only Microsoft-documented codes: MDM registration
#             (MENROLL_E_*), device registration (DSREG_*), common Win32 codes and
#             NTSTATUS 0xC0000005. Registry and event data store HRESULTs as signed
#             (-2145910748) or unsigned (2149056548) decimals; both are 0x80180024.
# Source    : Windows11-Intune-MDM-Diagnostic 1.0.0, renamed with the Toolkit-
#             prefix. Written there first, moved here so later tools reuse it.
# ============================================================================
Set-StrictMode -Version 2.0

$script:ToolkitHResultTable = @{
    '0x80180001' = @('MENROLL_E_DEVICE_MESSAGE_FORMAT_ERROR', 'Invalid schema or message format from the enrollment server.', 'Network')
    '0x80180002' = @('MENROLL_E_DEVICE_AUTHENTICATION_ERROR', 'The enrollment server failed to authenticate the user.', 'Authentication')
    '0x80180003' = @('MENROLL_E_DEVICE_AUTHORIZATION_ERROR', 'The user is not authorized to enroll.', 'Scope')
    '0x80180004' = @('MENROLL_E_DEVICE_CERTIFCATEREQUEST_ERROR', 'Certificate request error (template permission or certification authority unreachable).', 'Certificate')
    '0x80180005' = @('MENROLL_E_DEVICE_CONFIGMGRSERVER_ERROR', 'Management server failure.', 'Service')
    '0x80180006' = @('MENROLL_E_DEVICE_INTERNALSERVICE_ERROR', 'Unhandled exception on the enrollment server.', 'Service')
    '0x80180007' = @('MENROLL_E_DEVICE_INVALIDSECURITY_ERROR', 'Unhandled exception on the enrollment server.', 'Service')
    '0x80180008' = @('MENROLL_E_DEVICE_UNKNOWN_ERROR', 'Unknown enrollment server error.', 'Service')
    '0x80180009' = @('MENROLL_E_ENROLLMENT_IN_PROGRESS', 'Another enrollment operation is in progress.', 'LocalState')
    '0x8018000A' = @('MENROLL_E_DEVICE_ALREADY_ENROLLED', 'The device is already enrolled.', 'LocalState')
    '0x8018000B' = @('MENROLL_E_DEVICE_NOT_ENROLLED', 'The device is not enrolled.', 'LocalState')
    '0x8018000D' = @('MENROLL_E_DISCOVERY_SEC_CERT_DATE_INVALID', 'Security certificate date was invalid during discovery.', 'Certificate')
    '0x8018000E' = @('MENROLL_E_PASSWORD_NEEDED', 'A password was needed but not supplied.', 'Authentication')
    '0x8018000F' = @('MENROLL_E_WAB_ERROR', 'Error during web authentication broker enrollment.', 'Authentication')
    '0x80180010' = @('MENROLL_E_CONNECTIVITY', 'Network error (DNS or timeout).', 'Network')
    '0x80180012' = @('MENROLL_E_INVALIDSSLCERT', 'The server TLS certificate was not valid.', 'Network')
    '0x80180013' = @('MENROLL_E_DEVICECAPREACHED', 'The user has enrolled too many devices.', 'Scope')
    '0x80180014' = @('MENROLL_E_DEVICENOTSUPPORTED', 'Platform or version not supported (Windows MDM enrollment may be blocked by enrollment restrictions).', 'Scope')
    '0x80180015' = @('MENROLL_E_NOTSUPPORTED', 'MDM is not supported for this device.', 'Scope')
    '0x80180016' = @('MENROLL_E_NOTELIGIBLETORENEW', 'Renewal rejected by the server; check the device time.', 'Certificate')
    '0x80180017' = @('MENROLL_E_INMAINTENANCE', 'The account is in maintenance; retry later.', 'Service')
    '0x80180018' = @('MENROLL_E_USERLICENSE', 'The user license is in a bad state and blocks enrollment.', 'Licensing')
    '0x80180019' = @('MENROLL_E_ENROLLMENTDATAINVALID', 'The server rejected the enrollment data.', 'Service')
    '0x8018001A' = @('MENROLL_E_INSECUREREDIRECT', 'The server asked for HTTP instead of HTTPS.', 'Network')
    '0x8018001B' = @('MENROLL_E_PLATFORM_WRONG_STATE', 'Invalid operation for the current state (for example, enrolling twice).', 'LocalState')
    '0x8018001C' = @('MENROLL_E_PLATFORM_LICENSE_ERROR', 'This Windows edition does not support this enrollment type.', 'Scope')
    '0x8018001D' = @('MENROLL_E_PLATFORM_UNKNOWN_ERROR', 'Unknown error on the client.', 'LocalState')
    '0x8018001E' = @('MENROLL_E_PROV_CSP_CERTSTORE', 'Provisioning failed in the certificate store CSP.', 'Certificate')
    '0x8018001F' = @('MENROLL_E_PROV_CSP_W7', 'Provisioning failed in the DMAcc configuration service provider.', 'LocalState')
    '0x80180020' = @('MENROLL_E_PROV_CSP_DMCLIENT', 'Provisioning failed in the DMClient CSP.', 'LocalState')
    '0x80180021' = @('MENROLL_E_PROV_CSP_PFW', 'Provisioning failed in the PassportForWork CSP.', 'LocalState')
    '0x80180022' = @('MENROLL_E_PROV_CSP_MISC', 'Provisioning failed in another CSP (Autopilot: Windows Home edition is not supported).', 'LocalState')
    '0x80180023' = @('MENROLL_E_PROV_UNKNOWN', 'Provisioning failed; the CSP is not indicated.', 'LocalState')
    '0x80180024' = @('MENROLL_E_PROV_SSLCERTNOTFOUND', 'Provisioning failed: the public certificate was not found when binding the certificate and private key (possibly the wrong store).', 'Certificate')
    '0x80180025' = @('MENROLL_E_PROV_CSP_APPMGMT', 'Provisioning failed in the EnterpriseAppManagement CSP.', 'LocalState')
    '0x80180026' = @('MENROLL_E_DEVICE_MANAGEMENT_BLOCKED', 'MDM enrollment is blocked (for example by the Disable MDM Enrollment policy, or the classic Intune PC agent).', 'Scope')
    '0x80180027' = @('MENROLL_E_CERTPOLICY_PRIVATEKEYCREATION_FAILED', 'Failed to create the private key.', 'PrivateKey')
    '0x80180028' = @('MENROLL_E_CERTAUTH_FAILED_TO_FIND_CERT', 'Certificate authentication was requested but no certificate was found.', 'Certificate')
    '0x80180029' = @('MENROLL_E_EMPTY_MESSAGE', 'The server returned HTTP 200 with an empty message.', 'Service')
    '0x8018002B' = @('Auto MDM Enroll failure (documented in event 76)', 'UPN with an unverified or non-routable domain (such as .local), or MDM user scope set to None.', 'Scope')
    '0x80180030' = @('MENROLL_E_USER_CANCELED', 'The user canceled the operation.', 'LocalState')
    '0x80180031' = @('MENROLL_E_MDM_NOT_CONFIGURED', 'MDM is not configured.', 'Scope')
    '0x801C0003' = @('DSREG_E_DEVICE_AUTHORIZATION_ERROR', 'This user is not authorized to enroll or register.', 'Scope')
    '0x801C000E' = @('DSREG_E_DEVICE_REGISTRATION_QUOTA_EXCCEEDED', 'Too many devices are registered for this user.', 'Scope')
    '0x801C000F' = @('DSREG_E_DEVICE_REQUIRES_REBOOT', 'A restart is required to complete device registration.', 'Entra')
    '0x801C001D' = @('DSREG_AUTOJOIN_ADCONFIG_READ_FAILED', 'The service connection point could not be read (hybrid join).', 'Entra')
    '0x801C03F2' = @('DSREG_E_DIRECTORY_FAILURE', 'Device object not found yet (hybrid sync join waits for Entra Connect sync).', 'Entra')
    '0x80070002' = @('ERROR_FILE_NOT_FOUND', 'The system cannot find the file specified.', 'LocalState')
    '0x80070003' = @('ERROR_PATH_NOT_FOUND', 'The system cannot find the path specified.', 'LocalState')
    '0x80070005' = @('ERROR_ACCESS_DENIED', 'Access is denied.', 'LocalState')
    '0xC0000005' = @('STATUS_ACCESS_VIOLATION', 'The process referenced memory it could not access (access violation).', 'Service')
}

# --- HRESULT handling ---------------------------------------------------------
# Registry and event data store HRESULTs as signed 32-bit decimals
# (-2145910748) or unsigned (2149056548). Both mean 0x80180024.
function ConvertTo-ToolkitHResult {
    param([Parameter(Mandatory = $false)]$Value)
    if ($null -eq $Value) { return '' }
    $s = ([string]$Value).Trim()
    if ($s -eq '') { return '' }
    if ($s -match '^(?i)0x([0-9a-f]{1,8})$') {
        return ('0x' + $Matches[1].PadLeft(8, '0').ToUpperInvariant())
    }
    $n = [long]0
    if ([long]::TryParse($s, [ref]$n)) {
        if ($n -lt 0) { $n = $n + 4294967296 }
        if ($n -lt 0 -or $n -gt 4294967295) { return '' }
        return ('0x' + $n.ToString('X8'))
    }
    return ''
}

function Get-ToolkitHResultInfo {
    param([Parameter(Mandatory = $false)][string]$HResult)
    $h = ConvertTo-ToolkitHResult -Value $HResult
    if ($h -eq '') { return $null }
    if ($script:ToolkitHResultTable.ContainsKey($h)) {
        $e = $script:ToolkitHResultTable[$h]
        return [PSCustomObject]@{ HResult = $h; Name = $e[0]; Meaning = $e[1]; Area = $e[2]; Documented = $true }
    }
    return [PSCustomObject]@{ HResult = $h; Name = 'unknown'; Meaning = 'Not in the documented table; search Microsoft Learn for this exact code.'; Area = 'Unknown'; Documented = $false }
}

function Get-ToolkitHResultsFromText {
    param([AllowEmptyString()][string]$Text)
    $set = New-Object System.Collections.Generic.List[string]
    if ([string]::IsNullOrEmpty($Text)) { return @() }
    foreach ($m in [regex]::Matches($Text, '(?i)\b0x[0-9a-f]{8}\b')) {
        $h = ConvertTo-ToolkitHResult -Value $m.Value
        if ($h -ne '' -and -not $set.Contains($h)) { $set.Add($h) }
    }
    return @($set.ToArray())
}

function Format-ToolkitHResultList {
    param([string[]]$HResults)
    $parts = New-Object System.Collections.Generic.List[string]
    foreach ($h in @($HResults)) {
        if ([string]::IsNullOrEmpty($h)) { continue }
        $i = Get-ToolkitHResultInfo -HResult $h
        if ($null -eq $i) { continue }
        $parts.Add($i.HResult + ' ' + $i.Name)
    }
    return ($parts.ToArray() -join '; ')
}

# ============================================================================
# Component : IntuneMdm-Evidence
# Version   : 1.2.1
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Evidence model, HRESULT sets and the classification engine.
#             Embedded unchanged into the launcher by tools/sync-components.mjs.
# ============================================================================
# ===========================================================================
# Evidence model. Every collector feeds one normalized object, so the
# classification engine is a pure function that the tests can drive with
# mock evidence.
# ===========================================================================
function New-ImdEvidenceTemplate {
    return [PSCustomObject]@{
        DeviceType = 'Intune'; DetectedDeviceType = 'Intune'; DeviceProfile = 'EntraJoined'; SerialNumber = ''; ExpectedSerialNumber = ''; ExpectedTenantId = ''
        Context = [PSCustomObject]@{ IsSystem = $false; IsAdmin = $true; ContextKind = 'ElevatedUser'; IsIntendedUser = $null; ExpectedUserUPN = ''; CurrentUpn = '' }
        Join = [PSCustomObject]@{ Collected = $true; JoinType = 'EntraJoined'; AzureAdJoined = 'YES'; DomainJoined = 'NO'; DeviceAuthStatus = 'SUCCESS'; TenantId = ''; DeviceId = ''
            MdmUrl = 'https://enrollment.manage.microsoft.com/enrollmentserver/discovery.svc'; AzureAdPrt = ''; UserFieldsValid = $false; KeySignTest = ''; TpmProtected = '' }
        Enrollments = @(); OmadmAccountCount = 0; Tasks = @(); CertificateFindings = @(); Services = @()
        ServiceCrash = [PSCustomObject]@{ Service = 'DmEnrollmentSvc'; Count = 0; Status = 'NONE'; LastSeen = ''; Modules = @(); ExceptionCodes = @() }
        EventSignatures = @()
        Autopilot = [PSCustomObject]@{ ProfilePresent = $false; ForcedEnrollment = ''; EspAppErrors = 0; EspDevicePreparationError = $false }
        Network = [PSCustomObject]@{ Tested = $false; AllRequiredOk = $true; Failures = @(); PossibleTlsInspection = $false }
        Components = [PSCustomObject]@{ DismCheckHealth = 'NotRun'; SfcVerify = 'NotRun'; BadSignatures = @() }
        CompanyPortal = [PSCustomObject]@{ Collected = $false; Installed = $null; InstalledForIntendedUser = $null; CurrentErrors = 0 }
        Domain = [PSCustomObject]@{ Applicable = $false; DcReachable = $null; SecureChannel = 'Unknown'; TimeOffsetSeconds = $null; MdmPolicyFromGp = 'Unknown'; HybridJoin = 'NotApplicable'; DcLocatorDns = 'NotTested'; BlockedDcPorts = @(); SysvolReachable = $null }
        PendingReboot = $false
        Extended = [PSCustomObject]@{ Collected = $false; EditionId = ''; IsHome = $false; MdmDisabledByPolicy = $false; ImeWin32Failures = 0; ImeScriptFailures = 0; MsiLobFailures = 0; GpErrors = 0 }
        Coverage = [PSCustomObject]@{ Complete = $true; NotCollected = @(); HowToGetFull = @() }
        Cloud = $null
    }
}

function New-ImdEnrollmentRecord {
    param([string]$Id = '00000000-0000-0000-0000-000000000001', [bool]$Intune = $true, [string]$Thumbprint = '', [bool]$HasOmadm = $true)
    return [PSCustomObject]@{
        EnrollmentId = $Id; KeyPath = ''; IsIntuneCandidate = $Intune; EnrollmentState = ''; EnrollmentType = ''; ProviderID = $(if ($Intune) { 'MS DM Server' } else { '' })
        UPN = ''; EntDMID = ''; TenantId = ''; DMPCertThumbPrint = $Thumbprint; DiscoveryServiceFullURL = ''; LifecycleNotificationStatus = ''
        LifecycleNotificationHResult = ''; LifecycleNotificationLastFailure = ''; ValueCount = 5; HasOmadmAccount = $HasOmadm; OmadmAccountKey = ''
        HasPolicyProvider = $true; TaskCount = 0; CertFound = $false; CertStore = ''; CertHasPrivateKey = $null; CertKeyAccessible = $null; CertExpired = $null; CertChainOk = $null
    }
}

function Get-ImdHResultSets {
    param([Parameter(Mandatory = $true)]$Evidence)
    $current = New-Object System.Collections.Generic.List[string]
    $historical = New-Object System.Collections.Generic.List[string]
    foreach ($s in @($Evidence.EventSignatures)) {
        foreach ($h in @($s.HResults)) {
            if ([string]::IsNullOrEmpty($h)) { continue }
            if (Test-ToolkitCurrentStatus $s.Status) { if (-not $current.Contains($h)) { $current.Add($h) } }
            elseif (-not $historical.Contains($h)) { $historical.Add($h) }
        }
    }
    # Registry lifecycle results describe the present state, so they count as current.
    foreach ($e in @($Evidence.Enrollments)) {
        foreach ($h in @($e.LifecycleNotificationHResult, $e.LifecycleNotificationLastFailure)) {
            if ($h -and $h -ne '0x00000000' -and -not $current.Contains($h)) { $current.Add($h) }
        }
    }
    $hist = @($historical.ToArray() | Where-Object { -not $current.Contains($_) })
    return [PSCustomObject]@{ Current = @($current.ToArray()); Historical = $hist }
}

function Test-ImdEnrollmentHealthy {
    param($Enrollment)
    return ($Enrollment.IsIntuneCandidate -and $Enrollment.CertFound -and $Enrollment.CertHasPrivateKey -eq $true -and
        $Enrollment.CertKeyAccessible -ne $false -and $Enrollment.CertExpired -ne $true -and $Enrollment.HasOmadmAccount)
}

function New-ImdClassification {
    param([string]$Category, [ValidateSet('High', 'Medium', 'Low')][string]$Confidence, [string[]]$Supporting = @(), [string[]]$Contradictory = @(),
        [string]$NextAction, [ValidateSet('Low', 'Medium', 'High')][string]$Risk = 'Low', [string]$AutoRemediation = 'Not supported', [bool]$IsFailure = $true)
    return [PSCustomObject]@{
        Category = $Category; Confidence = $Confidence; Supporting = @($Supporting | Where-Object { $_ }); Contradictory = @($Contradictory | Where-Object { $_ })
        NextAction = $NextAction; Risk = $Risk; AutomaticRemediation = $AutoRemediation; IsFailure = $IsFailure
    }
}

function Get-ImdSignature {
    param($Evidence, [string]$ProviderLike, [int]$Id)
    return @($Evidence.EventSignatures | Where-Object { $_.Provider -like $ProviderLike -and $_.Id -eq $Id })
}

function Get-ImdClassification {
    param([Parameter(Mandatory = $true)]$Evidence)
    $out = New-Object System.Collections.Generic.List[object]
    $hr = Get-ImdHResultSets -Evidence $Evidence
    $cur = $hr.Current; $hist = $hr.Historical
    $intune = @($Evidence.Enrollments | Where-Object { $_.IsIntuneCandidate })
    $healthy = @($intune | Where-Object { Test-ImdEnrollmentHealthy $_ })
    $ctxSystem = [bool]$Evidence.Context.IsSystem
    $j = $Evidence.Join
    $ev76 = @(Get-ImdSignature $Evidence '*DeviceManagement-Enterprise-Diagnostics-Provider*' 76)
    $ev75 = @(Get-ImdSignature $Evidence '*DeviceManagement-Enterprise-Diagnostics-Provider*' 75)
    $ev76Current = @($ev76 | Where-Object { Test-ToolkitCurrentStatus $_.Status })
    $ev75Current = @($ev75 | Where-Object { Test-ToolkitCurrentStatus $_.Status })
    $histNote = ''
    if ($hist.Count -gt 0) { $histNote = 'Historical only (not current, not used for repair): ' + (Format-ToolkitHResultList $hist) }

    # --- Entra authentication -----------------------------------------------------
    if ($j.Collected) {
        $sup = New-Object System.Collections.Generic.List[string]; $con = New-Object System.Collections.Generic.List[string]
        if ($j.AzureAdJoined -eq 'YES' -and $j.DeviceAuthStatus -match '(?i)FAILED') { $sup.Add('dsregcmd DeviceAuthStatus: ' + $j.DeviceAuthStatus) }
        if ($j.UserFieldsValid -and $j.AzureAdPrt -eq 'NO') { $sup.Add('AzureAdPrt=NO in the user''s own context') }
        if ($Evidence.DeviceType -eq 'Intune' -and $j.AzureAdJoined -ne 'YES' -and $j.JoinType -ne 'Unknown') { $sup.Add('Device is not Microsoft Entra joined (JoinType=' + $j.JoinType + ') although it was selected as Intune / Entra managed') }
        if ($ctxSystem) { $con.Add('Run as SYSTEM: AzureAdPrt was not used as evidence of a user sign-in problem') }
        if ($j.DeviceAuthStatus -eq 'SUCCESS') { $con.Add('DeviceAuthStatus SUCCESS: the device object exists and is enabled') }
        if ($sup.Count -gt 0) {
            $conf = 'Medium'; if ($j.DeviceAuthStatus -match '(?i)disabled or deleted') { $conf = 'High' }
            $next = 'Check the device object in Microsoft Entra admin center (enabled, not deleted) and network access to login.microsoftonline.com. The existing join is kept; this tool never runs dsregcmd /leave.'
            if ($j.DeviceAuthStatus -match '(?i)FAILED\. ERROR') { $next = 'DeviceAuthStatus FAILED. ERROR means the test could not reach Entra ID from the SYSTEM context: check the network phase first.' }
            $out.Add((New-ImdClassification -Category 'Entra authentication failure' -Confidence $conf -Supporting $sup.ToArray() -Contradictory $con.ToArray() -NextAction $next -Risk 'High'))
        }
    }

    # --- Licensing, MDM user scope and restrictions ------------------------------
    $scopeCodes = @($cur | Where-Object { $i = Get-ToolkitHResultInfo $_; $null -ne $i -and ($i.Area -eq 'Licensing' -or $i.Area -eq 'Scope') })
    $sup = New-Object System.Collections.Generic.List[string]
    if ($scopeCodes.Count -gt 0) { $sup.Add('Current error codes: ' + (Format-ToolkitHResultList $scopeCodes)) }
    if ($j.AzureAdJoined -eq 'YES' -and [string]::IsNullOrEmpty($j.MdmUrl)) { $sup.Add('dsregcmd MdmUrl is empty: MDM is not configured for the tenant or the user is outside the MDM user scope (Microsoft Learn)') }
    if ([string](Get-ToolkitSafeProperty $Evidence.Domain 'MdmPolicyFromGp' '') -eq 'DisableMdmEnrollmentPresent') { $sup.Add('Group Policy "Disable MDM Enrollment" appears in the computer policy result') }
    if ($null -ne $Evidence.Cloud) {
        $lic = Get-ToolkitSafeProperty $Evidence.Cloud 'License' $null
        if ($null -ne $lic -and (Get-ToolkitSafeProperty $lic 'IntuneLicensed' $true) -eq $false) { $sup.Add('Graph: the user has no provisioned Intune service plan') }
        foreach ($r in @(Get-ToolkitSafeProperty $Evidence.Cloud 'EnrollmentRestrictions' @())) { if ((Get-ToolkitSafeProperty $r 'WindowsPlatformBlocked' $false) -eq $true) { $sup.Add('Graph: an enrollment restriction blocks Windows (' + (Get-ToolkitSafeProperty $r 'DisplayName' '') + ')') } }
    }
    if ($sup.Count -gt 0) {
        $conf = 'Medium'; if ($scopeCodes.Count -gt 0 -or $sup.Count -ge 2) { $conf = 'High' }
        $out.Add((New-ImdClassification -Category 'Intune licensing or enrollment scope failure' -Confidence $conf -Supporting $sup.ToArray() -Contradictory @($histNote) -NextAction 'Administrator: verify the Intune license, MDM user scope (All or the user''s group), Windows enrollment restrictions and device limits. No local change fixes this.' -Risk 'Low'))
    }

    # --- Certificates -----------------------------------------------------------------
    $certCodes = @($cur | Where-Object { $i = Get-ToolkitHResultInfo $_; $null -ne $i -and $i.Area -eq 'Certificate' })
    $certBad = @($Evidence.CertificateFindings | Where-Object { @('MissingCertificate', 'NoThumbprintRecorded', 'UnexpectedStore', 'ExpiredCertificate') -contains $_.Outcome })
    $certOk = @($Evidence.CertificateFindings | Where-Object { $_.Outcome -eq 'CertificateOk' })
    if ($certCodes.Count -gt 0 -or $certBad.Count -gt 0) {
        $sup = New-Object System.Collections.Generic.List[string]; $con = New-Object System.Collections.Generic.List[string]
        if ($certCodes.Count -gt 0) { $sup.Add('Current error codes: ' + (Format-ToolkitHResultList $certCodes)) }
        foreach ($c in $certBad) { $sup.Add($c.Outcome + ' (enrollment ' + $c.EnrollmentId + '): ' + $c.Detail) }
        foreach ($c in $certOk) { $con.Add('Enrollment ' + $c.EnrollmentId + ' has a valid certificate with a usable private key') }
        if ($histNote) { $con.Add($histNote) }
        $conf = 'Medium'; if ($certCodes.Count -gt 0 -and $certBad.Count -gt 0) { $conf = 'High' } elseif ($certOk.Count -gt 0) { $conf = 'Low' }
        $next = 'Confirm in the MDM diagnostic CAB which certificate the enrollment expects. Certificates and their associations are never deleted or re-bound by this tool; a supported re-enrollment (Stage 4) re-provisions them.'
        if ($cur -contains '0x80180024') { $next = '0x80180024 (MENROLL_E_PROV_SSLCERTNOTFOUND): the certificate could not be bound to its private key. ' + $next }
        $out.Add((New-ImdClassification -Category 'Certificate provisioning failure' -Confidence $conf -Supporting $sup.ToArray() -Contradictory $con.ToArray() -NextAction $next -Risk 'Medium' -AutoRemediation 'Partial (Stage 4 enrollment retry when eligible)'))
    }
    $keyBad = @($Evidence.CertificateFindings | Where-Object { $_.Outcome -eq 'MissingPrivateKey' -or $_.Outcome -eq 'InaccessiblePrivateKey' })
    $keyCode = @($cur | Where-Object { $_ -eq '0x80180027' })
    if ($keyBad.Count -gt 0 -or $keyCode.Count -gt 0) {
        $sup = @($keyBad | ForEach-Object { $_.Outcome + ' (enrollment ' + $_.EnrollmentId + '): ' + $_.Detail })
        if ($keyCode.Count -gt 0) { $sup += 'Current error code: ' + (Format-ToolkitHResultList $keyCode) }
        $con = @()
        $conf = 'High'
        if (-not $Evidence.Context.IsAdmin) { $conf = 'Low'; $con += 'Not elevated: a LocalMachine key can be inaccessible to a standard user even when it is healthy' }
        $out.Add((New-ImdClassification -Category 'Private key accessibility failure' -Confidence $conf -Supporting $sup -Contradictory $con -NextAction 'Do not change private key permissions. Check TPM health (Phase A) and Crypto-NCrypt events; a supported re-enrollment re-creates the key.' -Risk 'Medium'))
    }

    # --- Local enrollment consistency and orphaned entries -----------------------
    $sup = New-Object System.Collections.Generic.List[string]; $con = New-Object System.Collections.Generic.List[string]
    if ($intune.Count -gt 1) { $sup.Add($intune.Count.ToString() + ' Intune-like enrollment GUIDs under HKLM\SOFTWARE\Microsoft\Enrollments: ' + (@($intune | ForEach-Object { $_.EnrollmentId }) -join ', ')) }
    if ($intune.Count -gt 0 -and $Evidence.OmadmAccountCount -eq 0) { $sup.Add('No account subkeys under HKLM\SOFTWARE\Microsoft\Provisioning\OMADM\Accounts') }
    foreach ($e in $intune) { if (-not $e.HasOmadmAccount -and $Evidence.OmadmAccountCount -gt 0) { $sup.Add('Enrollment ' + $e.EnrollmentId + ' has no matching OMADM account') } }
    $orphanTasks = @($Evidence.Tasks | Where-Object { $_.Orphaned })
    if ($orphanTasks.Count -gt 0) { $sup.Add($orphanTasks.Count.ToString() + ' EnterpriseMgmt task(s) whose GUID has no enrollment key: ' + (@($orphanTasks | ForEach-Object { $_.EnrollmentGuid } | Select-Object -Unique) -join ', ')) }
    $tasks2 = @($Evidence.Tasks | Where-Object { $_.LastTaskResultHex -eq '0x80070002' })
    foreach ($t in $tasks2) { $sup.Add('Task "' + $t.TaskName + '" last result 0x80070002 ERROR_FILE_NOT_FOUND: ' + $t.MissingComponent) }
    if ($sup.Count -gt 0) {
        if ($healthy.Count -gt 0) { $con.Add($healthy.Count.ToString() + ' enrollment(s) look complete (certificate, key and OMADM account)') }
        $con.Add('Not every GUID under Enrollments is an Intune enrollment; two Intune-related certificates with different issuers are not proof of a duplicate enrollment')
        $conf = 'Medium'; if ($sup.Count -ge 2) { $conf = 'High' }
        $out.Add((New-ImdClassification -Category 'Inconsistent local enrollment state' -Confidence $conf -Supporting $sup.ToArray() -Contradictory $con.ToArray() -NextAction 'Do not delete enrollment keys or tasks. Compare with the MDM diagnostic CAB and the cloud record (Graph mode) and use a supported re-enrollment or a fresh Autopilot deployment if the state cannot be recovered.' -Risk 'Medium'))
        $orphanEnroll = @($intune | Where-Object { -not $_.HasOmadmAccount -and -not $_.CertFound })
        if ($orphanEnroll.Count -gt 0 -or $orphanTasks.Count -gt 0) {
            $s2 = @($orphanEnroll | ForEach-Object { 'Enrollment ' + $_.EnrollmentId + ': no OMADM account and no enrollment certificate' }) + @($orphanTasks | ForEach-Object { 'Task folder ' + $_.EnrollmentGuid + ' has no enrollment key' } | Select-Object -Unique)
            $c2 = 'Low'; if ($orphanEnroll.Count -gt 0 -and $tasks2.Count -gt 0) { $c2 = 'High' } elseif ($orphanEnroll.Count -gt 0) { $c2 = 'Medium' }
            $out.Add((New-ImdClassification -Category 'Suspected orphaned MDM enrollment' -Confidence $c2 -Supporting $s2 -Contradictory @($con.ToArray()) -NextAction 'Leave the entries in place. Confirm with the cloud record which enrollment is current before any technician-led cleanup; this tool never deletes them.' -Risk 'High'))
        }
    }

    # --- Cloud association --------------------------------------------------------------
    if ($null -ne $Evidence.Cloud -and (Get-ToolkitSafeProperty $Evidence.Cloud 'GraphAvailable' $false) -eq $true -and (Get-ToolkitSafeProperty $Evidence.Cloud 'TenantVerified' $false) -eq $true) {
        $sup = New-Object System.Collections.Generic.List[string]
        $corr = Get-ToolkitSafeProperty $Evidence.Cloud 'Correlation' $null
        $verdict = [string](Get-ToolkitSafeProperty $Evidence.Cloud 'Verdict' '')
        if ($verdict -eq 'NO MATCHING CLOUD RECORD') { $sup.Add('Graph: no Intune managed device matches this serial number or Entra device ID') }
        if ($null -ne $corr) {
            if ((Get-ToolkitSafeProperty $corr 'IncompleteCount' 0) -gt 0) { $sup.Add('Graph: ' + (Get-ToolkitSafeProperty $corr 'IncompleteCount' 0) + ' incomplete Intune record(s) (OS version 0.0.0.0 or empty, or no check-in)') }
            if ((Get-ToolkitSafeProperty $corr 'DuplicateRecords' $false) -eq $true) { $sup.Add('Graph: more than one Intune record for this device') }
            if ((Get-ToolkitSafeProperty $corr 'IdentityMatches' $null) -eq $false) { $sup.Add('Graph: the matched record does not match both the Entra device ID and the serial number') }
        }
        if ($sup.Count -gt 0) {
            $out.Add((New-ImdClassification -Category 'Missing or stale cloud device association' -Confidence 'High' -Supporting $sup.ToArray() -NextAction 'Administrator: review the records in the Intune admin center. Incomplete records are not deleted by this tool; after a successful re-enrollment, confirm the new record checks in before removing stale ones.' -Risk 'Low'))
        }
    }

    # --- Autopilot and ESP ---------------------------------------------------------------
    if ($Evidence.Autopilot.ProfilePresent -and $healthy.Count -eq 0) {
        $sup = @('An Autopilot profile is cached on this PC but no complete Intune enrollment exists')
        if ($Evidence.Autopilot.ForcedEnrollment -eq '1') { $sup += 'CloudAssignedForcedEnrollment=1' }
        $conf = 'Medium'; if ($Evidence.Autopilot.ForcedEnrollment -eq '1') { $conf = 'High' }
        $out.Add((New-ImdClassification -Category 'Incomplete Autopilot provisioning' -Confidence $conf -Supporting $sup -Contradictory @('Autopilot values on the PC are historical until matched to the current cloud record') -NextAction 'Verify the Autopilot record and profile assignment in Intune (Graph mode or admin center). If enrollment cannot be completed with a supported method, a fresh Autopilot deployment is preferable to registry manipulation.' -Risk 'Medium'))
    }
    if ($Evidence.Autopilot.EspAppErrors -gt 0 -or $Evidence.Autopilot.EspDevicePreparationError) {
        $sup = @()
        if ($Evidence.Autopilot.EspAppErrors -gt 0) { $sup += ($Evidence.Autopilot.EspAppErrors.ToString() + ' ESP-tracked app(s) in state 4 (Error)') }
        if ($Evidence.Autopilot.EspDevicePreparationError) { $sup += 'ESP device preparation (Intune Management Extension) in state 4 (Error)' }
        $out.Add((New-ImdClassification -Category 'Incomplete Enrollment Status Page' -Confidence 'Medium' -Supporting $sup -NextAction 'Check IntuneManagementExtension.log and AppWorkload.log for the app named; fix the app assignment in Intune.' -Risk 'Low'))
    }

    # --- MDM service ----------------------------------------------------------------------
    $sc = $Evidence.ServiceCrash
    $svc = @($Evidence.Services | Where-Object { $_.Name -eq 'DmEnrollmentSvc' })
    $sup = New-Object System.Collections.Generic.List[string]; $con = New-Object System.Collections.Generic.List[string]
    if ($sc.Count -gt 0) {
        $line = 'DmEnrollmentSvc crashed ' + $sc.Count + ' time(s), last ' + $sc.LastSeen + ' (' + $sc.Status + ')'
        if (@($sc.Modules).Count -gt 0) { $line += '; faulting module ' + (@($sc.Modules) -join ', ') }
        if (@($sc.ExceptionCodes).Count -gt 0) { $line += '; exception ' + (Format-ToolkitHResultList @($sc.ExceptionCodes)) }
        if (Test-ToolkitCurrentStatus $sc.Status) { $sup.Add($line) } else { $con.Add('Historical only: ' + $line) }
    }
    if ($svc.Count -gt 0 -and ($svc[0].Exists -eq $false -or $svc[0].StartMode -eq 'Disabled')) { $sup.Add('DmEnrollmentSvc is ' + $(if ($svc[0].Exists) { 'disabled' } else { 'missing' })) }
    if ($sup.Count -gt 0) {
        $conf = 'Medium'; if ($sc.Count -ge 3 -and (Test-ToolkitCurrentStatus $sc.Status)) { $conf = 'High' }
        $con.Add('A stopped DmEnrollmentSvc on its own is normal (manual / trigger-start)')
        $out.Add((New-ImdClassification -Category 'MDM service failure' -Confidence $conf -Supporting $sup.ToArray() -Contradictory $con.ToArray() -NextAction 'Check pending Windows updates and the component integrity phase. Repeated crashes in a Windows binary are a servicing matter: install the latest cumulative update; DISM and SFC repair only if Phase K finds damage.' -Risk 'Medium'))
    }

    # --- Windows components ----------------------------------------------------------------
    $sup = New-Object System.Collections.Generic.List[string]; $con = New-Object System.Collections.Generic.List[string]
    if ($Evidence.Components.DismCheckHealth -eq 'Repairable' -or $Evidence.Components.DismCheckHealth -eq 'NotRepairable') { $sup.Add('DISM CheckHealth: component store ' + $Evidence.Components.DismCheckHealth) }
    if ($Evidence.Components.SfcVerify -eq 'ViolationsFound') { $sup.Add('SFC /VERIFYONLY found integrity violations') }
    foreach ($b in @($Evidence.Components.BadSignatures)) { $sup.Add('Signature not valid: ' + $b) }
    if ($Evidence.Components.DismCheckHealth -eq 'Healthy') { $con.Add('DISM CheckHealth: no component store corruption detected') }
    if ($Evidence.Components.SfcVerify -eq 'NoViolations') { $con.Add('SFC /VERIFYONLY: no integrity violations') }
    if ($sup.Count -gt 0) {
        $conf = 'Medium'; if ($Evidence.Components.DismCheckHealth -eq 'Repairable' -or $Evidence.Components.SfcVerify -eq 'ViolationsFound') { $conf = 'High' }
        $out.Add((New-ImdClassification -Category 'Windows component corruption' -Confidence $conf -Supporting $sup.ToArray() -Contradictory $con.ToArray() -NextAction 'Stage 3: DISM /RestoreHealth then SFC /scannow, only with -AllowComponentRepair and the typed word REPAIR.' -Risk 'Medium' -AutoRemediation 'Supported (Stage 3)'))
    }

    # --- Network ------------------------------------------------------------------------------
    if ($Evidence.Network.Tested -and (-not $Evidence.Network.AllRequiredOk -or $Evidence.Network.PossibleTlsInspection)) {
        $sup = @($Evidence.Network.Failures | ForEach-Object { 'Endpoint failed: ' + $_ })
        if ($Evidence.Network.PossibleTlsInspection) { $sup += 'TLS validation failed for at least one endpoint: possible TLS inspection (not supported for *.manage.microsoft.com)' }
        $conf = 'Medium'; if (@($Evidence.Network.Failures | Where-Object { $_ -match 'login\.microsoftonline|enrollment|manage\.microsoft' }).Count -gt 0) { $conf = 'High' }
        $out.Add((New-ImdClassification -Category 'Network connectivity failure' -Confidence $conf -Supporting $sup -NextAction 'Network administrator: allow the Microsoft Learn documented Intune, Entra and Autopilot endpoints and exclude *.manage.microsoft.com and *.dm.microsoft.com from TLS inspection. This tool never disables firewall, proxy or TLS validation.' -Risk 'Low'))
    }

    # --- Company Portal (only meaningful once MDM enrollment is healthy) ----------------------
    $cp = $Evidence.CompanyPortal
    if ($cp.Collected) {
        $sup = New-Object System.Collections.Generic.List[string]
        if ($cp.Installed -eq $false) { $sup.Add('Microsoft.CompanyPortal is not installed') }
        if ($cp.InstalledForIntendedUser -eq $false) { $sup.Add('Company Portal is not registered for the intended user') }
        if ($cp.CurrentErrors -gt 0) { $sup.Add($cp.CurrentErrors.ToString() + ' current AppX deployment error(s) mention Company Portal') }
        if ($sup.Count -gt 0) {
            if ($healthy.Count -gt 0) {
                $out.Add((New-ImdClassification -Category 'Company Portal application failure' -Confidence 'Medium' -Supporting $sup.ToArray() -NextAction 'Stage 2: repair (Settings > Apps > Company Portal > Advanced options > Repair) or reset in the intended user''s context.' -Risk 'Low' -AutoRemediation 'Supported (Stage 2, user context only)'))
            } else {
                $out.Add((New-ImdClassification -Category 'Company Portal application failure' -Confidence 'Low' -Supporting $sup.ToArray() -Contradictory @('MDM enrollment is not healthy: Company Portal reports the device as not set up until enrollment is fixed') -NextAction 'Fix the MDM enrollment first; do not reset Company Portal yet.' -Risk 'Low'))
            }
        }
    }

    # --- Active Directory domain ----------------------------------------------------------------
    # Evidence from an older run (or a caller that builds its own) may lack the newer fields;
    # fill them with neutral defaults so StrictMode never stops classification.
    $d0 = $Evidence.Domain
    $d = [PSCustomObject]@{
        Applicable = [bool](Get-ToolkitSafeProperty $d0 'Applicable' $false); DcReachable = (Get-ToolkitSafeProperty $d0 'DcReachable' $null)
        SecureChannel = [string](Get-ToolkitSafeProperty $d0 'SecureChannel' 'Unknown'); TimeOffsetSeconds = (Get-ToolkitSafeProperty $d0 'TimeOffsetSeconds' $null)
        MdmPolicyFromGp = [string](Get-ToolkitSafeProperty $d0 'MdmPolicyFromGp' 'Unknown'); HybridJoin = [string](Get-ToolkitSafeProperty $d0 'HybridJoin' 'NotApplicable')
        DcLocatorDns = [string](Get-ToolkitSafeProperty $d0 'DcLocatorDns' 'NotTested'); BlockedDcPorts = @(Get-ToolkitSafeProperty $d0 'BlockedDcPorts' @())
        SysvolReachable = (Get-ToolkitSafeProperty $d0 'SysvolReachable' $null)
    }
    if ($d.Applicable) {
        if ($d.SecureChannel -eq 'Failed' -and $d.DcReachable -eq $true) {
            $out.Add((New-ImdClassification -Category 'Domain secure channel failure' -Confidence 'High' -Supporting @('nltest /sc_query failed while a domain controller is reachable') -NextAction 'Domain administrator: repair the computer account trust. This tool never resets the secure channel or rejoins the domain.' -Risk 'High'))
        }
        if ($null -ne $d.TimeOffsetSeconds -and [Math]::Abs([double]$d.TimeOffsetSeconds) -gt 300) {
            $out.Add((New-ImdClassification -Category 'Domain time skew' -Confidence 'High' -Supporting @('Clock differs from the domain controller by ' + $d.TimeOffsetSeconds + ' s (Kerberos tolerates 5 minutes by default)') -NextAction 'Check the time source (w32tm /query /source) and the domain time hierarchy.' -Risk 'Low'))
        }
        if ($d.DcLocatorDns -ne 'OK' -and $d.DcLocatorDns -notlike 'NotTested*' -and $d.DcReachable -ne $true) {
            $out.Add((New-ImdClassification -Category 'Domain controller not found (DNS)' -Confidence 'High' -Supporting @('DC locator SRV lookup _ldap._tcp.dc._msdcs.<domain>: ' + $d.DcLocatorDns, 'nltest /dsgetdc found no domain controller') -NextAction 'Check that the PC uses the domain DNS servers (not a public resolver) and that the SRV records exist. Domain controllers are located through DNS.' -Risk 'Low'))
        }
        if (@($d.BlockedDcPorts).Count -gt 0) {
            $out.Add((New-ImdClassification -Category 'Domain controller ports blocked' -Confidence 'Medium' -Supporting @('No TCP connection to the domain controller on: ' + (@($d.BlockedDcPorts) -join ', ')) -Contradictory @('A single test can fail on a busy network; repeat before changing firewalls') -NextAction 'Network administrator: allow the Active Directory ports (Kerberos 88, RPC 135 and dynamic RPC, LDAP 389, SMB 445) between this PC and its domain controllers, including over VPN.' -Risk 'Low'))
        }
        if ($d.SysvolReachable -eq $false -and $d.DcReachable -eq $true) {
            $out.Add((New-ImdClassification -Category 'SYSVOL not reachable' -Confidence 'Medium' -Supporting @('\<domain>\SYSVOL could not be listed while a domain controller answers') -NextAction 'Group Policy cannot be applied without SYSVOL. Check SMB (port 445) to the domain controller, DFS Namespace referrals and the network profile.' -Risk 'Low'))
        }
        if ($Evidence.DeviceType -eq 'Domain' -and $j.JoinType -eq 'DomainJoined' -and $Evidence.DeviceProfile -ne 'Domain') {
            $hd = 'dsregcmd: DomainJoined=YES but AzureAdJoined=NO (not hybrid joined)'
            $out.Add((New-ImdClassification -Category 'Hybrid join incomplete' -Confidence 'Medium' -Supporting @($hd) -Contradictory @('Not every domain PC is meant to be hybrid joined; confirm the design first') -NextAction 'Read the dsregcmd Diagnostic Data (AD Configuration Test, DRS Discovery Test) and User Device Registration events 304/305/307. Hybrid join is needed before Group Policy MDM auto-enrollment.' -Risk 'Low'))
        }
    }

    # --- Edition, MDM policy, app deployment (Phase M) ------------------------------------------
    $x = $Evidence.Extended
    if ($x.Collected) {
        if ($x.IsHome) {
            $out.Add((New-ImdClassification -Category 'Unsupported Windows edition' -Confidence 'High' -Supporting @('EditionID ' + $x.EditionId + ' is Windows Home') -NextAction 'Upgrade to Windows Pro, Enterprise or Education. Windows Home cannot join Microsoft Entra ID, so Entra join, Autopilot and automatic MDM enrollment are not available.' -Risk 'Low'))
        }
        if ($x.MdmDisabledByPolicy) {
            $out.Add((New-ImdClassification -Category 'MDM enrollment blocked by policy' -Confidence 'High' -Supporting @('HKLM\SOFTWARE\Policies\Microsoft\Windows\CurrentVersion\MDM DisableRegistration = 1 (Group Policy "Disable MDM Enrollment")') -NextAction 'Administrator: remove the "Disable MDM Enrollment" Group Policy (or the local policy) and refresh policy before any enrollment retry. This tool does not change policy.' -Risk 'Low'))
        }
        $appFail = $x.ImeWin32Failures + $x.ImeScriptFailures + $x.MsiLobFailures
        if ($appFail -gt 0) {
            $sup = @()
            if ($x.ImeWin32Failures -gt 0) { $sup += ('Win32 apps with an error code: ' + $x.ImeWin32Failures) }
            if ($x.ImeScriptFailures -gt 0) { $sup += ('PowerShell scripts that failed: ' + $x.ImeScriptFailures) }
            if ($x.MsiLobFailures -gt 0) { $sup += ('MSI line-of-business apps with LastError: ' + $x.MsiLobFailures) }
            $out.Add((New-ImdClassification -Category 'App or script deployment failures' -Confidence 'Medium' -Supporting $sup -Contradictory @('App and script failures do not mean the MDM enrollment is broken') -NextAction 'Read IntuneManagementExtension.log / AppWorkload.log (copied in Export mode) for the failing app and fix it in Intune. No local repair is offered.' -Risk 'Low' -IsFailure $false))
        }
    }

    # --- Healthy / insufficient -----------------------------------------------------------------
    $highFailures = @($out | Where-Object { $_.IsFailure -and $_.Confidence -eq 'High' })
    if ($healthy.Count -ge 1 -and $ev76Current.Count -eq 0 -and $highFailures.Count -eq 0) {
        $sup = @($healthy | ForEach-Object { 'Enrollment ' + $_.EnrollmentId + ': certificate in ' + $_.CertStore + ', usable private key, OMADM account present' })
        if ($ev75Current.Count -gt 0) { $sup += 'Event 75 (Auto MDM Enroll: Succeeded) is current' }
        $con = @(); $conf = 'Medium'
        $cloudVerdict = ''
        if ($null -ne $Evidence.Cloud) { $cloudVerdict = [string](Get-ToolkitSafeProperty $Evidence.Cloud 'Verdict' '') }
        if ($cloudVerdict -eq 'CLOUD RECORD FOUND') { $conf = 'High'; $sup += 'Graph: matching Intune record found' } else { $con += 'Cloud record not verified (run Graph mode on an admin workstation)' }
        if (-not $Evidence.Coverage.Complete) { $con += ('Not everything was collected in this context: ' + (@($Evidence.Coverage.NotCollected) -join '; ')) }
        $out.Add((New-ImdClassification -Category 'Healthy enrollment' -Confidence $conf -Supporting $sup -Contradictory $con -NextAction 'No repair needed. Report compliance separately; it can take longer to evaluate.' -Risk 'Low' -IsFailure $false))
    }
    # An on-premises-only domain PC is not expected to have an Intune enrollment.
    if ($Evidence.DeviceProfile -eq 'Domain' -and $d.Applicable -and @($out | Where-Object { $_.IsFailure }).Count -eq 0 -and @($out | Where-Object { $_.Category -eq 'Healthy enrollment' }).Count -eq 0) {
        $sup = @('Secure channel ' + $d.SecureChannel, 'DC locator DNS ' + $d.DcLocatorDns, 'Domain controller reachable ' + $d.DcReachable)
        $con = @()
        if ($d.SecureChannel -ne 'OK') { $con += 'The secure channel could not be confirmed' }
        if (-not $Evidence.Coverage.Complete) { $con += ('Not everything was collected in this context: ' + (@($Evidence.Coverage.NotCollected) -join '; ')) }
        $out.Add((New-ImdClassification -Category 'Healthy domain membership' -Confidence $(if ($d.SecureChannel -eq 'OK' -and $d.DcReachable -eq $true) { 'High' } else { 'Medium' }) -Supporting $sup -Contradictory $con -NextAction 'No domain problem found. This PC is not cloud managed; choose Hybrid in the start menu if it should be Entra joined and enrolled in Intune.' -Risk 'Low' -IsFailure $false))
    }
    if (@($out | Where-Object { $_.IsFailure -or $_.Category -eq 'Healthy enrollment' -or $_.Category -eq 'Healthy domain membership' }).Count -eq 0) {
        $sup = @()
        if ($intune.Count -eq 0) { $sup += 'No Intune enrollment found under HKLM\SOFTWARE\Microsoft\Enrollments' }
        if (-not $j.Collected) { $sup += 'dsregcmd /status could not be read' }
        if (-not $Evidence.Coverage.Complete) { $sup += ('Not collected in this context: ' + (@($Evidence.Coverage.NotCollected) -join '; ')) }
        $out.Add((New-ImdClassification -Category 'Insufficient evidence' -Confidence 'Low' -Supporting $sup -Contradictory @($histNote) -NextAction 'Collect the MDM diagnostic CAB (-Mode Export), run once in the user''s context, and run Graph mode on an admin workstation.' -Risk 'Low' -IsFailure $false))
    }
    return @($out.ToArray())
}

function Get-ImdOverallStatus {
    param([AllowEmptyCollection()]$Classifications)
    $f = @($Classifications | Where-Object { $_.IsFailure })
    if (@($f | Where-Object { $_.Confidence -eq 'High' }).Count -gt 0) { return 'CRITICAL' }
    if ($f.Count -gt 0) { return 'ATTENTION' }
    if (@($Classifications | Where-Object { $_.Category -eq 'Healthy enrollment' -or $_.Category -eq 'Healthy domain membership' }).Count -gt 0) { return 'HEALTHY' }
    return 'INSUFFICIENT EVIDENCE'
}

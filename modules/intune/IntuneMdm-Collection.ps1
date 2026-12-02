# ============================================================================
# Component : IntuneMdm-Collection
# Version   : 1.2.1
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Evidence collection (Phases A to K), the normalized evidence object and the analysis.
#             Embedded unchanged into the launcher by tools/sync-components.mjs.
# ============================================================================
# ===========================================================================
# Evidence collection (Phases A-K) and the normalized evidence object
# ===========================================================================
function New-ImdRun {
    param([string]$Mode)
    return [PSCustomObject]@{
        Mode = $Mode; Started = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss zzz'); StartTime = (Get-Date); OutputRoot = ''; OutputDir = ''
        Context = $null; DeviceType = $null; Inventory = $null; Entra = $null; Domain = $null; Registry = $null; Enrollments = @()
        OmadmAccounts = @(); Certificates = $null; CertificateFindings = @(); TaskInventory = $null; Services = $null; Events = $null
        Signatures = @(); ServiceCrash = $null; Autopilot = $null; Cab = $null; CabEvidence = $null; CompanyPortal = $null; Network = $null
        Components = $null; GraphResult = $null; Evidence = $null; Classifications = @(); Overall = ''; Plan = @(); Repair = $null
        Verdict = $null; Extended = $null; Coverage = $null; Snapshot = $null; Baseline = $null; BaselineSource = ''; BeforeAfterChanges = @(); ExitCode = 0; Files = @()
    }
}

function New-ImdEvidence {
    param([Parameter(Mandatory = $true)]$Run, [string]$ExpectedTenantId = '', [string]$ExpectedSerialNumber = '')
    $ev = New-ImdEvidenceTemplate
    $ev.DeviceType = $Run.DeviceType.Chosen; $ev.DetectedDeviceType = $Run.DeviceType.Detected
    $ev.DeviceProfile = [string](Get-ToolkitSafeProperty $Run.DeviceType 'Profile' '')
    $ev.ExpectedTenantId = $ExpectedTenantId; $ev.ExpectedSerialNumber = $ExpectedSerialNumber
    if ($null -ne $Run.Inventory) {
        $ev.SerialNumber = [string]$Run.Inventory.SerialNumber
        if ($null -ne $Run.Inventory.PendingReboot) { $ev.PendingReboot = [bool](Get-ToolkitSafeProperty $Run.Inventory.PendingReboot 'RebootPending' $false) }
    }
    $c = $Run.Context
    $ev.Context = [PSCustomObject]@{ IsSystem = [bool]$c.IsSystem; IsAdmin = [bool]$c.IsAdmin; ContextKind = $c.ContextKind; IsIntendedUser = $c.IsIntendedUser; ExpectedUserUPN = $c.ExpectedUserUPN; CurrentUpn = $c.CurrentUpn }
    $en = $Run.Entra
    $f = { param($n) Get-ToolkitDsregField $en $n }
    $ev.Join = [PSCustomObject]@{
        Collected = ($null -ne $en -and $en.Ran -and @($en.Fields.Keys).Count -gt 0); JoinType = $(if ($null -ne $en) { $en.JoinType } else { 'Unknown' })
        AzureAdJoined = (& $f 'AzureAdJoined'); DomainJoined = (& $f 'DomainJoined'); DeviceAuthStatus = (& $f 'DeviceAuthStatus')
        TenantId = (& $f 'TenantId'); DeviceId = (& $f 'DeviceId'); MdmUrl = (& $f 'MdmUrl'); AzureAdPrt = (& $f 'AzureAdPrt')
        UserFieldsValid = ($null -ne $en -and [bool]$en.UserFieldsValid); KeySignTest = (& $f 'KeySignTest'); TpmProtected = (& $f 'TpmProtected')
    }
    $ev.Enrollments = @($Run.Enrollments)
    $ev.OmadmAccountCount = @($Run.OmadmAccounts).Count
    if ($null -ne $Run.TaskInventory) { $ev.Tasks = @($Run.TaskInventory.Tasks) }
    $ev.CertificateFindings = @($Run.CertificateFindings)
    if ($null -ne $Run.Services) { $ev.Services = @($Run.Services) }
    if ($null -ne $Run.ServiceCrash) { $ev.ServiceCrash = $Run.ServiceCrash }
    $ev.EventSignatures = @($Run.Signatures)
    if ($null -ne $Run.Autopilot) {
        $ev.Autopilot = [PSCustomObject]@{ ProfilePresent = [bool]$Run.Autopilot.ProfilePresent; ForcedEnrollment = [string]$Run.Autopilot.CloudAssignedForcedEnrollment
            EspAppErrors = @($Run.Autopilot.EspAppErrors).Count; EspDevicePreparationError = [bool]$Run.Autopilot.EspDevicePreparationError }
    }
    if ($null -ne $Run.Network) {
        $ev.Network = [PSCustomObject]@{ Tested = $true; AllRequiredOk = [bool]$Run.Network.AllRequiredOk; Failures = @($Run.Network.Failures); PossibleTlsInspection = [bool]$Run.Network.PossibleTlsInspection }
    }
    if ($null -ne $Run.Components) {
        $ev.Components = [PSCustomObject]@{ DismCheckHealth = $Run.Components.DismCheckHealth; SfcVerify = $Run.Components.SfcVerify
            BadSignatures = @($Run.Components.Binaries | Where-Object { $_.Exists -and $_.Signature -and $_.Signature -ne 'Valid' } | ForEach-Object { $_.File + ' (' + $_.Signature + ')' }) }
    }
    if ($null -ne $Run.CompanyPortal) {
        $cpErrors = 0
        if ($null -ne $Run.Events) {
            $cpErrors = @($Run.Events.Rows | Where-Object { $_.LogName -like '*AppXDeployment*' -and $_.AgeDays -le 2 }).Count
        }
        $ev.CompanyPortal = [PSCustomObject]@{ Collected = $true; Installed = [bool]$Run.CompanyPortal.Installed; InstalledForIntendedUser = $Run.CompanyPortal.InstalledForIntendedUser; CurrentErrors = $cpErrors }
    }
    if ($null -ne $Run.Domain) {
        $d = $Run.Domain
        $ev.Domain = [PSCustomObject]@{ Applicable = [bool]$d.Applicable; DcReachable = $d.DcReachable; SecureChannel = $d.SecureChannel; TimeOffsetSeconds = $d.TimeOffsetSeconds; MdmPolicyFromGp = $d.MdmPolicyFromGp; HybridJoin = $d.HybridJoin
            DcLocatorDns = [string](Get-ToolkitSafeProperty $d 'DcLocatorDns' 'NotTested'); BlockedDcPorts = @(Get-ToolkitSafeProperty $d 'BlockedDcPorts' @()); SysvolReachable = (Get-ToolkitSafeProperty $d 'SysvolReachable' $null) }
    }
    if ($null -ne $Run.Extended) {
        $xe = $Run.Extended
        $ev.Extended = [PSCustomObject]@{
            Collected = $true
            EditionId = $(if ($null -ne $xe.Edition) { [string]$xe.Edition.EditionId } else { '' })
            IsHome = ($null -ne $xe.Edition -and [bool]$xe.Edition.IsHome)
            MdmDisabledByPolicy = ($null -ne $xe.MdmPolicy -and [string]$xe.MdmPolicy.DisableRegistration -eq '1')
            ImeWin32Failures = $(if ($null -ne $xe.Ime) { [int]$xe.Ime.Win32AppFailures } else { 0 })
            ImeScriptFailures = $(if ($null -ne $xe.Ime) { [int]$xe.Ime.ScriptFailures } else { 0 })
            MsiLobFailures = $(if ($null -ne $xe.MsiLob) { [int]$xe.MsiLob.Failures } else { 0 })
            GpErrors = $(if ($null -ne $xe.GroupPolicy) { [int]$xe.GroupPolicy.Errors } else { 0 })
        }
    }
    if ($null -ne $Run.Coverage) {
        $cs = Get-ToolkitCoverageSummary -Coverage $Run.Coverage
        $ev.Coverage = [PSCustomObject]@{ Complete = [bool]$cs.Complete; NotCollected = @($cs.NotFullyCollected | ForEach-Object { $_.Name + ' (' + $_.Status + ')' }); HowToGetFull = @($cs.HowToGetFull) }
    }
    $ev.Cloud = $Run.GraphResult
    return $ev
}

function Read-ImdGraphResult {
    param([string]$Path, [string]$ExpectedTenantId, [string]$DeviceTenantId)
    if ([string]::IsNullOrEmpty($Path)) { return $null }
    if (-not (Test-Path -LiteralPath $Path)) { Write-ImdLine -Tag WARN -Text ('Graph result file not found: ' + $Path); return $null }
    try {
        $g = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json
        $tenant = [string](Get-ToolkitSafeProperty $g 'ConnectedTenantId' '')
        $want = $ExpectedTenantId; if (-not $want) { $want = $DeviceTenantId }
        if ($want -and $tenant -and $tenant -ne $want) {
            Write-ImdLine -Tag WARN -Text 'Graph results are from a different tenant than this device: ignored.'
            return $null
        }
        Write-ImdLine -Tag INFO -Text ('Graph results loaded: ' + [string](Get-ToolkitSafeProperty $g 'Verdict' '') + ' (collected ' + [string](Get-ToolkitSafeProperty $g 'CollectedAt' '') + ')')
        return $g
    } catch {
        Write-ImdLine -Tag WARN -Text ('Graph results could not be read: ' + $_.Exception.Message)
        return $null
    }
}

$script:ImdStep = 0
function Step-ImdActivity {
    param([string]$Label)
    $script:ImdStep++
    try { Set-ToolkitActivityStep -Step $script:ImdStep -Label $Label } catch {}
    Write-ImdLine -Tag INFO -Text $Label
}

# Phases C-K. -Quick (after a repair) re-reads only what a repair can change.
function Invoke-ImdCollection {
    param([Parameter(Mandatory = $true)]$Run, [switch]$Quick, [bool]$SkipNetwork, [bool]$SkipCab, [string]$CabPath = '', [int]$LookbackDays = 30)
    $ctx = $Run.Context
    # A quick re-check after a repair records its coverage separately.
    $savedCoverage = $script:ImdCoverage
    if ($Quick) { $script:ImdCoverage = New-ToolkitCoverage }
    try {
    if ($Quick) {
        $Run.Entra = Invoke-ImdStep -Name 'dsregcmd /status' -Area 'B Entra' -Requires UserForFull -Ctx $ctx -PartialNote 'Run as SYSTEM: user sign-in state (PRT, Windows Hello) describes SYSTEM.' -Action { Get-ToolkitDsregStatus -Context $ctx }
    }

    Step-ImdActivity 'Phase D: MDM enrollment registry'
    $Run.Registry = Invoke-ImdStep -Name 'Enrollment, OMADM and policy registry' -Area 'D Enrollment' -Requires AdminForFull -Ctx $ctx -PartialNote 'Not elevated: some enrollment keys may be unreadable.' -Action { Get-ImdRegistryInventory }
    if ($null -eq $Run.Registry) { $Run.Registry = [PSCustomObject]@{ Rows = @() } }
    $Run.Enrollments = @(Get-ImdEnrollmentRecords -RegistryRows $Run.Registry.Rows)
    $Run.OmadmAccounts = @(Get-ImdOmadmAccounts -RegistryRows $Run.Registry.Rows)
    Set-ImdPolicyProviderLinks -Enrollments $Run.Enrollments -RegistryRows $Run.Registry.Rows
    $denied = @($Run.Registry.Rows | Where-Object { $_.KeyStatus -eq 'AccessDenied' })
    if ($denied.Count -gt 0) {
        Write-ImdLine -Tag WARN -Text ($denied.Count.ToString() + ' registry key(s) could not be read (access denied). Run elevated or as SYSTEM for the full picture.')
        Add-ImdCoverageDenied -Name 'Enrollment, OMADM and policy registry' -DeniedKeys $denied.Count
    }
    $intune = @($Run.Enrollments | Where-Object { $_.IsIntuneCandidate })
    Write-ImdLine -Tag $(if ($intune.Count -eq 1) { 'PASS' } else { 'WARN' }) -Text ('Intune-like enrollments: ' + $intune.Count + ' of ' + @($Run.Enrollments).Count + ' enrollment GUID(s); OMADM accounts: ' + @($Run.OmadmAccounts).Count)

    Step-ImdActivity 'Phase C: certificates and private keys'
    $thumbs = @($Run.Enrollments | Where-Object { $_.DMPCertThumbPrint } | ForEach-Object { $_.DMPCertThumbPrint })
    $certReq = 'AdminForFull'
    $certNote = 'Not elevated: LocalMachine private keys usually cannot be opened, so key access is reported as unknown or denied.'
    if ($ctx.IsSystem) { $certReq = 'UserForFull'; $certNote = 'Run as SYSTEM: the user certificate store is not visible.' }
    $Run.Certificates = @(Invoke-ImdStep -Name 'MDM and device certificates' -Area 'C Certificates' -Requires $certReq -Ctx $ctx -PartialNote $certNote -Action { Get-ImdCertificateInventory -Context $ctx -EnrollmentThumbprints $thumbs -DeviceThumbprint (Get-ToolkitDsregField $Run.Entra 'Thumbprint') } | Where-Object { $null -ne $_ })
    $Run.CertificateFindings = @(Resolve-ImdCertificateAssessment -Enrollments $Run.Enrollments -Certificates $Run.Certificates)
    foreach ($cf in $Run.CertificateFindings) {
        Write-ImdLine -Tag $(if ($cf.Outcome -eq 'CertificateOk') { 'PASS' } else { 'WARN' }) -Text ('Certificate for enrollment ' + $cf.EnrollmentId + ': ' + $cf.Outcome)
    }

    Step-ImdActivity 'Phase E: EnterpriseMgmt scheduled tasks'
    $Run.TaskInventory = Invoke-ImdStep -Name 'EnterpriseMgmt scheduled tasks' -Area 'E Tasks' -Requires AdminForFull -Ctx $ctx -PartialNote 'Not elevated: tasks owned by SYSTEM may be hidden from a standard user.' -Action { Get-ImdScheduledTaskInventory }
    if ($null -eq $Run.TaskInventory) { $Run.TaskInventory = [PSCustomObject]@{ Tasks = @(); Error = 'Not collected' } }
    if ($Run.TaskInventory.Error) { Write-ImdLine -Tag WARN -Text ('Scheduled tasks: ' + $Run.TaskInventory.Error) }
    Resolve-ImdTaskCorrelation -Tasks $Run.TaskInventory.Tasks -Enrollments $Run.Enrollments -OmadmAccounts $Run.OmadmAccounts
    $orph = @($Run.TaskInventory.Tasks | Where-Object { $_.Orphaned })
    Write-ImdLine -Tag $(if ($orph.Count -gt 0) { 'WARN' } else { 'INFO' }) -Text ('EnterpriseMgmt tasks: ' + @($Run.TaskInventory.Tasks).Count + ', orphaned: ' + $orph.Count)

    Step-ImdActivity 'Phase F: services'
    $Run.Services = @(Invoke-ImdStep -Name 'Windows services' -Area 'F Services' -Ctx $ctx -Action { Get-ImdServiceInventory } | Where-Object { $null -ne $_ })

    Step-ImdActivity ('Phase G: Event Viewer (last ' + $LookbackDays + ' days)')
    $lastBoot = $null
    if ($null -ne $Run.Inventory -and $Run.Inventory.LastBoot) { try { $lastBoot = [datetime]$Run.Inventory.LastBoot } catch {} }
    $Run.Events = Invoke-ImdStep -Name 'Event logs' -Area 'G Events' -Requires AdminForFull -Ctx $ctx -PartialNote 'Not elevated: some channels may be unreadable.' -Action { Get-ImdEnrollmentEvents -LookbackDays $LookbackDays -RunStart $Run.StartTime -LastBoot $lastBoot }
    if ($null -eq $Run.Events) { $Run.Events = [PSCustomObject]@{ Rows = @(); Channels = $null; Notes = @() } }
    $Run.Signatures = @(Get-ToolkitEventSignatures -Rows $Run.Events.Rows)
    $Run.ServiceCrash = Get-ImdServiceCrashSummary -Rows $Run.Events.Rows
    foreach ($n in @($Run.Events.Notes)) { Write-ImdLine -Tag WARN -Text ('Event log: ' + $n) }
    if (@($Run.Events.Notes | Where-Object { $_ -match '(?i)unauthorized|access' }).Count -gt 0) { [void](Add-ToolkitCoverageNote -Coverage $script:ImdCoverage -Name 'Event logs' -Reason 'Some channels were denied.' -HowToGetFull 'Run elevated or as SYSTEM.') }
    $cur76 = @($Run.Signatures | Where-Object { $_.Id -eq 76 -and $_.Provider -like '*DeviceManagement-Enterprise*' -and (Test-ToolkitCurrentStatus $_.Status) })
    Write-ImdLine -Tag $(if ($cur76.Count -gt 0) { 'WARN' } else { 'INFO' }) -Text ('Relevant events: ' + @($Run.Events.Rows).Count + ' in ' + @($Run.Signatures).Count + ' signature(s); current enrollment failures (event 76): ' + $(if ($cur76.Count -gt 0) { $cur76[0].Count } else { 0 }))
    if ($Run.ServiceCrash.Count -gt 0) { Write-ImdLine -Tag $(if (Test-ToolkitCurrentStatus $Run.ServiceCrash.Status) { 'WARN' } else { 'INFO' }) -Text ('DmEnrollmentSvc crashes: ' + $Run.ServiceCrash.Count + ' (' + $Run.ServiceCrash.Status + ', last ' + $Run.ServiceCrash.LastSeen + ')') }

    if ($Quick) { return }

    Step-ImdActivity 'Phase H: Autopilot and Enrollment Status Page'
    $Run.Autopilot = Invoke-ImdStep -Name 'Autopilot and ESP' -Area 'H Autopilot' -Requires AdminForFull -Ctx $ctx -PartialNote 'Not elevated: some Autopilot and ESP keys may be unreadable.' -Action { Get-ImdAutopilotState -RegistryRows $Run.Registry.Rows -Enrollments $Run.Enrollments }
    $cab = $CabPath
    if (-not $cab -and $Run.Mode -eq 'Export' -and -not $SkipCab) {
        $Run.Cab = Invoke-ImdStep -Name 'MDM diagnostic CAB (MdmDiagnosticsTool)' -Area 'H Autopilot' -Requires Admin -Ctx $ctx -Action { Invoke-ImdMdmDiagnosticCab -OutputDir $Run.OutputDir }
        if ($null -ne $Run.Cab) {
            if ($Run.Cab.Created) { $cab = $Run.Cab.Path; Write-ImdLine -Tag PASS -Text 'MDM diagnostic CAB collected.' } else { Write-ImdLine -Tag WARN -Text ('MDM diagnostic CAB: ' + $Run.Cab.Note) }
        }
    }
    if ($cab) {
        if (Test-Path -LiteralPath $cab) {
            $dest = Join-Path $Run.OutputDir 'MDMDiagnostics_Expanded'
            if (Expand-ImdCab -CabPath $cab -Destination $dest) { $Run.CabEvidence = Get-ImdCabEvidence -Folder $dest }
            else { Write-ImdLine -Tag WARN -Text 'The CAB could not be expanded with expand.exe.' }
        } else { Write-ImdLine -Tag WARN -Text ('CAB not found: ' + $cab) }
    }

    Step-ImdActivity 'Phase I: Company Portal'
    $cpReq = 'AdminForFull'; $cpNote = 'Not elevated: only the current user''s Company Portal install is visible.'
    $Run.CompanyPortal = Invoke-ImdStep -Name 'Company Portal' -Area 'I Company Portal' -Requires $cpReq -Ctx $ctx -PartialNote $cpNote -Action { Get-ImdCompanyPortalState -Context $ctx -IntendedUserSid $ctx.InteractiveUserSid }
    if ($null -ne $Run.CompanyPortal) { Write-ImdLine -Tag INFO -Text ('Company Portal: ' + $(if ($Run.CompanyPortal.Installed) { 'installed ' + $Run.CompanyPortal.Version } else { 'not found' })) }

    if ($SkipNetwork) { Write-ImdLine -Tag SKIP -Text 'Phase J: network tests skipped (-SkipNetwork).' }
    else {
        Step-ImdActivity 'Phase J: network connectivity (DNS, TCP, TLS, HTTP)'
        $Run.Network = Invoke-ImdStep -Name 'Network endpoints and proxy' -Area 'J Network' -Requires UserForFull -Ctx $ctx -PartialNote 'Run as SYSTEM: the user proxy shown is the SYSTEM one.' -Action { Get-ImdNetworkDiagnostics -Context $ctx }
        if ($null -ne $Run.Network) { Write-ImdLine -Tag $(if ($Run.Network.AllRequiredOk) { 'PASS' } else { 'WARN' }) -Text $(if ($Run.Network.AllRequiredOk) { 'All tested Microsoft endpoints are reachable.' } else { 'Endpoint problems: ' + (@($Run.Network.Failures) -join ', ') }) }
    }

    Step-ImdActivity 'Phase K: Windows component integrity (read-only)'
    $Run.Components = Invoke-ImdStep -Name 'Component store, system files and management binaries' -Area 'K Components' -Requires AdminForFull -Ctx $ctx -PartialNote 'Not elevated: DISM CheckHealth and SFC VerifyOnly were not run.' -Action { Get-ImdComponentIntegrity -Context $ctx -ServiceCrash $Run.ServiceCrash -LookbackDays $LookbackDays }
    if ($null -ne $Run.Components) { Write-ImdLine -Tag INFO -Text ('DISM CheckHealth: ' + $Run.Components.DismCheckHealth + ' | SFC VerifyOnly: ' + $Run.Components.SfcVerify) }

    Step-ImdActivity 'Phase M: extended management inventory'
    Invoke-ImdExtendedCollection -Run $Run
    } finally {
        if ($Quick) { $script:ImdCoverage = $savedCoverage }
    }
}

function Invoke-ImdExtendedCollection {
    param([Parameter(Mandatory = $true)]$Run)
    $ctx = $Run.Context
    $x = [ordered]@{ Edition = $null; EntraRegistry = $null; DeviceRegistrationTasks = $null; MdmPolicy = $null; Ime = $null; MsiLob = $null
        CoManagement = $null; MdmWmiBridge = @(); Security = $null; GroupPolicy = $null; UserWorkAccounts = $null }
    $x.Edition = Invoke-ImdStep -Name 'Windows edition and activation' -Area 'M Device' -Ctx $ctx -Action { Get-ToolkitWindowsEdition }
    if ($null -ne $x.Edition) { Write-ImdLine -Tag $(if ($x.Edition.IsHome) { 'WARN' } else { 'INFO' }) -Text ('Edition: ' + $x.Edition.EditionId + ' | activation: ' + $x.Edition.LicenseStatus + $(if ($x.Edition.Note) { ' | ' + $x.Edition.Note } else { '' })) }
    $x.EntraRegistry = Invoke-ImdStep -Name 'Entra join and hybrid SCP registry' -Area 'M Entra' -Requires AdminForFull -Ctx $ctx -Action { Get-ToolkitEntraJoinRegistry }
    if ($null -ne $x.EntraRegistry) { Add-ImdCoverageDenied -Name 'Entra join and hybrid SCP registry' -DeniedKeys $x.EntraRegistry.DeniedKeys }
    $x.DeviceRegistrationTasks = Invoke-ImdStep -Name 'Workplace Join tasks (Automatic-Device-Join)' -Area 'M Entra' -Requires AdminForFull -Ctx $ctx -Action { Get-ToolkitScheduledTaskState -TaskPath '\Microsoft\Windows\Workplace Join\' }
    $x.MdmPolicy = Invoke-ImdStep -Name 'MDM policy state (PolicyManager) and MDM Group Policy' -Area 'M Policy' -Requires AdminForFull -Ctx $ctx -Action { Get-ToolkitMdmPolicyState }
    if ($null -ne $x.MdmPolicy) {
        Add-ImdCoverageDenied -Name 'MDM policy state (PolicyManager) and MDM Group Policy' -DeniedKeys $x.MdmPolicy.DeniedKeys
        Write-ImdLine -Tag $(if ($x.MdmPolicy.DisableRegistration -eq '1') { 'WARN' } else { 'INFO' }) -Text ('MDM policies: ' + @($x.MdmPolicy.Areas).Count + ' area(s) from ' + $x.MdmPolicy.ProviderCount + ' provider(s)' + $(if ($x.MdmPolicy.DisableRegistration -eq '1') { ' | MDM enrollment is DISABLED by Group Policy (DisableRegistration=1)' } else { '' }))
    }
    $x.Ime = Invoke-ImdStep -Name 'Intune Management Extension: Win32 apps, scripts and logs' -Area 'M Apps' -Requires AdminForFull -Ctx $ctx -PartialNote 'Not elevated: the IME registry and logs are usually unreadable.' -Action { Get-ToolkitIntuneExtensionState -OutputDir $Run.OutputDir -CopyLogs ($Run.Mode -eq 'Export') }
    if ($null -ne $x.Ime) {
        Add-ImdCoverageDenied -Name 'Intune Management Extension: Win32 apps, scripts and logs' -DeniedKeys $x.Ime.DeniedKeys
        Write-ImdLine -Tag $(if ($x.Ime.Win32AppFailures -gt 0 -or $x.Ime.ScriptFailures -gt 0) { 'WARN' } else { 'INFO' }) -Text ('Intune Management Extension: ' + $(if ($x.Ime.Installed) { 'installed' } else { 'not installed' }) + ' | Win32 apps ' + $x.Ime.Win32AppCount + ' (failed ' + $x.Ime.Win32AppFailures + ') | scripts ' + $x.Ime.ScriptPolicies + ' (failed ' + $x.Ime.ScriptFailures + ')')
    }
    $x.MsiLob = Invoke-ImdStep -Name 'MSI line-of-business apps (EnterpriseDesktopAppManagement)' -Area 'M Apps' -Requires AdminForFull -Ctx $ctx -Action { Get-ToolkitMsiLobState }
    if ($null -ne $x.MsiLob) { Add-ImdCoverageDenied -Name 'MSI line-of-business apps (EnterpriseDesktopAppManagement)' -DeniedKeys $x.MsiLob.DeniedKeys }
    $x.CoManagement = Invoke-ImdStep -Name 'Configuration Manager client and co-management' -Area 'M Co-management' -Requires AdminForFull -Ctx $ctx -Action { Get-ToolkitCoManagementState }
    $x.MdmWmiBridge = @(Invoke-ImdStep -Name 'MDM WMI bridge (root\cimv2\mdm\dmmap)' -Area 'M Device' -Requires System -Ctx $ctx -Action { Get-ToolkitMdmWmiBridge } | Where-Object { $null -ne $_ })
    $x.Security = Invoke-ImdStep -Name 'Defender and firewall (compliance-related)' -Area 'M Security' -Requires AdminForFull -Ctx $ctx -Action { Get-ToolkitDefenderFirewallState }
    if ([bool]$Run.Inventory.PartOfDomain) {
        $x.GroupPolicy = Invoke-ImdStep -Name 'Group Policy health (site, errors, last refresh)' -Area 'M Domain' -Requires AdminForFull -Ctx $ctx -Action { Get-ToolkitGroupPolicyHealth }
        if ($null -ne $x.GroupPolicy) { Write-ImdLine -Tag $(if ($x.GroupPolicy.Errors -gt 0) { 'WARN' } else { 'INFO' }) -Text ('Group Policy: site ' + $x.GroupPolicy.Site + ' | errors (7 days) ' + $x.GroupPolicy.Errors + ' | last completed ' + $x.GroupPolicy.LastCompleted) }
    }
    $x.UserWorkAccounts = Invoke-ImdStep -Name 'Work or school accounts of the signed-in user' -Area 'M Entra' -Requires User -Ctx $ctx -Action { Get-ToolkitWorkAccounts }
    $Run.Extended = [PSCustomObject]$x
}

function Invoke-ImdAnalysis {
    param([Parameter(Mandatory = $true)]$Run, [string]$ExpectedTenantId = '', [string]$ExpectedSerialNumber = '')
    $Run.Evidence = New-ImdEvidence -Run $Run -ExpectedTenantId $ExpectedTenantId -ExpectedSerialNumber $ExpectedSerialNumber
    $Run.Classifications = @(Get-ImdClassification -Evidence $Run.Evidence)
    $Run.Overall = Get-ImdOverallStatus -Classifications $Run.Classifications
    $Run.Plan = @(New-ImdRemediationPlan -Evidence $Run.Evidence -Classifications $Run.Classifications)
    $Run.Snapshot = Get-ImdSnapshot -Evidence $Run.Evidence -Classifications $Run.Classifications -Overall $Run.Overall -Label $Run.Mode
}

function Get-ImdExitCode {
    param([Parameter(Mandatory = $true)]$Run)
    if ($null -ne $Run.Repair -and $Run.Repair.Failed -gt 0) { return 5 }
    if ($null -ne $Run.Verdict) {
        switch ($Run.Verdict.Verdict) {
            'FULL RECOVERY VERIFIED' { return 0 }
            'LOCAL RECOVERY - CLOUD VERIFICATION REQUIRED' { return 3 }
            default { return 2 }
        }
    }
    switch ($Run.Overall) {
        'CRITICAL' { return 2 }
        'INSUFFICIENT EVIDENCE' { return 4 }
        default { return 0 }
    }
}

function Write-ImdConsoleFindings {
    param($Run, [bool]$ShowPlan)
    Write-Host ''
    Write-Host '----------------------------------------------------------------------------' -ForegroundColor DarkGray
    $color = 'Green'; if ($Run.Overall -eq 'CRITICAL') { $color = 'Red' } elseif ($Run.Overall -ne 'HEALTHY') { $color = 'Yellow' }
    Write-Host (' OVERALL STATUS: ' + $Run.Overall) -ForegroundColor $color
    if ($null -ne $Run.Verdict) { Write-Host (' RECOVERY      : ' + $Run.Verdict.Verdict) -ForegroundColor $color; Write-Host (' COMPLIANCE    : ' + $Run.Verdict.Compliance + ' (reported separately)') -ForegroundColor Gray }
    Write-Host '----------------------------------------------------------------------------' -ForegroundColor DarkGray
    foreach ($c in @($Run.Classifications)) {
        $tag = 'INFO'; if ($c.IsFailure) { $tag = $(if ($c.Confidence -eq 'High') { 'FAIL' } else { 'WARN' }) } elseif ($c.Category -eq 'Healthy enrollment') { $tag = 'PASS' }
        Write-ImdLine -Tag $tag -Text ($c.Category + ' (confidence ' + $c.Confidence + ')')
        foreach ($s in @($c.Supporting | Select-Object -First 3)) { Write-Host ('       + ' + $s) -ForegroundColor Gray }
        Write-Host ('       Next: ' + $c.NextAction) -ForegroundColor DarkCyan
    }
    if ($ShowPlan) {
        Write-Host ''
        Write-Host ' Remediation plan (nothing has been run):' -ForegroundColor Cyan
        foreach ($s in @($Run.Plan)) { Write-Host (('  Stage {0} [{1}] {2}' -f $s.Stage, $(if ($s.Eligible) { 'ELIGIBLE' } else { 'not eligible' }), $s.Title)) -ForegroundColor $(if ($s.Eligible) { 'White' } else { 'DarkGray' }) }
    }
}

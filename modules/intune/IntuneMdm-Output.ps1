# ============================================================================
# Component : IntuneMdm-Output
# Version   : 1.2.1
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Output folder, permissions, sanitizing, reports and ZIP.
#             Embedded unchanged into the launcher by tools/sync-components.mjs.
# ============================================================================
# ===========================================================================
# Output folder, permissions, sanitizing, reports and ZIP
# ===========================================================================
function Get-ImdOutputRoot {
    param([string]$Requested, $Context)
    if (-not [string]::IsNullOrEmpty($Requested)) { return $Requested }
    if ($Context.IsAdmin -or $Context.IsSystem) { return (Join-Path $env:ProgramData 'IntuneEnrollmentDiagnostics') }
    # A standard user cannot create a protected folder under ProgramData.
    return (Join-Path $env:LOCALAPPDATA 'IntuneEnrollmentDiagnostics')
}

function Get-ImdSanitizerLiterals {
    param([Parameter(Mandatory = $true)]$Run)
    $lits = New-Object System.Collections.Generic.List[string]
    $kinds = @{}
    $add = { param($v, $k) if (-not [string]::IsNullOrEmpty([string]$v)) { $t = ([string]$v).Trim(); $lits.Add($t); $kinds[$t] = $k } }
    $inv = $Run.Inventory
    if ($null -ne $inv) {
        & $add $inv.ComputerName 'COMPUTER'
        & $add $inv.SerialNumber 'SERIAL'
        if ($inv.Domain -and $inv.Domain -ne 'WORKGROUP') { & $add $inv.Domain 'DOMAIN'; & $add (([string]$inv.Domain).Split('.')[0]) 'DOMAIN' }
        if ($null -ne $inv.LocalAdministrators) { foreach ($m in @($inv.LocalAdministrators.Members)) { & $add (([string]$m) -replace '^.*[\\/]', '') 'ACCOUNT' } }
    }
    if ($null -ne $Run.Context) {
        foreach ($n in @($Run.Context.Identity, $Run.Context.InteractiveUser)) { if ($n) { & $add (([string]$n) -replace '^.*\\', '') 'ACCOUNT'; & $add (([string]$n) -replace '\\.*$', '') 'DOMAIN' } }
    }
    if ($null -ne $Run.Entra) {
        & $add (Get-ToolkitDsregField $Run.Entra 'TenantName') 'TENANT'
        & $add (Get-ToolkitDsregField $Run.Entra 'DomainName') 'DOMAIN'
    }
    if ($null -ne $Run.Domain) { & $add $Run.Domain.DcName 'DC'; & $add (([string]$Run.Domain.DcName).Split('.')[0]) 'DC' }
    if ($null -ne $Run.Autopilot) {
        & $add $Run.Autopilot.CloudAssignedTenantDomain 'TENANT'
        & $add $Run.Autopilot.CloudAssignedDeviceName 'COMPUTER'
    }
    # Generic words are never treated as identifiers.
    $skip = @('Administrator', 'Administrators', 'SYSTEM', 'NT AUTHORITY', 'BUILTIN', 'WORKGROUP', 'Domain Admins', 'Default', 'Public', 'LOCAL SERVICE', 'NETWORK SERVICE')
    $final = @($lits.ToArray() | Where-Object { $skip -notcontains $_ } | Select-Object -Unique)
    return [PSCustomObject]@{ Literals = $final; Kinds = $kinds }
}

# --- Before / after snapshot ---------------------------------------------------------------
function Get-ImdSnapshot {
    param([Parameter(Mandatory = $true)]$Evidence, [AllowEmptyCollection()]$Classifications = @(), [string]$Overall = '', [string]$Label = '')
    $intune = @($Evidence.Enrollments | Where-Object { $_.IsIntuneCandidate })
    $hr = Get-ImdHResultSets -Evidence $Evidence
    return [PSCustomObject]@{
        Label = $Label; Time = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); OverallStatus = $Overall
        JoinType = $Evidence.Join.JoinType; DeviceAuthStatus = $Evidence.Join.DeviceAuthStatus; AzureAdPrt = $Evidence.Join.AzureAdPrt
        MdmUrlPresent = (-not [string]::IsNullOrEmpty($Evidence.Join.MdmUrl))
        IntuneEnrollments = $intune.Count; CompleteEnrollments = @($intune | Where-Object { Test-ImdEnrollmentHealthy $_ }).Count
        OmadmAccounts = $Evidence.OmadmAccountCount; OrphanedTasks = @($Evidence.Tasks | Where-Object { $_.Orphaned }).Count
        CertificateOutcomes = @($Evidence.CertificateFindings | ForEach-Object { $_.Outcome } | Sort-Object -Unique)
        CurrentErrorCodes = @($hr.Current); ServiceCrashStatus = $Evidence.ServiceCrash.Status
        Categories = @($Classifications | ForEach-Object { $_.Category + ' (' + $_.Confidence + ')' })
    }
}

function Compare-ImdSnapshot {
    param($Before, $After)
    $changes = New-Object System.Collections.Generic.List[string]
    if ($null -eq $Before) { return @('No earlier snapshot to compare with.') }
    foreach ($p in @('OverallStatus', 'JoinType', 'DeviceAuthStatus', 'AzureAdPrt', 'MdmUrlPresent', 'IntuneEnrollments', 'CompleteEnrollments', 'OmadmAccounts', 'OrphanedTasks', 'ServiceCrashStatus')) {
        $b = [string](Get-ToolkitSafeProperty $Before $p '')
        $a = [string](Get-ToolkitSafeProperty $After $p '')
        if ($b -ne $a) { $changes.Add($p + ': ' + $b + ' -> ' + $a) }
    }
    foreach ($p in @('CertificateOutcomes', 'CurrentErrorCodes', 'Categories')) {
        $b = @(Get-ToolkitSafeProperty $Before $p @()) | ForEach-Object { [string]$_ }
        $a = @(Get-ToolkitSafeProperty $After $p @()) | ForEach-Object { [string]$_ }
        $gone = @($b | Where-Object { $a -notcontains $_ })
        $new = @($a | Where-Object { $b -notcontains $_ })
        if ($gone.Count -gt 0) { $changes.Add($p + ' no longer present: ' + ($gone -join '; ')) }
        if ($new.Count -gt 0) { $changes.Add($p + ' new: ' + ($new -join '; ')) }
    }
    if ($changes.Count -eq 0) { $changes.Add('No change in the tracked values.') }
    return @($changes.ToArray())
}

function Find-ImdPreviousFindings {
    param([string]$Root, [string]$CurrentDir)
    try {
        $dirs = @(Get-ChildItem -LiteralPath $Root -Directory -ErrorAction Stop | Where-Object { $_.FullName -ne $CurrentDir -and $_.Name -match '^\d{8}_\d{6}$' } | Sort-Object Name -Descending)
        foreach ($d in $dirs) {
            $f = Join-Path $d.FullName 'Findings.json'
            if (Test-Path -LiteralPath $f) { return $f }
        }
    } catch {}
    return ''
}

function Read-ImdBaselineSnapshot {
    param([string]$Path)
    if ([string]::IsNullOrEmpty($Path) -or -not (Test-Path -LiteralPath $Path)) { return $null }
    try {
        $j = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json
        $snap = Get-ToolkitSafeProperty $j 'Snapshot' $null
        if ($null -ne $snap) { return $snap }
    } catch { Add-ImdRunNote -Text ('Baseline could not be read: ' + $_.Exception.Message) }
    return $null
}

# --- Text reports -------------------------------------------------------------------------------
function Format-ImdClassificationText {
    param([AllowEmptyCollection()]$Classifications)
    $sb = New-Object System.Text.StringBuilder
    $i = 0
    foreach ($c in @($Classifications)) {
        $i++
        [void]$sb.AppendLine(('{0}. {1}  [confidence {2}, risk {3}]' -f $i, $c.Category, $c.Confidence, $c.Risk))
        foreach ($s in @($c.Supporting)) { [void]$sb.AppendLine('     + ' + $s) }
        foreach ($s in @($c.Contradictory)) { [void]$sb.AppendLine('     - ' + $s) }
        [void]$sb.AppendLine('     Next action          : ' + $c.NextAction)
        [void]$sb.AppendLine('     Automatic remediation: ' + $c.AutomaticRemediation)
    }
    if ($i -eq 0) { [void]$sb.AppendLine('   (none)') }
    return $sb.ToString()
}

function Format-ImdPlanText {
    param([AllowEmptyCollection()]$Plan)
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('REMEDIATION PLAN (ordered by increasing risk)')
    [void]$sb.AppendLine('Nothing in this plan has been run. Repair mode runs an eligible step only with its')
    [void]$sb.AppendLine('-Allow switch, after -WhatIf / -Confirm, and after the typed confirmation word.')
    [void]$sb.AppendLine('')
    foreach ($s in @($Plan)) {
        $state = 'NOT ELIGIBLE'; if ($s.Eligible) { $state = 'ELIGIBLE' }
        [void]$sb.AppendLine(('Stage {0} - {1}  [{2}, risk {3}]' -f $s.Stage, $s.Title, $state, $s.Risk))
        [void]$sb.AppendLine('   Why : ' + $s.Reason)
        if ($s.Gate) { [void]$sb.AppendLine('   Gate: ' + $s.Gate + ' and typed word ' + $s.Word) }
        foreach ($m in @($s.Manual)) { [void]$sb.AppendLine('   * ' + $m) }
        [void]$sb.AppendLine('')
    }
    [void]$sb.AppendLine('Never done by this tool: dsregcmd /leave, leaving or rejoining the domain, deleting')
    [void]$sb.AppendLine('enrollment keys, scheduled tasks, certificates, cloud records or user profiles, clearing')
    [void]$sb.AppendLine('the TPM, changing private key permissions, disabling security software, or resetting Windows.')
    return $sb.ToString()
}

function Format-ImdEntraText {
    param($Entra, $Context)
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('dsregcmd /status')
    [void]$sb.AppendLine('Run context : ' + $Context.ContextKind + ' (' + $Context.Identity + ')')
    [void]$sb.AppendLine('Join type   : ' + $Entra.JoinType)
    foreach ($n in @($Entra.Notes)) { [void]$sb.AppendLine('Note        : ' + $n) }
    [void]$sb.AppendLine('')
    foreach ($l in @($Entra.RawOutput)) { [void]$sb.AppendLine([string]$l) }
    return $sb.ToString()
}

function Format-ImdSummaryText {
    param([Parameter(Mandatory = $true)]$Run)
    $e = $Run.Evidence
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine($script:ImdToolName + ' ' + $script:ImdToolVersion)
    [void]$sb.AppendLine('Mode         : ' + $Run.Mode + $(if ($script:ImdWhatIf) { ' (WhatIf)' } else { '' }))
    [void]$sb.AppendLine('Device type  : ' + $Run.DeviceType.Chosen + ' (detected ' + $Run.DeviceType.Detected + ', ' + $Run.DeviceType.Source + ')')
    [void]$sb.AppendLine('Run context  : ' + $Run.Context.ContextKind + $(if ($Run.Context.IsSystem) { ' - user sign-in state (PRT) is not visible from SYSTEM' } else { '' }))
    [void]$sb.AppendLine('Started      : ' + $Run.Started)
    [void]$sb.AppendLine('Output       : ' + $Run.OutputDir)
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('OVERALL STATUS: ' + $Run.Overall)
    if ($null -ne $Run.Verdict) {
        [void]$sb.AppendLine('RECOVERY      : ' + $Run.Verdict.Verdict)
        [void]$sb.AppendLine('COMPLIANCE    : ' + $Run.Verdict.Compliance + ' (' + $Run.Verdict.ComplianceNote + ')')
    }
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('Key facts')
    [void]$sb.AppendLine('  Join type          : ' + $e.Join.JoinType + ' | DeviceAuthStatus ' + $(if ($e.Join.DeviceAuthStatus) { $e.Join.DeviceAuthStatus } else { '(not shown)' }))
    [void]$sb.AppendLine('  MDM URL            : ' + $(if ($e.Join.MdmUrl) { 'present' } else { 'EMPTY' }))
    $intune = @($e.Enrollments | Where-Object { $_.IsIntuneCandidate })
    [void]$sb.AppendLine('  Intune enrollments : ' + $intune.Count + ' (complete: ' + @($intune | Where-Object { Test-ImdEnrollmentHealthy $_ }).Count + ') | OMADM accounts ' + $e.OmadmAccountCount)
    [void]$sb.AppendLine('  EnterpriseMgmt     : ' + @($e.Tasks).Count + ' task(s), ' + @($e.Tasks | Where-Object { $_.Orphaned }).Count + ' orphaned')
    $hr = Get-ImdHResultSets -Evidence $e
    [void]$sb.AppendLine('  Current errors     : ' + $(if (@($hr.Current).Count -gt 0) { Format-ToolkitHResultList $hr.Current } else { 'none' }))
    [void]$sb.AppendLine('  Historical errors  : ' + $(if (@($hr.Historical).Count -gt 0) { (Format-ToolkitHResultList $hr.Historical) + ' (not used for repair)' } else { 'none' }))
    [void]$sb.AppendLine('  DmEnrollmentSvc    : crashes ' + $e.ServiceCrash.Count + ' (' + $e.ServiceCrash.Status + ')')
    if ($e.Network.Tested) { [void]$sb.AppendLine('  Network            : ' + $(if ($e.Network.AllRequiredOk) { 'all tested endpoints reachable' } else { 'FAILED: ' + (@($e.Network.Failures) -join ', ') })) }
    if ($e.Domain.Applicable) { [void]$sb.AppendLine('  Domain             : secure channel ' + $e.Domain.SecureChannel + ', time offset ' + $(if ($null -ne $e.Domain.TimeOffsetSeconds) { [string]$e.Domain.TimeOffsetSeconds + ' s' } else { 'unknown' }) + ', hybrid join ' + $e.Domain.HybridJoin) }
    if ($null -ne $Run.Extended) {
        $xe = $Run.Extended
        if ($null -ne $xe.Edition) { [void]$sb.AppendLine('  Edition            : ' + $xe.Edition.EditionId + ' | activation ' + $xe.Edition.LicenseStatus + $(if ($xe.Edition.IsHome) { ' | HOME: Entra join not supported' } else { '' })) }
        if ($null -ne $xe.MdmPolicy) { [void]$sb.AppendLine('  MDM policies       : ' + @($xe.MdmPolicy.Areas).Count + ' area(s), ' + $xe.MdmPolicy.ProviderCount + ' provider(s)' + $(if ($xe.MdmPolicy.DisableRegistration -eq '1') { ' | MDM enrollment DISABLED by Group Policy' } else { '' }) + $(if ($xe.MdmPolicy.MdmWinsOverGp) { ' | MDMWinsOverGP ' + $xe.MdmPolicy.MdmWinsOverGp } else { '' })) }
        if ($null -ne $xe.Ime) { [void]$sb.AppendLine('  Intune Mgmt Ext.   : ' + $(if ($xe.Ime.Installed) { 'installed' } else { 'not installed' }) + ' | Win32 apps ' + $xe.Ime.Win32AppCount + ' (failed ' + $xe.Ime.Win32AppFailures + ') | scripts ' + $xe.Ime.ScriptPolicies + ' (failed ' + $xe.Ime.ScriptFailures + ')') }
        if ($null -ne $xe.CoManagement) { [void]$sb.AppendLine('  Co-management      : ' + $(if ($xe.CoManagement.ClientInstalled) { 'Configuration Manager client ' + $xe.CoManagement.ClientVersion + ' site ' + $xe.CoManagement.SiteCode } else { 'no Configuration Manager client' })) }
        if ($null -ne $xe.GroupPolicy) { [void]$sb.AppendLine('  Group Policy       : site ' + $xe.GroupPolicy.Site + ' | errors (7 days) ' + $xe.GroupPolicy.Errors + ' | last completed ' + $xe.GroupPolicy.LastCompleted) }
    }
    [void]$sb.AppendLine('  Cloud record       : ' + $(if ($null -ne $e.Cloud) { [string](Get-ToolkitSafeProperty $e.Cloud 'Verdict' '') } else { 'not verified (run -Mode Graph on an admin workstation)' }))
    [void]$sb.AppendLine('')
    if ($null -ne $Run.Coverage) {
        foreach ($l in @(Format-ToolkitCoverageText -Coverage $Run.Coverage)) { [void]$sb.AppendLine($l) }
        [void]$sb.AppendLine('')
    }
    [void]$sb.AppendLine('Findings')
    [void]$sb.Append((Format-ImdClassificationText -Classifications $Run.Classifications))
    if ($null -ne $Run.Repair) {
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('Repair: attempted ' + $Run.Repair.Attempted + ', succeeded ' + $Run.Repair.Succeeded + ', failed ' + $Run.Repair.Failed + ', skipped ' + $Run.Repair.Skipped)
        foreach ($s in @($Run.Repair.Steps)) { [void]$sb.AppendLine('  Stage ' + $s.Stage + ' ' + $s.Title + ': ' + $s.Result + $(if ($s.Detail) { ' - ' + $s.Detail } else { '' })) }
    }
    if ($null -ne $Run.Verdict) {
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('Success criteria')
        foreach ($c in @($Run.Verdict.Criteria)) { [void]$sb.AppendLine(('  [{0}] {1}{2}' -f $c.State, $c.Criterion, $(if ($c.Detail) { ' - ' + $c.Detail } else { '' }))) }
    }
    if (@($Run.BeforeAfterChanges).Count -gt 0) {
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('Before and after')
        foreach ($c in @($Run.BeforeAfterChanges)) { [void]$sb.AppendLine('  ' + $c) }
    }
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('Exit code: ' + $Run.ExitCode + ' (' + (Get-ImdExitCodeText $Run.ExitCode) + ')')
    return $sb.ToString()
}

function Get-ImdExitCodeText {
    param([int]$Code)
    switch ($Code) {
        0 { return 'healthy or warnings only' }
        1 { return 'script error, not elevated where required, or cancelled' }
        2 { return 'critical finding' }
        3 { return 'local recovery - cloud verification required' }
        4 { return 'insufficient evidence' }
        5 { return 'repair attempted and failed' }
        default { return 'unknown' }
    }
}

# --- AI report ---------------------------------------------------------------------------------
$script:ImdAiInstructions = @'
[AI_INSTRUCTIONS]
ROLE: Senior Microsoft Intune and Windows endpoint engineer. Diagnose THIS PC's MDM
enrollment from THIS report only. Be exact, brief and evidence-based. Write for a
technician who will act on your answer.

1. CURRENT OR HISTORICAL? (check before recommending anything)
   - Event logs keep weeks of history. An entry here does NOT mean the problem exists
     today. Every event signature has a Status:
       NEW        written during this run: the strongest current evidence.
       ONGOING    seen in the last 2 days, on 2+ days or 3+ times: current.
       RECENT     seen in the last 2 days once or in one burst: may be current.
       QUIET      last seen 2-7 days ago: has not recurred; verify first.
       HISTORICAL last seen over 7 days ago: history only.
   - Use "Current error codes" for diagnosis. "Historical error codes" are context
     only: never base a repair on them.
   - A problem that stopped after a later Windows update, a re-enrollment or a
     restart and has not recurred is RESOLVED. Say so and recommend no fix.
   - Registry values, Autopilot values and MDM diagnostic CAB identifiers can be
     left over from an earlier enrollment. Treat them as historical until they match
     the current cloud record (Graph mode results).

2. CONTEXT RULES
   - "Run context: SYSTEM" means dsregcmd user fields (AzureAdPrt, NgcSet,
     WamDefaultSet) describe SYSTEM, not the user. AzureAdPrt=NO there is NOT a
     user sign-in failure.
   - An empty MdmUrl on an Entra joined device means MDM is not configured for the
     tenant or the user is outside the MDM user scope (Microsoft Learn). That is an
     administrator fix, not a device repair.
   - DeviceAuthStatus "FAILED. Device is either disabled or deleted" points to the
     device object in Microsoft Entra ID. "FAILED. ERROR" usually means the test could
     not reach Entra ID: check the network section first.
   - Not every GUID under HKLM\SOFTWARE\Microsoft\Enrollments is an Intune
     enrollment. Two Intune-related certificates are not, by themselves, proof of a
     duplicate enrollment.
   - A stopped DmEnrollmentSvc is normal (manual or trigger start). Only crashes that
     are current, or a disabled or missing service, matter.
   - Compliance is separate from enrollment. A healthy enrollment can show
     "not evaluated" or "in grace period" for some time.
   - SECTION O lists every check that was skipped, partial, denied or failed in
     this run context. A missing value there is UNKNOWN, not absent: never conclude
     that a key, certificate, task or app does not exist when its check was not
     fully collected. Say which context would collect it (elevated, SYSTEM, or the
     signed-in user) instead.
   - Win32 app, script or MSI failures (SECTION N) are deployment problems, not
     enrollment failures, and are never a reason to re-enroll.

3. REPAIR GATE
   - Recommend DISM /RestoreHealth or SFC /scannow ONLY when this report shows current
     component damage (DISM CheckHealth "Repairable", SFC /VERIFYONLY "ViolationsFound"
     or an invalid signature on a management binary). Never as a general health check,
     "just in case", or for enrollment, sign-in, network or Company Portal problems.
   - Recommend a Company Portal reset only when the MDM enrollment is healthy and it
     runs in the intended user's own context.
   - Recommend an enrollment retry only when the plan marks Stage 4 ELIGIBLE. Respect
     the retry limit (1 per run, 3 per 24 hours). If retries keep failing with the
     same code, stop and escalate instead of retrying again.
   - Licensing, MDM user scope, enrollment restrictions, device limits and Autopilot
     profile assignment are fixed by an administrator in the Intune admin center or
     Microsoft Entra admin center, not on the PC.
   - Who fixes which code (Microsoft Learn): 0x80180018 (license), 0x80180014 and
     0x80180003 (Windows MDM blocked or user not authorized), 0x80180013 (device
     limit), 0x80180026 and 0x8018002B (MDM scope or policy), Autopilot
     codes 0xC1036501, 0x80070774 and 0x801C03F3 = administrator. TPM codes
     0x801C03EA, 0x81039001, 0x81039023, 0x81039024, 0x800705B4 and 0x80070490 = the
     PC: a physical TPM 2.0, the PC maker's firmware and the latest cumulative update.
     Any code not listed here or in the report: say "unknown" and point to the
     Microsoft Learn page "Troubleshooting Windows device enrollment problems in
     Intune". Never guess a meaning, and never quote Autopilot known issues from
     memory (that page changes often).
   - DeviceManagement-Enterprise-Diagnostics-Provider Admin: event 76 = automatic
     enrollment failed (the error code is in the text), 75 = succeeded; neither =
     it never started. Task Scheduler event 102 only means the task finished.
   - "Windows failed to apply the MDM Policy settings" after gpupdate on an enrolled
     hybrid joined PC is expected and is not a fault.

4. NEVER RECOMMEND
   - dsregcmd /leave, leaving or rejoining Microsoft Entra ID, or leaving or rejoining
     the Active Directory domain.
   - Deleting enrollment registry keys, EnterpriseMgmt scheduled tasks, certificates,
     OMADM accounts, Intune or Entra device records, or user profiles.
   - Clearing the TPM, changing private key permissions, disabling antivirus, the
     firewall, the proxy or TLS inspection on the PC.
   - Third-party "cleanup" scripts or registry hacks.
   - Autopilot Reset, Wipe, Fresh Start or Reset this PC, unless every supported
     recovery has failed; then list them as manual options with their data-loss
     impact and the prerequisites (second admin access path, user data backup,
     BitLocker recovery key available).

5. ANSWER FORMAT
   A. One-line verdict (healthy / needs administrator action / needs device repair /
      insufficient evidence), naming the strongest current evidence.
   B. Root cause, with the evidence lines you used and whether each is current.
   C. Steps in order: administrator portal checks first, then device steps that the
      plan marks ELIGIBLE, with the exact tool switch (for example -Mode Repair
      -AllowEnrollmentRetry).
   D. How to verify: -Mode Verify, Graph mode, and what "LOCAL RECOVERY - CLOUD
      VERIFICATION REQUIRED" means (the cloud record was not checked).
   E. Ignore list: historical or unrelated items, with one reason each.
   - Identifiers in this report are tokens (<GUID-1>, <USER-1>, ...). The same token
     is the same value everywhere in the report. Never ask for the real values.
'@

function Format-ImdAiReport {
    param([Parameter(Mandatory = $true)]$Run)
    $e = $Run.Evidence
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('INTUNE / MDM ENROLLMENT DIAGNOSTIC - AI REPORT')
    [void]$sb.AppendLine('Paste this whole file into your AI assistant and describe the symptom.')
    [void]$sb.AppendLine('Identifiers were replaced with tokens before this file was written.')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine($script:ImdAiInstructions)
    [void]$sb.AppendLine('[DATA]')
    [void]$sb.AppendLine('T_now: ' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss zzz') + ' | Last boot: ' + $Run.Inventory.LastBoot + ' | Tool ' + $script:ImdToolVersion + ' | Mode ' + $Run.Mode)
    [void]$sb.AppendLine('')
    [void]$sb.Append((Format-ImdSummaryText -Run $Run))
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('SECTION A - System')
    $os = $Run.Inventory.Os
    [void]$sb.AppendLine('  OS: ' + [string](Get-ToolkitSafeProperty $os 'Summary' 'unknown'))
    [void]$sb.AppendLine('  Model: ' + $Run.Inventory.Manufacturer + ' ' + $Run.Inventory.Model + ' | BIOS ' + $Run.Inventory.BiosVersion)
    [void]$sb.AppendLine('  Pending restart: ' + $e.PendingReboot + ' | TPM present ' + $Run.Inventory.Tpm.Present + ', ready ' + $Run.Inventory.Tpm.Ready + ' | Time source ' + $Run.Inventory.TimeSync.Source)
    [void]$sb.AppendLine('SECTION B - dsregcmd (context ' + $Run.Context.ContextKind + ')')
    foreach ($k in @('AzureAdJoined', 'DomainJoined', 'EnterpriseJoined', 'DeviceAuthStatus', 'TpmProtected', 'KeySignTest', 'TenantId', 'DeviceId', 'MdmUrl', 'MdmComplianceUrl', 'AzureAdPrt', 'AzureAdPrtUpdateTime', 'WorkplaceJoined', 'Attempt Status', 'Server Error Code', 'Error Phase', 'Client ErrorCode', 'Server ErrorCode')) {
        $v = Get-ToolkitDsregField $Run.Entra $k
        if ($v) { [void]$sb.AppendLine('  ' + $k + ': ' + $v) }
    }
    [void]$sb.AppendLine('SECTION C - Enrollments (HKLM\SOFTWARE\Microsoft\Enrollments)')
    foreach ($r in @($e.Enrollments)) {
        [void]$sb.AppendLine(('  {0} Intune={1} State={2} Type={3} Provider={4} Cert={5} Store={6} Key={7}/{8} Expired={9} OMADM={10} Tasks={11} Lifecycle={12}' -f $r.EnrollmentId, $r.IsIntuneCandidate, $r.EnrollmentState, $r.EnrollmentType, $r.ProviderID, $r.CertFound, $r.CertStore, $r.CertHasPrivateKey, $r.CertKeyAccessible, $r.CertExpired, $r.HasOmadmAccount, $r.TaskCount, (@($r.LifecycleNotificationHResult, $r.LifecycleNotificationLastFailure) | Where-Object { $_ }) -join ','))
    }
    foreach ($c in @($e.CertificateFindings)) { [void]$sb.AppendLine('  Certificate: ' + $c.EnrollmentId + ' ' + $c.Outcome + ' - ' + $c.Detail) }
    [void]$sb.AppendLine('SECTION D - EnterpriseMgmt scheduled tasks')
    foreach ($t in @($e.Tasks)) { [void]$sb.AppendLine(('  {0}{1} Role={2} State={3} Last={4} {5} Orphaned={6} {7}' -f $t.TaskPath, $t.TaskName, $t.Role, $t.State, $t.LastRunTime, $t.LastTaskResultHex, $t.Orphaned, $t.MissingComponent)) }
    [void]$sb.AppendLine('SECTION E - Services')
    foreach ($s in @($e.Services)) { [void]$sb.AppendLine('  ' + $s.Name + ': ' + $s.State + ' / ' + $s.StartMode + ' - ' + $s.Assessment) }
    [void]$sb.AppendLine('SECTION F - Event signatures (provider + ID, newest first)')
    foreach ($s in @($e.EventSignatures | Select-Object -First 60)) {
        [void]$sb.AppendLine(('  [{0}] {1} {2} x{3} last {4} first {5} - {6} {7}' -f $s.Status, $s.Provider, $s.Id, $s.Count, $s.LastSeen, $s.FirstSeen, $s.Meaning, $(if (@($s.HResults).Count -gt 0) { '(' + (Format-ToolkitHResultList @($s.HResults)) + ')' } else { '' })))
    }
    [void]$sb.AppendLine('SECTION G - Autopilot and ESP')
    if ($null -ne $Run.Autopilot) {
        [void]$sb.AppendLine('  Profile cached: ' + $Run.Autopilot.ProfilePresent + ' | Forced enrollment: ' + $Run.Autopilot.CloudAssignedForcedEnrollment + ' | ESP app errors: ' + @($Run.Autopilot.EspAppErrors).Count + ' | Device preparation error: ' + $Run.Autopilot.EspDevicePreparationError)
    }
    if ($null -ne $Run.CabEvidence) { foreach ($i in @($Run.CabEvidence.Identifiers | Select-Object -First 40)) { [void]$sb.AppendLine('  CAB (historical): ' + $i.Name + '=' + $i.Value) } }
    [void]$sb.AppendLine('SECTION H - Company Portal')
    if ($null -ne $Run.CompanyPortal) { [void]$sb.AppendLine('  Installed: ' + $Run.CompanyPortal.Installed + ' ' + $Run.CompanyPortal.Version + ' | for intended user: ' + $Run.CompanyPortal.InstalledForIntendedUser + ' | provisioned: ' + $Run.CompanyPortal.Provisioned) }
    [void]$sb.AppendLine('SECTION I - Network')
    if ($null -ne $Run.Network) {
        foreach ($n in @($Run.Network.Endpoints)) { [void]$sb.AppendLine('  ' + $n.Host + ':' + $n.Port + ' ' + $n.FailedStage + ' (DNS ' + $n.Dns + ', TCP ' + $n.Tcp + ', TLS ' + $n.Tls + ', HTTP ' + $n.Http + ')') }
        [void]$sb.AppendLine('  Proxy: ' + (ConvertTo-ImdJson $Run.Network.Proxy 3).Replace([Environment]::NewLine, ' '))
    } else { [void]$sb.AppendLine('  Not tested.') }
    [void]$sb.AppendLine('SECTION J - Windows components')
    if ($null -ne $Run.Components) {
        [void]$sb.AppendLine('  DISM CheckHealth: ' + $Run.Components.DismCheckHealth + ' | SFC VerifyOnly: ' + $Run.Components.SfcVerify + ' (' + $Run.Components.SfcReason + ')')
        foreach ($b in @($Run.Components.Binaries)) { [void]$sb.AppendLine('  ' + $b.File + ' ' + $b.FileVersion + ' signature ' + $b.Signature) }
        foreach ($u in @($Run.Components.FailedUpdates)) { [void]$sb.AppendLine('  Failed update: ' + $u.Date + ' ' + $u.KB + ' ' + $u.HResult) }
    }
    if ($e.Domain.Applicable -and $null -ne $Run.Domain) {
        [void]$sb.AppendLine('SECTION K - Active Directory domain')
        [void]$sb.AppendLine('  DC reachable: ' + $Run.Domain.DcReachable + ' | Secure channel: ' + $Run.Domain.SecureChannel + ' | Time offset: ' + $Run.Domain.TimeOffsetSeconds + ' s | MDM policy: ' + $Run.Domain.MdmPolicyFromGp + ' | Hybrid join: ' + $Run.Domain.HybridJoin)
        foreach ($k in $Run.Domain.HybridDiagnostics.Keys) { [void]$sb.AppendLine('  ' + $k + ': ' + $Run.Domain.HybridDiagnostics[$k]) }
        [void]$sb.AppendLine('  Co-management client: ' + $Run.Domain.CoManagement.ClientInstalled + ' | log: ' + $Run.Domain.CoManagement.LogPresent)
    }
    [void]$sb.AppendLine('SECTION L - Remediation plan')
    foreach ($s in @($Run.Plan)) { [void]$sb.AppendLine(('  Stage {0} {1}: {2} - {3}' -f $s.Stage, $s.Title, $(if ($s.Eligible) { 'ELIGIBLE' } else { 'NOT ELIGIBLE' }), $s.Reason)) }
    if ($null -ne $Run.Extended) {
        $xe = $Run.Extended
        [void]$sb.AppendLine('SECTION N - Extended management inventory')
        if ($null -ne $xe.Edition) { [void]$sb.AppendLine('  Edition: ' + $xe.Edition.EditionId + ' (' + $xe.Edition.Caption + ') | activation ' + $xe.Edition.LicenseStatus + ' | Entra join supported ' + $xe.Edition.EntraJoinSupported) }
        if ($null -ne $xe.EntraRegistry) {
            foreach ($r in @($xe.EntraRegistry.TenantInfo | Where-Object { $_.ValueName -match '^(DisplayName|MdmEnrollmentUrl|MdmTermsOfUseUrl|MdmComplianceUrl)$' })) { [void]$sb.AppendLine('  CloudDomainJoin TenantInfo ' + $r.ValueName + ': ' + $r.ValueData) }
            foreach ($k in @($xe.EntraRegistry.HybridScp.Keys)) { [void]$sb.AppendLine('  Hybrid SCP (CDJ\AAD) ' + $k + ': ' + $xe.EntraRegistry.HybridScp[$k]) }
        }
        if ($null -ne $xe.DeviceRegistrationTasks) { foreach ($t in @($xe.DeviceRegistrationTasks.Tasks)) { [void]$sb.AppendLine('  Workplace Join task ' + $t.TaskName + ': ' + $t.State + ', last ' + $t.LastRunTime + ' ' + $t.LastTaskResultHex) } }
        if ($null -ne $xe.MdmPolicy) {
            [void]$sb.AppendLine('  MDM policy areas: ' + (@($xe.MdmPolicy.Areas | ForEach-Object { $_.Area + '(' + $_.Settings + ')' }) -join ', '))
            [void]$sb.AppendLine('  MDM Group Policy: ' + (ConvertTo-ImdJson $xe.MdmPolicy.GpoMdm 2).Replace([Environment]::NewLine, ' ') + ' | MDMWinsOverGP ' + $xe.MdmPolicy.MdmWinsOverGp)
        }
        if ($null -ne $xe.Ime) {
            foreach ($a in @($xe.Ime.Win32Apps | Where-Object { $_.ErrorCode } | Select-Object -First 30)) { [void]$sb.AppendLine('  Win32 app ' + $a.App + ': enforcement ' + $a.EnforcementState + ' ' + $a.ErrorName) }
            foreach ($l in @($xe.Ime.ErrorLines | Select-Object -Last 30)) { [void]$sb.AppendLine('  IME log: ' + $l) }
        }
        if ($null -ne $xe.MsiLob) { foreach ($a in @($xe.MsiLob.Apps | Where-Object { $_.LastError })) { [void]$sb.AppendLine('  MSI LOB ' + $a.ProductCode + ': status ' + $a.Status + ' ' + $a.LastErrorName) } }
        if ($null -ne $xe.CoManagement) { [void]$sb.AppendLine('  Configuration Manager client: ' + $xe.CoManagement.ClientInstalled + ' ' + $xe.CoManagement.ClientVersion + ' site ' + $xe.CoManagement.SiteCode) }
        foreach ($w in @($xe.MdmWmiBridge)) { [void]$sb.AppendLine('  WMI ' + $w.Class + ': ' + (ConvertTo-ImdJson $w.Properties 2).Replace([Environment]::NewLine, ' ')) }
        if ($null -ne $xe.Security) {
            if ($null -ne $xe.Security.Defender) { [void]$sb.AppendLine('  Defender: mode ' + $xe.Security.Defender.AMRunningMode + ', real-time ' + $xe.Security.Defender.RealTimeProtectionEnabled + ', tamper protected ' + $xe.Security.Defender.IsTamperProtected + ', signatures ' + $xe.Security.Defender.SignatureAgeDays + ' day(s) old') }
            [void]$sb.AppendLine('  Firewall: ' + (@($xe.Security.Firewall | ForEach-Object { $_.Profile + '=' + $_.Enabled }) -join ', '))
        }
        if ($null -ne $xe.GroupPolicy) { [void]$sb.AppendLine('  Group Policy: site ' + $xe.GroupPolicy.Site + ' | errors ' + $xe.GroupPolicy.Errors + ' warnings ' + $xe.GroupPolicy.Warnings + ' | last error ' + $xe.GroupPolicy.LastError + ' | last completed ' + $xe.GroupPolicy.LastCompleted) }
        if ($null -ne $xe.UserWorkAccounts) { [void]$sb.AppendLine('  Work or school accounts (this user): ' + $xe.UserWorkAccounts.Count) }
    }
    if ($null -ne $Run.Coverage) {
        [void]$sb.AppendLine('SECTION O - What was not collected (answer only from what was collected)')
        foreach ($l in @(Format-ToolkitCoverageText -Coverage $Run.Coverage)) { [void]$sb.AppendLine('  ' + $l) }
    }
    if (@($script:ImdRunNotes).Count -gt 0) {
        [void]$sb.AppendLine('SECTION M - Run notes')
        foreach ($n in @($script:ImdRunNotes | Where-Object { $_ -match '^\[(WARN|FAIL|ERROR|SKIP)\]' } | Select-Object -First 80)) { [void]$sb.AppendLine('  ' + $n) }
    }
    return $sb.ToString()
}

# --- HTML report -------------------------------------------------------------------------------
function ConvertTo-ImdHtml {
    param([AllowEmptyString()][string]$Text)
    if ($null -eq $Text) { return '' }
    return [System.Net.WebUtility]::HtmlEncode($Text)
}

function Format-ImdHtmlReport {
    param([Parameter(Mandatory = $true)]$Run)
    $h = { param($t) ConvertTo-ImdHtml ([string]$t) }
    $cls = 'ok'
    if ($Run.Overall -eq 'CRITICAL') { $cls = 'bad' } elseif ($Run.Overall -ne 'HEALTHY') { $cls = 'warn' }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">')
    [void]$sb.AppendLine('<title>Intune MDM Diagnostic Report</title><style>')
    [void]$sb.AppendLine('body{font-family:Segoe UI,Arial,sans-serif;margin:24px;color:#1b1b1b;background:#fff}h1{font-size:22px}h2{font-size:17px;margin-top:28px;border-bottom:1px solid #ddd;padding-bottom:4px}')
    [void]$sb.AppendLine('table{border-collapse:collapse;width:100%;font-size:13px}th,td{border:1px solid #ddd;padding:5px 7px;text-align:left;vertical-align:top}th{background:#f3f3f3}')
    [void]$sb.AppendLine('.banner{padding:12px 16px;border-radius:6px;font-weight:600;margin:12px 0}.ok{background:#e7f4e8;color:#185c1f}.warn{background:#fff4ce;color:#5c4400}.bad{background:#fde7e9;color:#8a1c24}')
    [void]$sb.AppendLine('.muted{color:#666;font-size:12px}ul{margin:4px 0 4px 18px;padding:0}</style></head><body>')
    [void]$sb.AppendLine('<h1>' + (& $h $script:ImdToolName) + ' ' + (& $h $script:ImdToolVersion) + '</h1>')
    [void]$sb.AppendLine('<p class="muted">Mode ' + (& $h $Run.Mode) + ' | Device type ' + (& $h $Run.DeviceType.Chosen) + ' | Run context ' + (& $h $Run.Context.ContextKind) + ' | ' + (& $h $Run.Started) + '</p>')
    [void]$sb.AppendLine('<div class="banner ' + $cls + '">Overall status: ' + (& $h $Run.Overall) + $(if ($null -ne $Run.Verdict) { '<br>Recovery: ' + (& $h $Run.Verdict.Verdict) + '<br>Compliance: ' + (& $h $Run.Verdict.Compliance) } else { '' }) + '</div>')
    [void]$sb.AppendLine('<h2>Findings</h2><table><tr><th>Category</th><th>Confidence</th><th>Supporting evidence</th><th>Contradictory evidence</th><th>Next action</th><th>Risk</th><th>Automatic remediation</th></tr>')
    foreach ($c in @($Run.Classifications)) {
        $sup = '<ul>' + (@($c.Supporting | ForEach-Object { '<li>' + (& $h $_) + '</li>' }) -join '') + '</ul>'
        $con = '<ul>' + (@($c.Contradictory | ForEach-Object { '<li>' + (& $h $_) + '</li>' }) -join '') + '</ul>'
        [void]$sb.AppendLine('<tr><td>' + (& $h $c.Category) + '</td><td>' + (& $h $c.Confidence) + '</td><td>' + $sup + '</td><td>' + $con + '</td><td>' + (& $h $c.NextAction) + '</td><td>' + (& $h $c.Risk) + '</td><td>' + (& $h $c.AutomaticRemediation) + '</td></tr>')
    }
    [void]$sb.AppendLine('</table>')
    if ($null -ne $Run.Verdict) {
        [void]$sb.AppendLine('<h2>Success criteria</h2><table><tr><th>Criterion</th><th>State</th><th>Detail</th></tr>')
        foreach ($c in @($Run.Verdict.Criteria)) { [void]$sb.AppendLine('<tr><td>' + (& $h $c.Criterion) + '</td><td>' + (& $h $c.State) + '</td><td>' + (& $h $c.Detail) + '</td></tr>') }
        [void]$sb.AppendLine('</table>')
    }
    [void]$sb.AppendLine('<h2>Remediation plan</h2><table><tr><th>Stage</th><th>Step</th><th>Eligible</th><th>Why</th><th>Gate</th></tr>')
    foreach ($s in @($Run.Plan)) {
        $man = ''; if (@($s.Manual).Count -gt 0) { $man = '<ul>' + (@($s.Manual | ForEach-Object { '<li>' + (& $h $_) + '</li>' }) -join '') + '</ul>' }
        [void]$sb.AppendLine('<tr><td>' + $s.Stage + '</td><td>' + (& $h $s.Title) + $man + '</td><td>' + $(if ($s.Eligible) { 'Yes' } else { 'No' }) + '</td><td>' + (& $h $s.Reason) + '</td><td>' + (& $h ($s.Gate + $(if ($s.Word) { ' + typed ' + $s.Word } else { '' }))) + '</td></tr>')
    }
    [void]$sb.AppendLine('</table>')
    if ($null -ne $Run.Repair) {
        [void]$sb.AppendLine('<h2>Repair actions</h2><table><tr><th>Stage</th><th>Step</th><th>Result</th><th>Detail</th></tr>')
        foreach ($s in @($Run.Repair.Steps)) { [void]$sb.AppendLine('<tr><td>' + $s.Stage + '</td><td>' + (& $h $s.Title) + '</td><td>' + (& $h $s.Result) + '</td><td>' + (& $h $s.Detail) + '</td></tr>') }
        [void]$sb.AppendLine('</table>')
    }
    if (@($Run.BeforeAfterChanges).Count -gt 0) {
        [void]$sb.AppendLine('<h2>Before and after</h2><ul>' + (@($Run.BeforeAfterChanges | ForEach-Object { '<li>' + (& $h $_) + '</li>' }) -join '') + '</ul>')
    }
    if ($null -ne $Run.Coverage) {
        $cs = Get-ToolkitCoverageSummary -Coverage $Run.Coverage
        [void]$sb.AppendLine('<h2>Collection coverage</h2><p class="muted">' + $cs.Collected + ' collected, ' + $cs.Partial + ' partial, ' + $cs.Skipped + ' skipped, ' + $cs.AccessDenied + ' access denied, ' + $cs.Failed + ' failed. Run context: ' + (& $h $Run.Context.ContextKind) + '.</p>')
        [void]$sb.AppendLine('<table><tr><th>Area</th><th>Check</th><th>Needs</th><th>Status</th><th>Why</th><th>How to get it</th></tr>')
        foreach ($r in @($Run.Coverage.Rows.ToArray())) { [void]$sb.AppendLine('<tr><td>' + (& $h $r.Area) + '</td><td>' + (& $h $r.Name) + '</td><td>' + (& $h $r.Requires) + '</td><td>' + (& $h $r.Status) + '</td><td>' + (& $h $r.Reason) + '</td><td>' + (& $h $r.HowToGetFull) + '</td></tr>') }
        [void]$sb.AppendLine('</table>')
    }
    [void]$sb.AppendLine('<h2>Event signatures</h2><table><tr><th>Status</th><th>Provider</th><th>ID</th><th>Count</th><th>Last seen</th><th>Meaning</th><th>Codes</th></tr>')
    foreach ($s in @($Run.Evidence.EventSignatures | Select-Object -First 80)) { [void]$sb.AppendLine('<tr><td>' + (& $h $s.Status) + '</td><td>' + (& $h $s.Provider) + '</td><td>' + $s.Id + '</td><td>' + $s.Count + '</td><td>' + (& $h $s.LastSeen) + '</td><td>' + (& $h $s.Meaning) + '</td><td>' + (& $h (Format-ToolkitHResultList @($s.HResults))) + '</td></tr>') }
    [void]$sb.AppendLine('</table>')
    [void]$sb.AppendLine('<h2>Files in this folder</h2><ul>')
    foreach ($f in @($Run.Files)) { [void]$sb.AppendLine('<li>' + (& $h $f) + '</li>') }
    [void]$sb.AppendLine('</ul><p class="muted">Exit code ' + $Run.ExitCode + ' (' + (& $h (Get-ImdExitCodeText $Run.ExitCode)) + '). This report is read-only evidence; nothing was changed unless the Repair actions table says so.</p></body></html>')
    return $sb.ToString()
}

# --- Writing every output file ------------------------------------------------------------
function Write-ImdOutputs {
    param([Parameter(Mandatory = $true)]$Run)
    $d = $Run.OutputDir
    $files = New-Object System.Collections.Generic.List[string]
    $w = {
        param($name, $scriptBlock)
        try { & $scriptBlock (Join-Path $d $name); $files.Add($name) } catch { Write-ImdLine -Tag WARN -Text ('Could not write ' + $name + ': ' + $_.Exception.Message) }
    }
    $e = $Run.Evidence
    $findings = [PSCustomObject]@{
        Tool = $script:ImdToolName; Version = $script:ImdToolVersion; Mode = $Run.Mode; WhatIf = $script:ImdWhatIf; DeviceType = $Run.DeviceType
        Generated = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss zzz'); OverallStatus = $Run.Overall; Verdict = $Run.Verdict
        Classifications = @($Run.Classifications); Plan = @($Run.Plan); Repair = $Run.Repair; Snapshot = $Run.Snapshot
        BeforeAfterChanges = @($Run.BeforeAfterChanges); ExitCode = $Run.ExitCode; Evidence = $e; Notes = @($script:ImdRunNotes | Select-Object -Last 400)
    }
    & $w 'Findings.json' { param($p) Write-ImdTextFile -Path $p -Text (ConvertTo-ImdJson $findings 10) }
    if ($null -ne $Run.Inventory) {
        & $w 'SystemInventory.json' { param($p) Write-ImdTextFile -Path $p -Text (ConvertTo-ImdJson ([PSCustomObject]@{ Inventory = $Run.Inventory; Context = $Run.Context; Autopilot = $Run.Autopilot; CompanyPortal = $Run.CompanyPortal; Components = $Run.Components; CabEvidence = $Run.CabEvidence }) 8) }
    }
    if ($null -ne $Run.Entra) { & $w 'EntraStatus.txt' { param($p) Write-ImdTextFile -Path $p -Text (Format-ImdEntraText -Entra $Run.Entra -Context $Run.Context) } }
    if ($null -ne $Run.Certificates) { & $w 'CertificateInventory.csv' { param($p) Write-ImdCsvFile -Path $p -Rows $Run.Certificates -Columns @('Store', 'Subject', 'Issuer', 'Thumbprint', 'NotAfter', 'HasPrivateKey', 'PrivateKeyAccessible') } }
    if ($null -ne $Run.Registry) { & $w 'EnrollmentRegistry.csv' { param($p) Write-ImdCsvFile -Path $p -Rows $Run.Registry.Rows -Columns @('Root', 'KeyPath', 'KeyStatus', 'ValueName', 'ValueData', 'HResultHex', 'Note') } }
    if ($null -ne $Run.TaskInventory) { & $w 'ScheduledTasks.csv' { param($p) Write-ImdCsvFile -Path $p -Rows $e.Tasks -Columns @('TaskPath', 'TaskName', 'EnrollmentGuid', 'Role', 'State', 'LastTaskResultHex', 'Orphaned') } }
    if ($null -ne $Run.Services) { & $w 'ServiceStatus.csv' { param($p) Write-ImdCsvFile -Path $p -Rows $Run.Services -Columns @('Name', 'Exists', 'StartMode', 'State', 'Assessment') } }
    if ($null -ne $Run.Events) {
        & $w 'EnrollmentEvents.csv' { param($p) Write-ImdCsvFile -Path $p -Rows @($Run.Events.Rows | Select-Object TimeCreated, LogName, Provider, Id, Level, Meaning, HResults, HResultNames, FaultingApplication, FaultingModule, ExceptionCode, NewThisRun, AfterLastBoot, AgeDays, Message) -Columns @('TimeCreated', 'LogName', 'Provider', 'Id', 'Level', 'Meaning', 'HResults', 'Message') }
    }
    if ($null -ne $Run.Coverage) { & $w 'CollectionCoverage.csv' { param($p) Write-ImdCsvFile -Path $p -Rows @($Run.Coverage.Rows.ToArray()) -Columns @('Area', 'Name', 'Requires', 'Context', 'Status', 'Reason', 'HowToGetFull', 'DurationSeconds') } }
    if ($null -ne $Run.Extended) { & $w 'ExtendedInventory.json' { param($p) Write-ImdTextFile -Path $p -Text (ConvertTo-ImdJson $Run.Extended 8) } }
    if ($null -ne $Run.Extended -and $null -ne $Run.Extended.Ime -and @($Run.Extended.Ime.Win32Apps).Count -gt 0) { & $w 'IntuneWin32Apps.csv' { param($p) Write-ImdCsvFile -Path $p -Rows $Run.Extended.Ime.Win32Apps -Columns @('App', 'EnforcementState', 'ErrorCode', 'ErrorName') } }
    if ($null -ne $Run.Network) { & $w 'NetworkDiagnostics.json' { param($p) Write-ImdTextFile -Path $p -Text (ConvertTo-ImdJson $Run.Network 6) } }
    if ($null -ne $Run.Domain -and $Run.Domain.Applicable) { & $w 'DomainDiagnostics.json' { param($p) Write-ImdTextFile -Path $p -Text (ConvertTo-ImdJson $Run.Domain 6) } }
    if ($null -ne $Run.GraphResult) { & $w 'GraphResults.json' { param($p) Write-ImdTextFile -Path $p -Text (ConvertTo-ImdJson $Run.GraphResult 8) } }
    if (@($Run.Plan).Count -gt 0) { & $w 'RemediationPlan.txt' { param($p) Write-ImdTextFile -Path $p -Text (Format-ImdPlanText -Plan $Run.Plan) } }
    if (-not (Test-Path -LiteralPath (Join-Path $d 'RemediationActions.log'))) {
        & $w 'RemediationActions.log' { param($p) Write-ImdTextFile -Path $p -Text ('No change was made in this run (mode ' + $Run.Mode + ').' + [Environment]::NewLine) }
    } else { $files.Add('RemediationActions.log') }
    & $w 'BeforeAndAfter.json' { param($p) Write-ImdTextFile -Path $p -Text (ConvertTo-ImdJson ([PSCustomObject]@{ Before = $Run.Baseline; BaselineSource = $Run.BaselineSource; After = $Run.Snapshot; Changes = @($Run.BeforeAfterChanges) }) 6) }
    foreach ($extra in @('MDMDiagnostics.cab', 'GPResult_Computer.xml', 'IME_Logs')) { if (Test-Path -LiteralPath (Join-Path $d $extra)) { $files.Add($extra) } }
    $files.Add('Summary.txt'); $files.Add('FinalReport.html'); $files.Add('AI_Report.txt')
    $Run.Files = @($files.ToArray())
    & $w 'Summary.txt' { param($p) Write-ImdTextFile -Path $p -Text (Format-ImdSummaryText -Run $Run) }
    & $w 'FinalReport.html' { param($p) Write-ImdTextFile -Path $p -Text (Format-ImdHtmlReport -Run $Run) }
    # The AI report is always sanitized, because it is meant to be pasted into an AI assistant.
    $lit = Get-ImdSanitizerLiterals -Run $Run
    $san = New-ToolkitSanitizer -Literals $lit.Literals -LiteralKinds $lit.Kinds
    & $w 'AI_Report.txt' { param($p) Write-ImdTextFile -Path $p -Text (ConvertTo-ToolkitSanitizedText -Text (Format-ImdAiReport -Run $Run) -Sanitizer $san) }
    return $san
}

# ============================================================================
# Component : IntuneMdm-Enrollment
# Version   : 1.2.1
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Phases D, E and F: MDM registry inventory, certificates, EnterpriseMgmt tasks and services.
#             Embedded unchanged into the launcher by tools/sync-components.mjs.
# ============================================================================
# ===========================================================================
# Phase D - MDM registry inventory (native 64-bit view)
# ===========================================================================
$script:ImdRegistryRoots = @(
    'HKLM:\SOFTWARE\Microsoft\Enrollments',
    'HKLM:\SOFTWARE\Microsoft\Enrollments\Status',
    'HKLM:\SOFTWARE\Microsoft\Enrollments\Ownership',
    'HKLM:\SOFTWARE\Microsoft\Provisioning\OMADM\Accounts',
    'HKLM:\SOFTWARE\Microsoft\Provisioning\OMADM\Logger',
    'HKLM:\SOFTWARE\Microsoft\Provisioning\OMADM\Sessions',
    'HKLM:\SOFTWARE\Microsoft\Provisioning\Diagnostics\AutoPilot',
    'HKLM:\SOFTWARE\Microsoft\Provisioning\AutopilotSettings',
    'HKLM:\SOFTWARE\Microsoft\PolicyManager\Providers',
    'HKLM:\SOFTWARE\Microsoft\IntuneManagementExtension',
    'HKLM:\SYSTEM\CurrentControlSet\Control\CloudDomainJoin',
    'HKLM:\SOFTWARE\Microsoft\Windows\Autopilot\EnrollmentStatusTracking'
)

$script:ImdEnrollmentValueNames = @('EnrollmentID', 'EnrollmentState', 'EnrollmentType', 'ProviderID', 'UPN', 'EntDMID', 'TenantId', 'AADTenantID',
    'DMPCertThumbPrint', 'DiscoveryServiceFullURL', 'LifecycleNotificationStatus', 'LifecycleNotificationHResult', 'LifecycleNotificationLastFailure', 'SID')

function Get-ImdRegistryInventory {
    $rows = New-Object System.Collections.Generic.List[object]
    $roots = [ordered]@{}
    foreach ($root in $script:ImdRegistryRoots) {
        $depth = 3
        if ($root -like '*Enrollments' -or $root -like '*OMADM\Accounts') { $depth = 4 }
        if ($root -like '*EnrollmentStatusTracking') { $depth = 6 }
        if ($root -like '*\Status' -or $root -like '*\Ownership' -or $root -like '*OMADM\Logger' -or $root -like '*OMADM\Sessions') { $depth = 2 }
        $tree = @(Get-ToolkitRegistryTree -Path $root -MaxDepth $depth -MaxKeys 1500)
        $roots[$root] = $tree[0].Status
        foreach ($k in $tree) {
            if ($k.Status -ne 'Present') {
                $rows.Add([PSCustomObject]@{ Root = $root; KeyPath = $k.Path; KeyStatus = $k.Status; ValueName = ''; ValueData = ''; HResultHex = ''; Note = $k.Error })
                continue
            }
            if ($k.Values.Count -eq 0) {
                $rows.Add([PSCustomObject]@{ Root = $root; KeyPath = $k.Path; KeyStatus = 'Present (no values)'; ValueName = ''; ValueData = ''; HResultHex = ''; Note = ('subkeys: ' + (Get-ToolkitItemCount $k.SubKeys)) })
            }
            foreach ($n in $k.Values.Keys) {
                $v = $k.Values[$n]
                $hex = ''
                if ($n -match '(?i)HResult|LastError|ErrorCode|LastFailure|Hr$') { $hex = ConvertTo-ToolkitHResult -Value $v }
                $rows.Add([PSCustomObject]@{ Root = $root; KeyPath = $k.Path; KeyStatus = 'Present'; ValueName = $n; ValueData = [string]$v; HResultHex = $hex; Note = '' })
            }
        }
    }
    return [PSCustomObject]@{ Rows = @($rows.ToArray()); RootStatus = $roots }
}

# Builds one record per GUID under HKLM\SOFTWARE\Microsoft\Enrollments. Not every
# GUID is an Intune enrollment: Windows also creates provisioning and internal
# management entries, so IsIntuneCandidate is a labelled heuristic.
function Get-ImdEnrollmentRecords {
    param([Parameter(Mandatory = $true)]$RegistryRows)
    $byKey = @{}
    foreach ($r in @($RegistryRows)) {
        if (-not $byKey.ContainsKey($r.KeyPath)) { $byKey[$r.KeyPath] = New-Object System.Collections.Generic.List[object] }
        $byKey[$r.KeyPath].Add($r)
    }
    $records = New-Object System.Collections.Generic.List[object]
    $prefix = 'HKLM:\SOFTWARE\Microsoft\Enrollments\'
    foreach ($kp in $byKey.Keys) {
        if (-not $kp.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { continue }
        $rest = $kp.Substring($prefix.Length)
        if ($rest.Contains('\')) { continue }
        if (-not (Test-ToolkitGuid $rest)) { continue }
        $vals = @{}
        foreach ($row in $byKey[$kp]) { if ($row.ValueName) { $vals[$row.ValueName] = $row.ValueData } }
        $get = { param($n) if ($vals.ContainsKey($n)) { [string]$vals[$n] } else { '' } }
        $provider = & $get 'ProviderID'
        $disc = & $get 'DiscoveryServiceFullURL'
        $intune = ($provider -eq 'MS DM Server') -or ($disc -match '(?i)manage\.microsoft\.com')
        # EntDMID is looked up under this key and its sub-keys, never in one fixed place.
        $entdmid = & $get 'EntDMID'
        if ($entdmid -eq '') {
            foreach ($other in $byKey.Keys) {
                if ($other.StartsWith($kp + '\', [StringComparison]::OrdinalIgnoreCase)) {
                    foreach ($row in $byKey[$other]) { if ($row.ValueName -eq 'EntDMID' -and $row.ValueData) { $entdmid = $row.ValueData } }
                }
            }
        }
        $records.Add([PSCustomObject]@{
            EnrollmentId = (ConvertTo-ToolkitGuidKey $rest); KeyPath = $kp; IsIntuneCandidate = [bool]$intune
            EnrollmentState = (& $get 'EnrollmentState'); EnrollmentType = (& $get 'EnrollmentType'); ProviderID = $provider
            UPN = (& $get 'UPN'); EntDMID = $entdmid; TenantId = $(if (& $get 'AADTenantID') { & $get 'AADTenantID' } else { & $get 'TenantId' })
            DMPCertThumbPrint = ((& $get 'DMPCertThumbPrint') -replace '\s', '').ToUpperInvariant()
            DiscoveryServiceFullURL = $disc
            LifecycleNotificationStatus = (& $get 'LifecycleNotificationStatus')
            LifecycleNotificationHResult = (ConvertTo-ToolkitHResult (& $get 'LifecycleNotificationHResult'))
            LifecycleNotificationLastFailure = (ConvertTo-ToolkitHResult (& $get 'LifecycleNotificationLastFailure'))
            ValueCount = $vals.Count
            HasOmadmAccount = $false; OmadmAccountKey = ''; HasPolicyProvider = $false; TaskCount = 0
            CertFound = $false; CertStore = ''; CertHasPrivateKey = $null; CertKeyAccessible = $null; CertExpired = $null; CertChainOk = $null
        })
    }
    return @($records.ToArray())
}

function Get-ImdOmadmAccounts {
    param([Parameter(Mandatory = $true)]$RegistryRows)
    $prefix = 'HKLM:\SOFTWARE\Microsoft\Provisioning\OMADM\Accounts\'
    $acc = @{}
    foreach ($r in @($RegistryRows)) {
        if (-not $r.KeyPath.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { continue }
        $rest = $r.KeyPath.Substring($prefix.Length)
        $id = $rest.Split('\')[0]
        if ([string]::IsNullOrEmpty($id)) { continue }
        if (-not $acc.ContainsKey($id)) { $acc[$id] = @{ Id = $id; Values = @{} } }
        if ($r.ValueName) { $acc[$id].Values[$r.ValueName] = $r.ValueData }
    }
    $list = New-Object System.Collections.Generic.List[object]
    foreach ($k in $acc.Keys) {
        $vals = $acc[$k].Values
        $list.Add([PSCustomObject]@{ AccountKey = $k; IdAsGuid = (ConvertTo-ToolkitGuidKey $k); Values = $vals; Text = (($vals.Values | ForEach-Object { [string]$_ }) -join ' ') })
    }
    return @($list.ToArray())
}

function Find-ImdEntDmidValues {
    param($RegistryRows)
    $out = New-Object System.Collections.Generic.List[object]
    foreach ($r in @($RegistryRows)) {
        if ($r.ValueName -eq 'EntDMID' -and $r.ValueData) { $out.Add([PSCustomObject]@{ Source = 'Registry'; Location = $r.KeyPath; Value = $r.ValueData; Historical = $false }) }
    }
    return @($out.ToArray())
}

function Get-ImdCertificateInventory {
    param([Parameter(Mandatory = $true)]$Context, [string[]]$EnrollmentThumbprints = @(), [string]$DeviceThumbprint = '')
    $stores = @('Cert:\LocalMachine\My')
    if (-not $Context.IsSystem) { $stores += 'Cert:\CurrentUser\My' }
    $enrollSet = @{}
    foreach ($t in @($EnrollmentThumbprints)) { if ($t) { $enrollSet[$t.ToUpperInvariant()] = $true } }
    $devThumb = ''
    if ($DeviceThumbprint) { $devThumb = $DeviceThumbprint.ToUpperInvariant() }
    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($store in $stores) {
        $certs = @()
        try { $certs = @(Get-ChildItem -Path $store -ErrorAction Stop) } catch { continue }
        foreach ($c in $certs) {
            $tp = ([string]$c.Thumbprint).ToUpperInvariant()
            $reason = New-Object System.Collections.Generic.List[string]
            if ($enrollSet.ContainsKey($tp)) { $reason.Add('Referenced by enrollment DMPCertThumbPrint') }
            if ($devThumb -ne '' -and $tp -eq $devThumb) { $reason.Add('Entra device certificate (dsregcmd Thumbprint)') }
            if (($c.Issuer + ' ' + $c.Subject) -match '(?i)intune') { $reason.Add('Issuer or subject mentions Intune (name match only)') }
            if ($reason.Count -eq 0) { continue }
            $eku = ''
            try {
                foreach ($ext in $c.Extensions) {
                    if ($ext -is [System.Security.Cryptography.X509Certificates.X509EnhancedKeyUsageExtension]) {
                        $eku = (@($ext.EnhancedKeyUsages | ForEach-Object { if ($_.FriendlyName) { $_.FriendlyName } else { $_.Value } }) -join '; ')
                    }
                }
            } catch {}
            $chainOk = $null; $chainStatus = ''
            $chain = New-Object System.Security.Cryptography.X509Certificates.X509Chain
            try {
                $chain.ChainPolicy.RevocationMode = [System.Security.Cryptography.X509Certificates.X509RevocationMode]::Online
                $chain.ChainPolicy.UrlRetrievalTimeout = New-TimeSpan -Seconds 15
                $chainOk = $chain.Build($c)
                $chainStatus = (@($chain.ChainStatus | ForEach-Object { [string]$_.Status }) | Select-Object -Unique) -join '; '
            } catch { $chainStatus = 'Chain build error: ' + $_.Exception.Message } finally { try { $chain.Dispose() } catch {} }
            $pk = Test-ToolkitPrivateKeyAccess -Certificate $c
            $now = Get-Date
            $rows.Add([PSCustomObject]@{
                Store = $store.Replace('Cert:\', ''); Subject = $c.Subject; Issuer = $c.Issuer; Thumbprint = $tp
                NotBefore = Format-ImdDate $c.NotBefore; NotAfter = Format-ImdDate $c.NotAfter
                Expired = ($c.NotAfter -lt $now); NotYetValid = ($c.NotBefore -gt $now)
                HasPrivateKey = [bool]$c.HasPrivateKey; PrivateKeyAccessible = $pk.Accessible; KeyProvider = $pk.Provider
                KeyAlgorithm = $pk.Algorithm; KeyDetail = $pk.Detail; EnhancedKeyUsage = $eku
                ChainValid = $chainOk; ChainStatus = $chainStatus; RelevanceReason = ($reason.ToArray() -join '; ')
                ExecutionContext = $Context.ContextKind
            })
        }
    }
    return @($rows.ToArray())
}

# Correlates each enrollment's DMPCertThumbPrint with the certificate stores and
# explains 0x80180024 (MENROLL_E_PROV_SSLCERTNOTFOUND) style evidence.
function Resolve-ImdCertificateAssessment {
    param([Parameter(Mandatory = $true)][AllowEmptyCollection()]$Enrollments, [Parameter(Mandatory = $true)][AllowEmptyCollection()]$Certificates)
    $findings = New-Object System.Collections.Generic.List[object]
    foreach ($e in @($Enrollments)) {
        if (-not $e.IsIntuneCandidate) { continue }
        $tp = [string]$e.DMPCertThumbPrint
        if ([string]::IsNullOrEmpty($tp)) {
            $e.CertFound = $false
            $findings.Add([PSCustomObject]@{ EnrollmentId = $e.EnrollmentId; Outcome = 'NoThumbprintRecorded'; Detail = 'The enrollment key has no DMPCertThumbPrint value: incomplete certificate provisioning or an entry that is not a full MDM enrollment.' })
            continue
        }
        $match = @($Certificates | Where-Object { $_.Thumbprint -eq $tp })
        $lm = @($match | Where-Object { $_.Store -eq 'LocalMachine\My' })
        $cu = @($match | Where-Object { $_.Store -eq 'CurrentUser\My' })
        if ($lm.Count -gt 0) {
            $c = $lm[0]
            $e.CertFound = $true; $e.CertStore = 'LocalMachine\My'; $e.CertHasPrivateKey = $c.HasPrivateKey
            $e.CertKeyAccessible = $c.PrivateKeyAccessible; $e.CertExpired = $c.Expired; $e.CertChainOk = $c.ChainValid
            if (-not $c.HasPrivateKey) { $findings.Add([PSCustomObject]@{ EnrollmentId = $e.EnrollmentId; Outcome = 'MissingPrivateKey'; Detail = 'The enrollment certificate is present but has no private key.' }) }
            elseif ($c.PrivateKeyAccessible -eq $false) { $findings.Add([PSCustomObject]@{ EnrollmentId = $e.EnrollmentId; Outcome = 'InaccessiblePrivateKey'; Detail = $c.KeyDetail }) }
            elseif ($c.Expired) { $findings.Add([PSCustomObject]@{ EnrollmentId = $e.EnrollmentId; Outcome = 'ExpiredCertificate'; Detail = ('NotAfter ' + $c.NotAfter) }) }
            else { $findings.Add([PSCustomObject]@{ EnrollmentId = $e.EnrollmentId; Outcome = 'CertificateOk'; Detail = 'Certificate found in LocalMachine\My with a usable private key.' }) }
        } elseif ($cu.Count -gt 0) {
            $c = $cu[0]
            $e.CertFound = $true; $e.CertStore = 'CurrentUser\My'; $e.CertHasPrivateKey = $c.HasPrivateKey
            $e.CertKeyAccessible = $c.PrivateKeyAccessible; $e.CertExpired = $c.Expired; $e.CertChainOk = $c.ChainValid
            $findings.Add([PSCustomObject]@{ EnrollmentId = $e.EnrollmentId; Outcome = 'UnexpectedStore'; Detail = 'The thumbprint is only in CurrentUser\My. A device enrollment normally binds a LocalMachine certificate; confirm the enrollment type before acting.' })
        } else {
            $e.CertFound = $false
            $findings.Add([PSCustomObject]@{ EnrollmentId = $e.EnrollmentId; Outcome = 'MissingCertificate'; Detail = 'DMPCertThumbPrint points to a certificate that is not in LocalMachine\My (or CurrentUser\My when run as the user).' })
        }
    }
    return @($findings.ToArray())
}

# ===========================================================================
# Phase E - EnterpriseMgmt scheduled tasks
# ===========================================================================
$script:ImdAutoEnrollTaskName = 'Schedule created by enrollment client for automatically enrolling in MDM from Microsoft Entra ID'

function Get-ImdTaskRole {
    param([string]$Name, [string]$Arguments)
    $t = ($Name + ' ' + $Arguments)
    if ($t -match '(?i)automatically enrolling in MDM|AutoEnrollMDM') { return 'AutoEnrollment' }
    if ($t -match '(?i)push') { return 'PushNotification' }
    if ($t -match '(?i)renew') { return 'Renewal' }
    if ($t -match '(?i)retry|login retry|after reboot') { return 'SessionRetry' }
    if ($t -match '(?i)schedule #|sync|to run OMADMClient') { return 'Synchronization' }
    return 'Other'
}

function Get-ImdScheduledTaskInventory {
    $state = Get-ToolkitScheduledTaskState -TaskPath '\Microsoft\Windows\EnterpriseMgmt\*'
    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($t in @($state.Tasks)) {
        $guid = ''
        if ($t.TaskPath -match '\\EnterpriseMgmt\\(\{?[0-9A-Fa-f\-]{36}\}?)\\') { $guid = ConvertTo-ToolkitGuidKey $Matches[1] }
        $rows.Add([PSCustomObject]@{
            TaskPath = $t.TaskPath; TaskName = $t.TaskName; EnrollmentGuid = $guid; Role = (Get-ImdTaskRole -Name $t.TaskName -Arguments $t.Arguments)
            State = $t.State; Enabled = $t.Enabled; LastRunTime = $t.LastRunTime; NextRunTime = $t.NextRunTime
            LastTaskResult = $t.LastTaskResult; LastTaskResultHex = $t.LastTaskResultHex; Executable = $t.Executable; ExecutableExists = $t.ExecutableExists
            Arguments = $t.Arguments; Principal = $t.Principal; EnrollmentKeyExists = $null; Orphaned = $false; MissingComponent = ''
        })
    }
    return [PSCustomObject]@{ Tasks = @($rows.ToArray()); Error = $state.Error }
}

# Marks task folders whose GUID has no matching enrollment key, and explains a
# 0x80070002 (ERROR_FILE_NOT_FOUND) task result. Nothing is disabled or removed.
function Resolve-ImdTaskCorrelation {
    param([AllowEmptyCollection()]$Tasks, [AllowEmptyCollection()]$Enrollments, [AllowEmptyCollection()]$OmadmAccounts)
    $enrollIds = @{}
    foreach ($e in @($Enrollments)) { $enrollIds[$e.EnrollmentId] = $e }
    foreach ($t in @($Tasks)) {
        if ([string]::IsNullOrEmpty($t.EnrollmentGuid)) { continue }
        $t.EnrollmentKeyExists = $enrollIds.ContainsKey($t.EnrollmentGuid)
        if (-not $t.EnrollmentKeyExists) { $t.Orphaned = $true }
        else { $enrollIds[$t.EnrollmentGuid].TaskCount++ }
        if ($t.LastTaskResultHex -eq '0x80070002') {
            if ($t.ExecutableExists -eq $false) { $t.MissingComponent = 'Task executable not found: ' + $t.Executable }
            elseif (-not $t.EnrollmentKeyExists) { $t.MissingComponent = 'Enrollment registry key for this task GUID is missing' }
            else {
                $hasAcc = $false
                foreach ($a in @($OmadmAccounts)) { if ($a.IdAsGuid -eq $t.EnrollmentGuid -or $a.Text -match [regex]::Escape($t.EnrollmentGuid)) { $hasAcc = $true } }
                if (-not $hasAcc) { $t.MissingComponent = 'No OMADM account was found for this enrollment (the task target may be missing)' }
                else { $t.MissingComponent = 'Executable and enrollment key exist; the missing item is not identifiable locally (check the MDM diagnostic CAB)' }
            }
        }
    }
    foreach ($e in @($Enrollments)) {
        foreach ($a in @($OmadmAccounts)) {
            if ($a.IdAsGuid -eq $e.EnrollmentId -or ($a.Text -match [regex]::Escape($e.EnrollmentId))) { $e.HasOmadmAccount = $true; $e.OmadmAccountKey = $a.AccountKey }
            elseif ($e.EntDMID -and $a.Text -match [regex]::Escape($e.EntDMID)) { $e.HasOmadmAccount = $true; $e.OmadmAccountKey = $a.AccountKey }
        }
    }
}

function Set-ImdPolicyProviderLinks {
    param($Enrollments, $RegistryRows)
    $prefix = 'HKLM:\SOFTWARE\Microsoft\PolicyManager\Providers\'
    $ids = @{}
    foreach ($r in @($RegistryRows)) {
        if ($r.KeyPath.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
            $id = ConvertTo-ToolkitGuidKey ($r.KeyPath.Substring($prefix.Length).Split('\')[0])
            if ($id) { $ids[$id] = $true }
        }
    }
    foreach ($e in @($Enrollments)) { if ($ids.ContainsKey($e.EnrollmentId)) { $e.HasPolicyProvider = $true } }
}

# ===========================================================================
# Phase F - Windows services
# ===========================================================================
$script:ImdServiceNames = @('DmEnrollmentSvc', 'dmwappushservice', 'IntuneManagementExtension', 'Schedule', 'CryptSvc', 'BITS', 'wuauserv', 'EventLog')
# Services that should be running on a healthy PC (others are manual or trigger-start).
$script:ImdAlwaysRunningServices = @('Schedule', 'CryptSvc', 'EventLog')

function Get-ImdServiceInventory {
    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($name in $script:ImdServiceNames) {
        $row = Get-ToolkitServiceState -Name $name -ExpectedRunning ($script:ImdAlwaysRunningServices -contains $name)
        if (-not $row.Exists -and $name -eq 'IntuneManagementExtension') { $row.Assessment = 'NotInstalled (installed by Intune only when a Win32 app or script is assigned)' }
        $rows.Add($row)
    }
    return @($rows.ToArray())
}

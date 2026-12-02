# ============================================================================
# Component : Toolkit-EntraJoinState
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: SafeHelpers, RegistryTree, RegistrySnapshot, Dsregcmd
# Purpose   : How the PC is joined, from more than dsregcmd (read-only).
#               Get-ToolkitDeviceJoinProfile  - EntraJoined, Hybrid, Domain or
#                   Workgroup with the reasons: dsregcmd join fields, an MDM
#                   enrollment (ProviderID MS DM Server), the Configuration Manager
#                   client and the domain. Drives an auto-detect menu.
#               Get-ToolkitJoinProfileFamily  - Domain (Hybrid, Domain) or Intune
#               $script:ToolkitJoinProfiles   - profile names and descriptions
#               Get-ToolkitEntraJoinRegistry  - CloudDomainJoin JoinInfo and
#                   TenantInfo (MDM URLs), the hybrid SCP cache (CDJ\AAD)
#               Get-ToolkitWorkAccounts       - work or school accounts registered
#                   by the current user (WorkplaceJoin\JoinInfo)
# Source    : Windows11-Intune-MDM-Diagnostic 1.1.0, renamed with the Toolkit-
#             prefix so the Event Viewer tool or an all-in-one script can
#             include it unchanged.
# ============================================================================
Set-StrictMode -Version 2.0

function Get-ToolkitEntraJoinRegistry {
    $out = [ordered]@{ JoinInfo = @(); TenantInfo = @(); HybridScp = [ordered]@{}; DeniedKeys = 0 }
    $ji = Get-ToolkitRegistrySnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\CloudDomainJoin\JoinInfo' -MaxDepth 1
    $ti = Get-ToolkitRegistrySnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\CloudDomainJoin\TenantInfo' -MaxDepth 1
    $scp = Get-ToolkitRegistryKeyState -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CDJ\AAD'
    $out.JoinInfo = @($ji.Rows); $out.TenantInfo = @($ti.Rows)
    if ($scp.Status -eq 'Present') { $out.HybridScp = $scp.Values }
    $out.DeniedKeys = $ji.DeniedKeys + $ti.DeniedKeys + $(if ($scp.Status -eq 'AccessDenied') { 1 } else { 0 })
    return [PSCustomObject]$out
}

# Work or school accounts registered by the signed-in user (Settings > Accounts).
function Get-ToolkitWorkAccounts {
    $k = Get-ToolkitRegistryKeyState -Path 'HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\WorkplaceJoin\JoinInfo'
    return [PSCustomObject]@{ Present = ($k.Status -eq 'Present'); Count = @($k.SubKeys).Count; Status = $k.Status }
}

$script:ToolkitJoinProfiles = [ordered]@{
    EntraJoined = 'Microsoft Entra joined / Intune (cloud-managed, Autopilot, Company Portal)'
    Hybrid = 'Hybrid joined (Active Directory + Microsoft Entra ID, Group Policy auto-enrollment, co-management)'
    Domain = 'Active Directory domain joined only (on-premises; Intune enrollment not expected)'
    Workgroup = 'Personal or workgroup PC (Microsoft Entra registered work account, Company Portal enrollment)'
}

# ===========================================================================
# Device type (operator prompt with a detected default)
# ===========================================================================
# Quick, read-only look at what this PC is: join state from dsregcmd, an MDM
# enrollment in the registry, the Configuration Manager client and the domain.
function Get-ToolkitDeviceJoinProfile {
    param([Parameter(Mandatory = $true)]$Entra, $Inventory)
    $f = { param($n) [string](Get-ToolkitDsregField $Entra $n) }
    $d = [ordered]@{
        JoinType = [string]$Entra.JoinType; AzureAdJoined = (& $f 'AzureAdJoined'); DomainJoined = (& $f 'DomainJoined'); WorkplaceJoined = (& $f 'WorkplaceJoined')
        DomainName = (& $f 'DomainName'); TenantName = (& $f 'TenantName'); MdmUrlPresent = -not [string]::IsNullOrEmpty((& $f 'MdmUrl'))
        MdmEnrolled = $null; MdmEnrollmentCount = 0; ConfigMgrClient = $false; Profile = 'EntraJoined'; Description = ''; Reasons = @()
    }
    if ([string]::IsNullOrEmpty($d.DomainJoined) -and $null -ne $Inventory -and [bool](Get-ToolkitSafeProperty $Inventory 'PartOfDomain' $false)) { $d.DomainJoined = 'YES'; $d.DomainName = [string](Get-ToolkitSafeProperty $Inventory 'Domain' '') }
    try {
        $root = Get-ToolkitRegistryKeyState -Path 'HKLM:\SOFTWARE\Microsoft\Enrollments'
        if ($root.Status -eq 'AccessDenied') { $d.MdmEnrolled = $null }
        else {
            $n = 0
            foreach ($sk in @($root.SubKeys | Where-Object { Test-ToolkitGuid $_ })) {
                $k = Get-ToolkitRegistryKeyState -Path ('HKLM:\SOFTWARE\Microsoft\Enrollments\' + $sk)
                if ([string](Get-ToolkitDictValue $k.Values 'ProviderID' '') -eq 'MS DM Server') { $n++ }
            }
            $d.MdmEnrollmentCount = $n; $d.MdmEnrolled = ($n -gt 0)
        }
    } catch {}
    try { $d.ConfigMgrClient = ($null -ne (Get-Service -Name 'CcmExec' -ErrorAction SilentlyContinue)) } catch {}
    $reasons = New-Object System.Collections.Generic.List[string]
    $aad = ($d.AzureAdJoined -eq 'YES'); $dom = ($d.DomainJoined -eq 'YES'); $wpj = ($d.WorkplaceJoined -eq 'YES')
    if ($aad -and $dom) { $d.Profile = 'Hybrid'; $reasons.Add('dsregcmd: AzureAdJoined=YES and DomainJoined=YES') }
    elseif ($aad) { $d.Profile = 'EntraJoined'; $reasons.Add('dsregcmd: AzureAdJoined=YES, DomainJoined=NO') }
    elseif ($dom) {
        if ($d.MdmEnrolled -eq $true -or $d.ConfigMgrClient) { $d.Profile = 'Hybrid'; $reasons.Add('Domain joined but not yet Entra joined, with MDM or Configuration Manager present: treated as hybrid (in progress or broken)') }
        else { $d.Profile = 'Domain'; $reasons.Add('dsregcmd: DomainJoined=YES, AzureAdJoined=NO, no MDM enrollment') }
    } elseif ($wpj -or $d.MdmEnrolled -eq $true) { $d.Profile = 'Workgroup'; $reasons.Add('Not joined to a domain or Entra ID' + $(if ($wpj) { '; a work account is registered (WorkplaceJoined=YES)' } else { '' })) }
    elseif ($d.JoinType -eq 'Unknown') { $d.Profile = 'EntraJoined'; $reasons.Add('dsregcmd could not be read; defaulting to the Intune checks') }
    else { $d.Profile = 'Workgroup'; $reasons.Add('Not joined to a domain or Entra ID and no work account registered') }
    if ($d.MdmEnrolled -eq $true) { $reasons.Add('MDM enrollment found (' + $d.MdmEnrollmentCount + ' with ProviderID MS DM Server)') }
    elseif ($d.MdmEnrolled -eq $false) { $reasons.Add('No MDM enrollment with ProviderID MS DM Server') }
    else { $reasons.Add('MDM enrollment state unknown (registry not readable in this context)') }
    if ($d.ConfigMgrClient) { $reasons.Add('Configuration Manager client installed (possible co-management)') }
    $d.Reasons = @($reasons.ToArray())
    $parts = @($script:ToolkitJoinProfiles[$d.Profile])
    $d.Description = $parts[0]
    return [PSCustomObject]$d
}

# Classification family: Domain covers Hybrid and Domain; everything else is Intune.
function Get-ToolkitJoinProfileFamily {
    param([string]$Profile)
    if ($Profile -eq 'Domain' -or $Profile -eq 'Hybrid') { return 'Domain' }
    return 'Intune'
}

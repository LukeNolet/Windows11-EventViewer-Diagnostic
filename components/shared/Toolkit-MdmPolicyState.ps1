# ============================================================================
# Component : Toolkit-MdmPolicyState
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: RegistryTree
# Purpose   : MDM policy state (read-only).
#               Get-ToolkitMdmPolicyState - PolicyManager current device areas and
#                   setting counts, provider count, MDMWinsOverGP, and the MDM Group
#                   Policy keys (AutoEnrollMDM, UseAADCredentialType,
#                   DisableRegistration = "Disable MDM Enrollment").
# Source    : Windows11-Intune-MDM-Diagnostic 1.1.0, renamed with the Toolkit-
#             prefix so the Event Viewer tool or an all-in-one script can
#             include it unchanged.
# ============================================================================
Set-StrictMode -Version 2.0

function Get-ToolkitMdmPolicyState {
    $st = [ordered]@{ Areas = @(); ProviderCount = 0; GpoMdm = [ordered]@{}; MdmWinsOverGp = ''; DisableRegistration = ''; DeniedKeys = 0 }
    $cur = Get-ToolkitRegistryKeyState -Path 'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device'
    if ($cur.Status -eq 'AccessDenied') { $st.DeniedKeys++ }
    $areas = New-Object System.Collections.Generic.List[object]
    foreach ($a in @($cur.SubKeys)) {
        $k = Get-ToolkitRegistryKeyState -Path ('HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\' + $a)
        if ($k.Status -eq 'AccessDenied') { $st.DeniedKeys++; continue }
        $areas.Add([PSCustomObject]@{ Area = $a; Settings = @($k.Values.Keys | Where-Object { $_ -notmatch '_(ProviderSet|WinningProvider|LastWrite)$' }).Count })
        if ($a -eq 'ControlPolicyConflict') { $st.MdmWinsOverGp = [string](Get-ToolkitDictValue $k.Values 'MDMWinsOverGP' '') }
    }
    $st.Areas = @($areas.ToArray())
    $prov = Get-ToolkitRegistryKeyState -Path 'HKLM:\SOFTWARE\Microsoft\PolicyManager\Providers'
    if ($prov.Status -eq 'AccessDenied') { $st.DeniedKeys++ }
    $st.ProviderCount = @($prov.SubKeys).Count
    $gpo = Get-ToolkitRegistryKeyState -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CurrentVersion\MDM'
    if ($gpo.Status -eq 'Present') { $st.GpoMdm = $gpo.Values; $st.DisableRegistration = [string](Get-ToolkitDictValue $gpo.Values 'DisableRegistration' '') }
    return [PSCustomObject]$st
}

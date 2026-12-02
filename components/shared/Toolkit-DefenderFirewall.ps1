# ============================================================================
# Component : Toolkit-DefenderFirewall
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: SafeHelpers
# Purpose   : Defender and Windows Firewall state that compliance policies check.
#               Get-ToolkitDefenderFirewallState - Defender mode, real-time
#                   protection, tamper protection, signature age; firewall profiles.
# Source    : Windows11-Intune-MDM-Diagnostic 1.1.0, renamed with the Toolkit-
#             prefix so the Event Viewer tool or an all-in-one script can
#             include it unchanged.
# ============================================================================
Set-StrictMode -Version 2.0

function Get-ToolkitDefenderFirewallState {
    $st = [ordered]@{ Defender = $null; Firewall = @(); Notes = @() }
    try {
        $m = Get-MpComputerStatus -ErrorAction Stop
        $st.Defender = [PSCustomObject]@{
            AMRunningMode = [string](Get-ToolkitSafeProperty $m 'AMRunningMode' ''); AntivirusEnabled = Get-ToolkitSafeProperty $m 'AntivirusEnabled' $null
            RealTimeProtectionEnabled = Get-ToolkitSafeProperty $m 'RealTimeProtectionEnabled' $null; IsTamperProtected = Get-ToolkitSafeProperty $m 'IsTamperProtected' $null
            SignatureLastUpdated = [string](Get-ToolkitSafeProperty $m 'AntivirusSignatureLastUpdated' ''); SignatureAgeDays = Get-ToolkitSafeProperty $m 'AntivirusSignatureAge' $null
        }
    } catch { $st.Notes = @($st.Notes) + @('Defender: ' + $_.Exception.Message) }
    try { $st.Firewall = @(Get-NetFirewallProfile -ErrorAction Stop | ForEach-Object { [PSCustomObject]@{ Profile = [string]$_.Name; Enabled = [string]$_.Enabled } }) } catch { $st.Notes = @($st.Notes) + @('Firewall: ' + $_.Exception.Message) }
    return [PSCustomObject]$st
}

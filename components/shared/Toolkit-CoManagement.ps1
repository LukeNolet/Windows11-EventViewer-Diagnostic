# ============================================================================
# Component : Toolkit-CoManagement
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: SafeHelpers, ServiceState
# Purpose   : Configuration Manager client and co-management (read-only).
#               Get-ToolkitCoManagementState - ClientInstalled, CcmExec service,
#                   ClientVersion (root\ccm SMS_Client), AssignedSiteCode,
#                   CoManagementHandler.log present.
# Source    : Windows11-Intune-MDM-Diagnostic 1.1.0, renamed with the Toolkit-
#             prefix so the Event Viewer tool or an all-in-one script can
#             include it unchanged.
# ============================================================================
Set-StrictMode -Version 2.0

function Get-ToolkitCoManagementState {
    $st = [ordered]@{ ClientInstalled = $false; Service = $null; ClientVersion = ''; SiteCode = ''; LogPresent = $false; Note = '' }
    $st.Service = Get-ToolkitServiceState -Name 'CcmExec'
    $st.ClientInstalled = [bool]$st.Service.Exists
    if (-not $st.ClientInstalled) { $st.Note = 'Configuration Manager client not installed: not co-managed.'; return [PSCustomObject]$st }
    try { $c = Get-CimInstance -Namespace 'root\ccm' -ClassName SMS_Client -ErrorAction Stop; $st.ClientVersion = [string]$c.ClientVersion } catch { $st.Note = 'root\ccm: ' + $_.Exception.Message }
    $st.SiteCode = [string](Get-ToolkitRegValue -Path 'HKLM:\SOFTWARE\Microsoft\SMS\Mobile Client' -Name 'AssignedSiteCode' -DefaultValue '')
    $st.LogPresent = Test-Path -LiteralPath (Join-Path $env:windir 'CCM\logs\CoManagementHandler.log')
    return [PSCustomObject]$st
}

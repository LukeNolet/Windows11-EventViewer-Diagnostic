# ============================================================================
# Component : Toolkit-WindowsEdition
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: SafeHelpers
# Purpose   : Windows edition and activation (read-only).
#               Get-ToolkitWindowsEdition - Caption, EditionId, Sku, IsHome,
#                   EntraJoinSupported (Home cannot join Microsoft Entra ID),
#                   LicenseStatus from SoftwareLicensingProduct, Note.
# Source    : Windows11-Intune-MDM-Diagnostic 1.1.0, renamed with the Toolkit-
#             prefix so the Event Viewer tool or an all-in-one script can
#             include it unchanged.
# ============================================================================
Set-StrictMode -Version 2.0

function Get-ToolkitWindowsEdition {
    $e = [ordered]@{ Caption = ''; EditionId = ''; Sku = $null; IsHome = $false; EntraJoinSupported = $null; LicenseStatus = 'Unknown'; Note = '' }
    try { $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop; $e.Caption = [string]$os.Caption; $e.Sku = $os.OperatingSystemSKU } catch {}
    $e.EditionId = [string](Get-ToolkitRegValue -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -Name 'EditionID' -DefaultValue '')
    $e.IsHome = ($e.EditionId -match '^Core')
    if ($e.EditionId) { $e.EntraJoinSupported = -not $e.IsHome }
    if ($e.IsHome) { $e.Note = 'Windows Home cannot be joined to Microsoft Entra ID, so Entra join, Autopilot and automatic enrollment are not available; upgrade to Pro, Enterprise or Education.' }
    try {
        $lp = @(Get-CimInstance -ClassName SoftwareLicensingProduct -Filter "ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f' AND PartialProductKey IS NOT NULL" -ErrorAction Stop)
        if ($lp.Count -gt 0) {
            $names = @{ 0 = 'Unlicensed'; 1 = 'Licensed'; 2 = 'OOBGrace'; 3 = 'OOTGrace'; 4 = 'NonGenuineGrace'; 5 = 'Notification'; 6 = 'ExtendedGrace' }
            $st = [int]$lp[0].LicenseStatus
            if ($names.ContainsKey($st)) { $e.LicenseStatus = $names[$st] } else { $e.LicenseStatus = [string]$st }
        }
    } catch { $e.LicenseStatus = 'Unknown (' + $_.Exception.Message + ')' }
    return [PSCustomObject]$e
}

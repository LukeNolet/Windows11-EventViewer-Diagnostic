# ============================================================================
# Component : Toolkit-TpmStatus
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: SafeHelpers
# Purpose   : Read-only TPM facts from Win32_Tpm and Get-Tpm.
#               Get-ToolkitTpmStatus - Present, Ready, Enabled, Activated, SpecVersion,
#                                      ManufacturerVersion, Source, Error
# Source    : Windows11-Intune-MDM-Diagnostic 1.0.0, renamed with the Toolkit-
#             prefix. Written there first, moved here so later tools reuse it.
# ============================================================================
Set-StrictMode -Version 2.0

function Get-ToolkitTpmStatus {
    $t = [ordered]@{ Present = $null; Ready = $null; Enabled = $null; Activated = $null; SpecVersion = ''; ManufacturerVersion = ''; Source = ''; Error = '' }
    try {
        $w = Get-CimInstance -Namespace 'root\cimv2\Security\MicrosoftTpm' -ClassName Win32_Tpm -ErrorAction Stop
        if ($null -eq $w) { $t.Present = $false } else {
            $t.Present = $true
            $t.Enabled = [bool](Get-ToolkitSafeProperty $w 'IsEnabled_InitialValue' $false)
            $t.Activated = [bool](Get-ToolkitSafeProperty $w 'IsActivated_InitialValue' $false)
            $t.SpecVersion = [string](Get-ToolkitSafeProperty $w 'SpecVersion' '')
            $t.ManufacturerVersion = [string](Get-ToolkitSafeProperty $w 'ManufacturerVersion' '')
        }
        $t.Source = 'Win32_Tpm'
    } catch { $t.Error = $_.Exception.Message }
    try {
        $g = Get-Tpm -ErrorAction Stop
        $t.Present = [bool]$g.TpmPresent
        $t.Ready = [bool]$g.TpmReady
        $t.Source = ($t.Source + ' Get-Tpm').Trim()
    } catch {
        if ($t.Error -eq '') { $t.Error = $_.Exception.Message }
    }
    return [PSCustomObject]$t
}

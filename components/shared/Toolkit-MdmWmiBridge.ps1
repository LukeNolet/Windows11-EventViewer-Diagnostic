# ============================================================================
# Component : Toolkit-MdmWmiBridge
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: nothing
# Purpose   : Read the MDM WMI bridge (root\cimv2\mdm\dmmap). Needs SYSTEM.
#               Get-ToolkitMdmWmiBridge - DevDetail, DevInfo, DeviceStatus and
#                   DMClient instances as Class + Properties; the hardware hash and
#                   instance IDs are left out.
# Source    : Windows11-Intune-MDM-Diagnostic 1.1.0, renamed with the Toolkit-
#             prefix so the Event Viewer tool or an all-in-one script can
#             include it unchanged.
# ============================================================================
Set-StrictMode -Version 2.0

# The MDM WMI bridge (root\cimv2\mdm\dmmap) answers only to SYSTEM.
function Get-ToolkitMdmWmiBridge {
    $out = New-Object System.Collections.Generic.List[object]
    $classes = @()
    try { $classes = @(Get-CimClass -Namespace 'root\cimv2\mdm\dmmap' -ErrorAction Stop | Where-Object { $_.CimClassName -match '^MDM_(DevDetail_Ext01|DevInfo|DeviceStatus|DMClient_Ext01)' }) } catch { throw }
    foreach ($c in $classes) {
        try {
            foreach ($i in @(Get-CimInstance -Namespace 'root\cimv2\mdm\dmmap' -ClassName $c.CimClassName -ErrorAction Stop)) {
                $props = [ordered]@{}
                foreach ($p in @($i.CimInstanceProperties)) {
                    if ($p.Name -match '^(DeviceHardwareData|InstanceID|ParentID|PSComputerName)$') { continue }
                    if ($null -eq $p.Value -or [string]$p.Value -eq '') { continue }
                    $props[$p.Name] = [string]$p.Value
                }
                $out.Add([PSCustomObject]@{ Class = $c.CimClassName; Properties = $props })
            }
        } catch { $out.Add([PSCustomObject]@{ Class = $c.CimClassName; Properties = [ordered]@{ Error = $_.Exception.Message } }) }
    }
    return @($out.ToArray())
}

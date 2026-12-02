# ============================================================================
# Component : Toolkit-LocalAdmins
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: nothing
# Purpose   : Members of the local Administrators group (SID S-1-5-32-544).
#               Get-ToolkitLocalAdministrators - Members, Source, Error. Falls back to
#                   ADSI when Get-LocalGroupMember fails on an unresolvable member
#                   (for example a deleted Entra account).
# Source    : Windows11-Intune-MDM-Diagnostic 1.0.0, renamed with the Toolkit-
#             prefix. Written there first, moved here so later tools reuse it.
# ============================================================================
Set-StrictMode -Version 2.0

function Get-ToolkitLocalAdministrators {
    $res = [ordered]@{ Members = @(); Source = ''; Error = '' }
    try {
        $m = @(Get-LocalGroupMember -SID 'S-1-5-32-544' -ErrorAction Stop | ForEach-Object { [string]$_.Name })
        $res.Members = $m; $res.Source = 'Get-LocalGroupMember'
    } catch {
        # Get-LocalGroupMember fails on unresolved (for example, deleted Entra) SIDs.
        try {
            $grp = [ADSI]('WinNT://' + $env:COMPUTERNAME + '/' + (New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-544')).Translate([System.Security.Principal.NTAccount]).Value.Split('\')[-1] + ',group')
            $names = New-Object System.Collections.Generic.List[string]
            foreach ($mem in @($grp.Invoke('Members'))) {
                try { $names.Add([string]$mem.GetType().InvokeMember('AdsPath', 'GetProperty', $null, $mem, $null)) } catch {}
            }
            $res.Members = @($names.ToArray()); $res.Source = 'ADSI WinNT'
        } catch { $res.Error = $_.Exception.Message }
    }
    return [PSCustomObject]$res
}

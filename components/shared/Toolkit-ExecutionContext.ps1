# ============================================================================
# Component : Toolkit-ExecutionContext
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: SafeHelpers, BoundedCommand
# Purpose   : Who is this script running as?
#               Get-ToolkitExecutionContext - Identity, Sid, IsSystem, IsAdmin, 64-bit,
#                   PowerShell version / edition, the signed-in (interactive) user and
#                   SID, the current UPN (whoami /upn), ContextKind (SYSTEM,
#                   ElevatedUser, StandardUser) and IsIntendedUser against an expected
#                   UPN. Remote tools often run as SYSTEM, where per-user state (sign-in
#                   tokens, user certificates, user apps) is not visible.
# Source    : Windows11-Intune-MDM-Diagnostic 1.0.0, renamed with the Toolkit-
#             prefix. Written there first, moved here so later tools reuse it.
# ============================================================================
Set-StrictMode -Version 2.0

# ===========================================================================
# Execution context
# ===========================================================================
function Get-ToolkitExecutionContext {
    param([string]$ExpectedUserUPN = '')
    $ctx = [ordered]@{
        Identity = ''; Sid = ''; IsSystem = $false; IsAdmin = $false; Is64BitProcess = [Environment]::Is64BitProcess
        Is64BitOS = [Environment]::Is64BitOperatingSystem; PSVersion = $PSVersionTable.PSVersion.ToString()
        PSEdition = ''; InteractiveUser = ''; InteractiveUserSid = ''; CurrentUpn = ''
        ExpectedUserUPN = $ExpectedUserUPN; IsIntendedUser = $null; ContextKind = 'Unknown'; Launcher = ($env:TOOLKIT_LAUNCHER_VERSION -ne $null -and $env:TOOLKIT_LAUNCHER_VERSION -ne '')
    }
    try { $ctx.PSEdition = [string]$PSVersionTable.PSEdition } catch { $ctx.PSEdition = 'Desktop' }
    try {
        $id = [System.Security.Principal.WindowsIdentity]::GetCurrent()
        $ctx.Identity = $id.Name
        $ctx.Sid = $id.User.Value
        $ctx.IsSystem = ($id.User.Value -eq 'S-1-5-18')
    } catch {}
    $ctx.IsAdmin = Test-ToolkitAdministrator
    try {
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
        $ctx.InteractiveUser = [string]$cs.UserName
    } catch {}
    if (-not [string]::IsNullOrEmpty($ctx.InteractiveUser)) {
        try {
            $acct = New-Object System.Security.Principal.NTAccount($ctx.InteractiveUser)
            $ctx.InteractiveUserSid = $acct.Translate([System.Security.Principal.SecurityIdentifier]).Value
        } catch {}
    }
    if (-not $ctx.IsSystem) {
        $who = Invoke-ToolkitBoundedCommand -FilePath 'whoami.exe' -Arguments @('/upn') -TimeoutSeconds 15
        if ($who.ExitCode -eq 0) {
            $line = @($who.Output | Where-Object { $_ -match '@' }) | Select-Object -First 1
            if ($line) { $ctx.CurrentUpn = ([string]$line).Trim() }
        }
    }
    if ($ctx.IsSystem) { $ctx.ContextKind = 'SYSTEM' }
    elseif ($ctx.IsAdmin) { $ctx.ContextKind = 'ElevatedUser' }
    else { $ctx.ContextKind = 'StandardUser' }
    if (-not [string]::IsNullOrEmpty($ExpectedUserUPN)) {
        if ($ctx.IsSystem) { $ctx.IsIntendedUser = $false }
        elseif (-not [string]::IsNullOrEmpty($ctx.CurrentUpn)) { $ctx.IsIntendedUser = ($ctx.CurrentUpn -ieq $ExpectedUserUPN) }
    }
    return [PSCustomObject]$ctx
}

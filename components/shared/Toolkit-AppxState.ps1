# ============================================================================
# Component : Toolkit-AppxState
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: BoundedCommand
# Purpose   : Read-only state of one Store / MSIX app, for every user when elevated.
#               Get-ToolkitAppxPackageState - Installed, Version, Status,
#                   PackageFullName, Users (Sid, Name, State), Dependencies,
#                   Provisioned (for new users, elevated only), Source, Error.
#             Get-AppxPackage runs in a Windows PowerShell 5.1 child process, because
#             the Appx module does not load natively in PowerShell 7 on every build.
# Source    : Windows11-Intune-MDM-Diagnostic 1.0.0, renamed with the Toolkit-
#             prefix. Written there first, moved here so later tools reuse it.
# ============================================================================
Set-StrictMode -Version 2.0

function Get-ToolkitAppxPackageState {
    param([Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9.\-]+$')][string]$Name, [bool]$AllUsers = $false)
    $st = [ordered]@{ Name = $Name; Installed = $false; Version = ''; Status = ''; PackageFullName = ''; Users = @(); Dependencies = @(); Provisioned = $null; Source = ''; Error = '' }
    $cmdText = "`$ErrorActionPreference='Stop'; `$p = @(Get-AppxPackage " + $(if ($AllUsers) { '-AllUsers ' } else { '' }) + "-Name " + $Name + "); " +
        "`$o = foreach (`$x in `$p) { [pscustomobject]@{ Version = [string]`$x.Version; Status = [string]`$x.Status; PackageFullName = `$x.PackageFullName; " +
        "Dependencies = @(`$x.Dependencies | ForEach-Object { `$_.PackageFullName }); Users = @(`$x.PackageUserInformation | ForEach-Object { [pscustomobject]@{ Sid = [string]`$_.UserSecurityId.Sid; Name = [string]`$_.UserSecurityId.Username; State = [string]`$_.InstallState } }) } }; " +
        "@(`$o) | ConvertTo-Json -Depth 5 -Compress"
    $ps5 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $r = Invoke-ToolkitBoundedCommand -FilePath $ps5 -Arguments @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command', $cmdText) -TimeoutSeconds 120
    $st.Source = 'Get-AppxPackage (Windows PowerShell 5.1)'
    $json = ''
    if ($r.ExitCode -eq 0) { $json = (@($r.Output) -join '') } else { $st.Error = ($r.ErrorText + ' ' + (@($r.Output) -join ' ')).Trim() }
    if ($json) {
        try {
            $items = @($json | ConvertFrom-Json)
            if ($items.Count -gt 0 -and $null -ne $items[0]) {
                $first = $items[0]
                $st.Installed = $true; $st.Version = [string]$first.Version; $st.Status = [string]$first.Status; $st.PackageFullName = [string]$first.PackageFullName
                $st.Dependencies = @($first.Dependencies)
                $st.Users = @($items | ForEach-Object { @($_.Users) } | Where-Object { $null -ne $_ })
            }
        } catch { $st.Error = 'Could not read Get-AppxPackage output: ' + $_.Exception.Message }
    }
    if ($AllUsers) {
        try {
            $prov = @(Get-AppxProvisionedPackage -Online -ErrorAction Stop | Where-Object { [string]$_.DisplayName -eq $Name })
            $st.Provisioned = ($prov.Count -gt 0)
        } catch { $st.Provisioned = $null }
    }
    return [PSCustomObject]$st
}

# ============================================================================
# Component : Toolkit-OsInfo
# Version   : 1.1.1
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: core/Toolkit-SafeHelpers.ps1 1.1.0 (Get-ToolkitRegistryItem, so a
#             32-bit host reads the 64-bit CurrentVersion key)
# Purpose   : One shared description of the running Windows installation.
#               Get-ToolkitOsInfo - product, family (Windows 10 / Windows 11 /
#                                   Windows Server), edition, version, build, UBR,
#                                   architecture, install and boot time
#             ProductName in the registry still says "Windows 10" on Windows 11
#             (Microsoft never changed that value). Builds 22000 and later are
#             Windows 11, so the name is corrected here. Every tool must use
#             this instead of reading ProductName directly.
# Source    : Merged from Get-Windows11OsInfo (Secure Boot 2023 Audit & Enroll),
#             Get-InstalledOsInfo (System Repair Toolkit), Get-OsAndAuditState
#             (Audit Mode) and Get-DetailedSystemProfile (Event Viewer).
#             1.1.1: Architecture comes from the machine-wide PROCESSOR_ARCHITECTURE
#             (Session Manager\Environment). An x64 PowerShell 7 emulated on an
#             ARM64 PC sees PROCESSOR_ARCHITECTURE=AMD64 and no
#             PROCESSOR_ARCHITEW6432, so it was reported as x64.
# ============================================================================
Set-StrictMode -Version 2.0

function Get-ToolkitOsInfo {
    [CmdletBinding()]
    param()
    $cvPath = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $cv = $null
    try { $cv = Get-ToolkitRegistryItem -Path $cvPath } catch {}

    $read = {
        param($Name)
        if ($null -eq $cv) { return $null }
        $p = $cv.PSObject.Properties[$Name]
        if ($null -eq $p) { return $null }
        return $p.Value
    }

    $build = 0
    $buildStr = [string](& $read 'CurrentBuildNumber')
    if (-not [int]::TryParse($buildStr, [ref]$build) -or $build -le 0) {
        try { $build = [int][Environment]::OSVersion.Version.Build } catch { $build = 0 }
    }
    $ubr = & $read 'UBR'
    $ubrInt = -1
    if ($null -ne $ubr) { try { $ubrInt = [int]$ubr } catch { $ubrInt = -1 } }

    $family = 'Windows 10'
    if ($build -ge 22000) { $family = 'Windows 11' }
    $product = [string](& $read 'ProductName')
    if ([string]::IsNullOrWhiteSpace($product)) {
        $product = $family
    } elseif ($build -ge 22000 -and $product -match '^Windows 10\b') {
        $product = $product -replace '^Windows 10\b', 'Windows 11'
    }

    $installType = [string](& $read 'InstallationType')
    if ($installType -like 'Server*' -or $product -match '\bServer\b') { $family = 'Windows Server' }

    $displayVersion = [string](& $read 'DisplayVersion')
    if ([string]::IsNullOrWhiteSpace($displayVersion)) { $displayVersion = [string](& $read 'ReleaseId') }

    $installDate = $null
    $it = & $read 'InstallTime'
    if ($null -ne $it) {
        try { $installDate = [DateTime]::FromFileTimeUtc([int64]$it).ToLocalTime() } catch {}
    }
    if ($null -eq $installDate) {
        $id = & $read 'InstallDate'
        if ($null -ne $id) {
            try { $installDate = ([DateTime]'1970-01-01Z').ToUniversalTime().AddSeconds([double]$id).ToLocalTime() } catch {}
        }
    }

    $osArch = 'x86'
    $nativeArch = ''
    try { $nativeArch = [string](Get-ToolkitRegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment' -Name 'PROCESSOR_ARCHITECTURE' -DefaultValue '') } catch {}
    if ([string]::IsNullOrEmpty($nativeArch)) { $nativeArch = [string]$env:PROCESSOR_ARCHITEW6432 }
    if ([string]::IsNullOrEmpty($nativeArch)) { $nativeArch = [string]$env:PROCESSOR_ARCHITECTURE }
    switch -Regex ($nativeArch) {
        'ARM64' { $osArch = 'ARM64' }
        'AMD64' { $osArch = 'x64' }
        default { if ([Environment]::Is64BitOperatingSystem) { $osArch = 'x64' } }
    }

    $lastBoot = $null
    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -OperationTimeoutSec 20 -ErrorAction Stop
        $lastBoot = $os.LastBootUpTime
    } catch {}

    $fullBuild = [string]$build
    if ($ubrInt -ge 0) { $fullBuild = [string]$build + '.' + [string]$ubrInt }

    return [PSCustomObject]@{
        ProductName      = $product
        Family           = $family
        EditionId        = [string](& $read 'EditionID')
        InstallationType = $installType
        DisplayVersion   = $displayVersion
        Build            = $build
        Ubr              = $ubrInt
        FullBuild        = $fullBuild
        Architecture     = $osArch
        Is64BitProcess   = [Environment]::Is64BitProcess
        InstallDate      = $installDate
        LastBoot         = $lastBoot
        Summary          = ($product + ' ' + $displayVersion + ' (build ' + $fullBuild + ', ' + $osArch + ')').Replace('  ', ' ')
    }
}

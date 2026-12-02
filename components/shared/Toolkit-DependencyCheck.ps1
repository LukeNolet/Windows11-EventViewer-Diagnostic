# ============================================================================
# Component : Toolkit-DependencyCheck
# Version   : 1.2.0
# Requires  : Windows PowerShell 5.0 or later or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: none (runs first, before anything else can fail)
# Purpose   : Start-of-run dependency check that tells the user what to do.
#               Test-ToolkitDependencies - Windows build range (with the other edition
#                   to use when outside it), Server Core, Windows PowerShell / PowerShell
#                   version and edition, FullLanguage mode, 32-bit process on 64-bit
#                   Windows, Administrator, required and optional commands, built-in
#                   modules and System32 programs. Each item is Ok, Info, Warn or Block
#                   and carries an Action line in plain words.
#               Get-ToolkitElevationState - admin awareness (1.1.0): elevated or not,
#                   SYSTEM, whether this user can elevate (member of Administrators with
#                   a filtered token) and what to do about it.
#               Get-ToolkitPowerShell7Status - is PowerShell 7 installed (MSI, Microsoft
#                   Store / MSIX, or on PATH; 1.2.0 finds all of them, in the same order
#                   as the launcher), is that version still supported, and can it be
#                   installed safely on this PC (and how). Result has Source.
#               Write-ToolkitDependencyReport - prints the result: blockers, warnings
#                   and advice (every Ok line too with -ShowAll).
#             -Admin None | Recommended | Required (1.1.0) says how much the tool needs
#             Administrator: Required blocks, Recommended warns and lists what is skipped
#             (-AdminOnlyChecks), None says nothing. The old -RequireAdmin $true still
#             works and means -Admin Required.
#             Read-only. Nothing is installed or changed.
# Source    : Written for all six tools in Powershell-sub-components- 1.6.0.
#             PowerShell facts from Microsoft Learn: "Install PowerShell 7 on Windows",
#             "PowerShell Support Lifecycle", "Differences between Windows PowerShell 5.1
#             and PowerShell 7.x" (read 2026-12-01).
# ============================================================================
Set-StrictMode -Version 2.0

# Supported PowerShell 7 releases and their end of support (PowerShell Support
# Lifecycle, read 2026-12-01). Update this table when Microsoft publishes a new release.
$script:ToolkitPs7Support = @(
    @{ Minor = '7.6'; EndOfSupport = [datetime]'2028-11-14'; Kind = 'LTS' },
    @{ Minor = '7.5'; EndOfSupport = [datetime]'2026-11-10'; Kind = 'Stable' },
    @{ Minor = '7.4'; EndOfSupport = [datetime]'2026-11-10'; Kind = 'LTS' }
)
$script:ToolkitPs7Recommended = '7.6 (LTS)'

function Get-ToolkitDepOsFacts {
    # Build, UBR, installation type and architecture from the 64-bit registry view and
    # the environment, without any other component.
    $f = [ordered]@{ Build = 0; InstallationType = ''; ProductName = ''; Is64BitOS = [Environment]::Is64BitOperatingSystem; Architecture = '' }
    try {
        $view = [Microsoft.Win32.RegistryView]::Default
        if ([Environment]::Is64BitOperatingSystem) { $view = [Microsoft.Win32.RegistryView]::Registry64 }
        $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, $view)
        $k = $base.OpenSubKey('SOFTWARE\Microsoft\Windows NT\CurrentVersion')
        if ($null -ne $k) {
            $b = 0
            if ([int]::TryParse([string]$k.GetValue('CurrentBuildNumber', ''), [ref]$b)) { $f.Build = $b }
            $f.InstallationType = [string]$k.GetValue('InstallationType', '')
            $f.ProductName = [string]$k.GetValue('ProductName', '')
            $k.Close()
        }
        $e = $base.OpenSubKey('SYSTEM\CurrentControlSet\Control\Session Manager\Environment')
        if ($null -ne $e) { $f.Architecture = [string]$e.GetValue('PROCESSOR_ARCHITECTURE', ''); $e.Close() }
        $base.Close()
    } catch {}
    if ($f.Build -eq 0) { try { $f.Build = [Environment]::OSVersion.Version.Build } catch {} }
    if ([string]::IsNullOrEmpty($f.Architecture)) { $f.Architecture = [string]$env:PROCESSOR_ARCHITECTURE }
    return [PSCustomObject]$f
}

function Get-ToolkitElevationState {
    $r = [ordered]@{ IsAdmin = $false; IsSystem = $false; CanElevate = $false; Identity = ''; Advice = '' }
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $r.Identity = $id.Name
        $r.IsSystem = ($id.User.Value -eq 'S-1-5-18')
        $r.IsAdmin = ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        if (-not $r.IsAdmin) {
            # A filtered (UAC) token still lists the Administrators group, marked deny-only.
            $r.CanElevate = (@($id.Groups | Where-Object { $_.Value -eq 'S-1-5-32-544' }).Count -gt 0)
        }
    } catch {}
    if ($r.IsAdmin) { $r.Advice = 'Running as Administrator.' }
    elseif ($r.CanElevate) { $r.Advice = 'Not elevated. Right-click the .cmd file and choose Run as administrator, or answer Y to the elevation prompt.' }
    else { $r.Advice = 'Not elevated, and this account is not an administrator. Sign in as an administrator, or ask one to run the tool.' }
    return [PSCustomObject]$r
}

function Get-ToolkitPowerShell7Status {
    param([datetime]$Now = (Get-Date))
    $os = Get-ToolkitDepOsFacts
    $pf = [string]$env:ProgramW6432
    if ([string]::IsNullOrEmpty($pf)) { $pf = [string]$env:ProgramFiles }
    $msi = ''
    if (-not [string]::IsNullOrEmpty($pf)) { $msi = Join-Path $pf 'PowerShell\7\pwsh.exe' }
    $path = $msi
    $r = [ordered]@{
        Installed = $false; Path = $path; Source = ''; Version = ''; Supported = $null; EndOfSupport = $null
        CanInstall = $false; InstallCommand = ''; Advice = ''; Status = 'Info'
    }
    # Search order (same as the launcher): 1 MSI, 2 pwsh on PATH, 3 the Microsoft Store execution
    # alias, 4 the Store package folder, 5 the Store package list. A Store / MSIX install lives
    # under WindowsApps, never under Program Files, so the MSI path alone misses it.
    $found = ''; $src = ''; $pkgVersion = ''
    if (-not [string]::IsNullOrEmpty($msi) -and (Test-Path -LiteralPath $msi)) { $found = $msi; $src = 'MSI' }
    if ($found -eq '') {
        try {
            $cmd = @(Get-Command -Name 'pwsh' -CommandType Application -ErrorAction SilentlyContinue) | Select-Object -First 1
            if ($null -ne $cmd -and -not [string]::IsNullOrEmpty([string]$cmd.Source)) {
                $found = [string]$cmd.Source
                if ($found -like '*\WindowsApps\*') { $src = 'Store' } else { $src = 'PATH' }
            }
        } catch {}
    }
    if ($found -eq '') {
        $lad = [string]$env:LOCALAPPDATA
        if (-not [string]::IsNullOrEmpty($lad)) {
            $alias = Join-Path $lad 'Microsoft\WindowsApps\pwsh.exe'
            if (Test-Path -LiteralPath $alias) { $found = $alias; $src = 'Store' }
        }
    }
    if ($found -eq '' -and -not [string]::IsNullOrEmpty($pf)) {
        # Listing WindowsApps needs rights the user may not have; failure just means "not found here".
        try {
            $dirs = @(Get-ChildItem -LiteralPath (Join-Path $pf 'WindowsApps') -Directory -Filter 'Microsoft.PowerShell_*__8wekyb3d8bbwe' -ErrorAction Stop | Sort-Object Name)
            foreach ($d in $dirs) {
                $exe = Join-Path $d.FullName 'pwsh.exe'
                if (Test-Path -LiteralPath $exe) { $found = $exe; $src = 'Store' }
            }
        } catch {}
    }
    if ($found -eq '') {
        # Store package list (Windows PowerShell 5.1 and 7 both have Get-AppxPackage; it can be unavailable
        # in some sessions, which is fine).
        try {
            $pkg = @(Get-AppxPackage -Name 'Microsoft.PowerShell' -ErrorAction Stop) | Sort-Object { [version]$_.Version } | Select-Object -Last 1
            if ($null -ne $pkg -and -not [string]::IsNullOrEmpty([string]$pkg.InstallLocation)) {
                $found = Join-Path ([string]$pkg.InstallLocation) 'pwsh.exe'
                $src = 'Store'
                $pkgVersion = [string]$pkg.Version
            }
        } catch {}
    }
    if ($found -ne '') {
        $path = $found
        $r.Path = $found
        $r.Source = $src
        $r.Installed = $true
        try { $r.Version = [string](Get-Item -LiteralPath $path -ErrorAction Stop).VersionInfo.ProductVersion } catch {}
        if ([string]::IsNullOrEmpty($r.Version)) {
            # The Store alias is a reparse point that does not report a file version; ask the package.
            if ($pkgVersion -eq '') {
                try {
                    $pk2 = @(Get-AppxPackage -Name 'Microsoft.PowerShell' -ErrorAction Stop) | Sort-Object { [version]$_.Version } | Select-Object -Last 1
                    if ($null -ne $pk2) { $pkgVersion = [string]$pk2.Version }
                } catch {}
            }
            $r.Version = $pkgVersion
        }
        $mm = [regex]::Match([string]$r.Version, '^(\d+\.\d+)')
        $row = $null
        if ($mm.Success) { $row = @($script:ToolkitPs7Support | Where-Object { $_.Minor -eq $mm.Groups[1].Value }) | Select-Object -First 1 }
        if ($null -ne $row) {
            $r.EndOfSupport = $row.EndOfSupport
            $r.Supported = ($Now -le $row.EndOfSupport)
        } elseif ($mm.Success) {
            $r.Supported = ([version]($mm.Groups[1].Value + '.0') -gt [version]'7.6.0')
        }
    }
    $arch = ([string]$os.Architecture).ToUpperInvariant()
    $isServer = ([string]$os.InstallationType -like 'Server*')
    $isCore = ([string]$os.InstallationType -eq 'Server Core')
    if (-not $os.Is64BitOS -or $arch -eq 'X86') {
        $r.CanInstall = $false
        $r.Advice = 'This is 32-bit Windows. Microsoft publishes PowerShell 7 only for x64 and Arm64, so keep using Windows PowerShell 5.1 (the tool supports it).'
    } else {
        $r.CanInstall = $true
        # Since 7.6.0 winget installs the MSIX (Store) package by default. The launcher and this check
        # both find the MSI and the Store package, so the default winget command is enough; do not
        # add --installer-type wix on a PC that already has the Store copy (that would add a second one).
        if ($isServer -and [int]$os.Build -lt 26100) {
            $r.InstallCommand = 'Download the PowerShell 7.6 MSI (x64 or Arm64) from https://github.com/PowerShell/PowerShell/releases and run it as Administrator (winget is not available on Windows Server 2022 or earlier).'
        } elseif ($isCore) {
            $r.InstallCommand = 'Use the PowerShell 7.6 MSI or ZIP package from https://github.com/PowerShell/PowerShell/releases (winget is only included with Desktop Experience).'
        } else {
            $r.InstallCommand = 'winget install --id Microsoft.PowerShell --source winget'
        }
        if ($r.Installed -and $r.Supported -eq $false) {
            $r.Status = 'Warn'
            $upd = $r.InstallCommand
            if ($r.Source -eq 'Store') { $upd = 'update it in the Microsoft Store (Downloads and updates), or: winget upgrade --id Microsoft.PowerShell' }
            elseif ($r.InstallCommand -like 'winget*') { $upd = 'winget upgrade --id Microsoft.PowerShell' }
            $r.Advice = 'PowerShell ' + $r.Version + ' is out of support. Update it to ' + $script:ToolkitPs7Recommended + ', or run the tool with /ForcePS5. Update: ' + $upd
        } elseif ($r.Installed) {
            $r.Advice = 'PowerShell ' + $r.Version + ' is installed (' + $r.Source + ') and supported.'
        } else {
            $r.Advice = 'PowerShell 7 is not installed. It is optional: this tool runs on Windows PowerShell 5.1. It is safe to add because it installs side by side and does not replace Windows PowerShell 5.1. To install: ' + $r.InstallCommand
        }
    }
    return [PSCustomObject]$r
}

function Test-ToolkitDependencies {
    param(
        [string]$ToolName = 'This tool',
        [int]$MinimumBuild = 10240,
        [int]$MaximumBuild = 0,
        [string]$OutsideBuildAction = '',
        [version]$MinimumPSVersion = '5.1',
        [bool]$AllowServerCore = $true,
        [bool]$RequireAdmin = $false,
        [ValidateSet('None', 'Recommended', 'Required')]
        [string]$Admin = 'None',
        [string[]]$AdminOnlyChecks = @(),
        [bool]$Require64BitProcess = $false,
        [string[]]$Commands = @(),
        [string[]]$OptionalCommands = @(),
        [string[]]$Modules = @(),
        [string[]]$Programs = @(),
        [bool]$IncludePowerShell7Advice = $true
    )
    $items = New-Object System.Collections.Generic.List[object]
    $add = {
        param($Name, $Status, $Detail, $Action)
        $items.Add([PSCustomObject]@{ Name = $Name; Status = $Status; Detail = $Detail; Action = $Action })
    }
    $os = Get-ToolkitDepOsFacts

    # Windows build range: the other edition of the tool covers the rest.
    $b = [int]$os.Build
    $outside = ($b -gt 0 -and ($b -lt $MinimumBuild -or ($MaximumBuild -gt 0 -and $b -gt $MaximumBuild)))
    $range = 'build ' + $MinimumBuild + $(if ($MaximumBuild -gt 0) { ' to ' + $MaximumBuild } else { ' or later' })
    if ($outside) {
        $act = $OutsideBuildAction
        if ([string]::IsNullOrEmpty($act)) { $act = 'Use a Windows version this tool supports (' + $range + ').' }
        & $add 'Windows build' 'Block' ('Build ' + $b + ' is outside ' + $range + '.') $act
    } else {
        & $add 'Windows build' 'Ok' ('Build ' + $b + ' (' + $range + ')') ''
    }

    if ([string]$os.InstallationType -eq 'Server Core') {
        if ($AllowServerCore) { & $add 'Server Core' 'Info' 'Server Core: no desktop programs (Event Viewer, Notepad) to open reports.' 'Copy the report folder to a PC with a desktop to read it.' }
        else { & $add 'Server Core' 'Block' 'This tool needs Windows with a desktop.' 'Run it on Windows Server with Desktop Experience or on Windows 10/11.' }
    }

    # PowerShell version and edition.
    $psv = $PSVersionTable.PSVersion
    $ed = 'Desktop'
    try { $ed = [string]$PSVersionTable.PSEdition } catch {}
    $psName = $(if ($ed -eq 'Core') { 'PowerShell ' } else { 'Windows PowerShell ' }) + $psv.ToString()
    if ($psv -lt $MinimumPSVersion) {
        & $add 'PowerShell version' 'Block' ($psName + ' is older than ' + $MinimumPSVersion + '.') 'Windows PowerShell 5.1 is part of Windows 10 version 1607 (Anniversary Update) and Windows Server 2016 and later. Update Windows to get it.'
    } else {
        & $add 'PowerShell version' 'Ok' $psName ''
    }

    # FullLanguage mode (the launcher checks this too; a direct .ps1 run does not).
    $lm = 'FullLanguage'
    try { $lm = [string]$ExecutionContext.SessionState.LanguageMode } catch {}
    if ($lm -ne 'FullLanguage') {
        & $add 'Language mode' 'Block' ('PowerShell runs in ' + $lm + ' mode (AppLocker or App Control for Business policy).') 'Ask the administrator of this PC to allow the tool, or run it where FullLanguage mode is allowed.'
    }

    # 32-bit PowerShell on 64-bit Windows sees a redirected registry and System32.
    if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
        $st = $(if ($Require64BitProcess) { 'Block' } else { 'Warn' })
        & $add '64-bit PowerShell' $st 'This is 32-bit PowerShell on 64-bit Windows; some modules (BitLocker, Storage, Appx) and System32 programs are not visible.' 'Start the tool from its .cmd file, which opens 64-bit PowerShell, or run %SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe.'
    }

    if ($RequireAdmin) { $Admin = 'Required' }
    $elev = Get-ToolkitElevationState
    if ($Admin -ne 'None' -and -not $elev.IsAdmin) {
        if ($Admin -eq 'Required') {
            & $add 'Administrator' 'Block' 'The session is not elevated.' $elev.Advice
        } else {
            $skipped = ''
            if (@($AdminOnlyChecks).Count -gt 0) { $skipped = ' Skipped without it: ' + (@($AdminOnlyChecks) -join ', ') + '.' }
            & $add 'Administrator' 'Warn' ('Not elevated, so the results are partial.' + $skipped) $elev.Advice
        }
    }

    foreach ($c in @($Commands)) {
        if ([string]::IsNullOrEmpty($c)) { continue }
        if ($null -eq (Get-Command -Name $c -ErrorAction SilentlyContinue)) {
            & $add ('Command ' + $c) 'Block' ($c + ' is not available in ' + $psName + '.') $(if ($ed -eq 'Core') { 'Run the tool with /ForcePS5 to use Windows PowerShell 5.1.' } else { 'This Windows installation is missing a built-in part; run the System Repair Toolkit or DISM /RestoreHealth.' })
        }
    }
    foreach ($c in @($OptionalCommands)) {
        if ([string]::IsNullOrEmpty($c)) { continue }
        if ($null -eq (Get-Command -Name $c -ErrorAction SilentlyContinue)) {
            & $add ('Command ' + $c) 'Warn' ($c + ' is not available; the checks that use it are skipped.') 'Nothing to do unless you need those checks; the Windows feature that provides it may not be installed on this edition.'
        }
    }
    foreach ($m in @($Modules)) {
        if ([string]::IsNullOrEmpty($m)) { continue }
        if ($null -eq (Get-Module -ListAvailable -Name $m -ErrorAction SilentlyContinue)) {
            & $add ('Module ' + $m) 'Warn' ('The built-in ' + $m + ' module is not available.') 'The checks that need it are skipped. It ships with Windows features that may not be installed on this edition.'
        }
    }
    $sysDir = [string][Environment]::SystemDirectory
    foreach ($p in @($Programs)) {
        if ([string]::IsNullOrEmpty($p) -or [string]::IsNullOrEmpty($sysDir)) { continue }
        $full = Join-Path $sysDir $p
        if (-not (Test-Path -LiteralPath $full)) {
            & $add ('Program ' + $p) 'Block' ($p + ' was not found in ' + [Environment]::SystemDirectory + '.') 'This Windows installation is missing a built-in program; run the System Repair Toolkit or DISM /RestoreHealth.'
        }
    }

    $ps7 = $null
    if ($IncludePowerShell7Advice) {
        $ps7 = Get-ToolkitPowerShell7Status
        if ($ps7.Status -eq 'Warn') { & $add 'PowerShell 7' 'Warn' $ps7.Advice '' }
        else { & $add 'PowerShell 7' 'Info' $ps7.Advice '' }
    }

    $blocked = @($items | Where-Object { $_.Status -eq 'Block' }).Count
    $warned = @($items | Where-Object { $_.Status -eq 'Warn' }).Count
    return [PSCustomObject]@{
        ToolName = $ToolName; Ok = ($blocked -eq 0); Blocked = $blocked; Warnings = $warned
        Items = $items.ToArray(); Os = $os; PowerShell7 = $ps7; Elevation = $elev
    }
}

function Write-ToolkitDependencyReport {
    param(
        [Parameter(Mandatory = $true)]$Result,
        [switch]$ShowAll
    )
    $title = '[DEPENDENCIES] ' + $Result.ToolName + ': '
    if ($Result.Blocked -gt 0) { Write-Host ($title + $Result.Blocked + ' blocker(s), ' + $Result.Warnings + ' warning(s)') -ForegroundColor Red }
    elseif ($Result.Warnings -gt 0) { Write-Host ($title + 'ready, ' + $Result.Warnings + ' warning(s)') -ForegroundColor Yellow }
    else { Write-Host ($title + 'ready') -ForegroundColor Green }
    foreach ($i in @($Result.Items)) {
        # Ok lines only with -ShowAll; Info lines (PowerShell 7 advice, Server Core) always.
        if (-not $ShowAll -and $i.Status -eq 'Ok') { continue }
        $color = 'Gray'
        $tag = '[OK]   '
        switch ($i.Status) {
            'Block' { $color = 'Red'; $tag = '[BLOCK]' }
            'Warn'  { $color = 'Yellow'; $tag = '[WARN] ' }
            'Info'  { $color = 'Cyan'; $tag = '[INFO] ' }
        }
        Write-Host ('  ' + $tag + ' ' + $i.Name + ': ' + $i.Detail) -ForegroundColor $color
        if (-not [string]::IsNullOrEmpty([string]$i.Action)) { Write-Host ('          Action: ' + $i.Action) -ForegroundColor $color }
    }
}

# ============================================================================
# Component : Toolkit-SafeHelpers
# Version   : 1.2.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: nothing
# Purpose   : Small StrictMode-safe building blocks used by every tool.
#               Get-ToolkitSafeProperty     - read a property without throwing
#               Get-ToolkitItemCount        - count $null / scalar / array safely
#               Invoke-ToolkitNativeCommand - run an .exe, capture stdout+stderr
#                                             and the exit code without PS 5.1
#                                             NativeCommandError under
#                                             ErrorActionPreference = Stop
#               Test-ToolkitAdministrator   - elevated token check
#               Test-ToolkitInteractiveSession - safe to prompt the user?
#               Get-ToolkitRegValue         - read one registry value or a default
#               Get-ToolkitRegistryItem     - all values of a key, 64-bit view (1.1.0)
#               Test-ToolkitRegistryKey     - key exists, 64-bit view (1.1.0)
#             1.2.0: Invoke-ToolkitNativeCommand writes the command line, exit code,
#             duration and output size to the run log (Write-ToolkitTrace from
#             Toolkit-Log, when that component is present; nothing is shown on screen).
#             1.1.0: a 32-bit PowerShell on 64-bit Windows sees HKLM\SOFTWARE
#             through WOW6432Node, where CurrentVersion lacks values such as
#             UBR and InstallDate and the servicing keys do not exist. The two
#             new functions always read the native (64-bit) view, and
#             Get-ToolkitRegValue now uses them.
# Source    : Windows11-EventViewer-Diagnostic v2.5.0 (Common-Helpers.ps1),
#             and Audit Mode v3.1.0 (Get-RegVal), renamed with the Toolkit-
#             prefix. Behaviour is unchanged.
# ============================================================================
Set-StrictMode -Version 2.0

function Get-ToolkitSafeProperty {
    param(
        [Parameter(Mandatory = $false)]
        $InputObject,
        [Parameter(Mandatory = $true)]
        [string]$PropertyName,
        [Parameter(Mandatory = $false)]
        $DefaultValue = $null
    )
    if ($null -eq $InputObject) { return $DefaultValue }
    $prop = $InputObject.PSObject.Properties[$PropertyName]
    if ($null -eq $prop) { return $DefaultValue }
    if ($null -eq $prop.Value) { return $DefaultValue }
    return $prop.Value
}

function Get-ToolkitItemCount {
    param(
        [Parameter(Mandatory = $false)]
        $Items
    )
    if ($null -eq $Items) { return 0 }
    if ($Items -is [System.Array]) { return $Items.Count }
    if ($Items -is [System.Collections.ICollection]) { return $Items.Count }
    return 1
}

function Invoke-ToolkitNativeCommand {
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,
        [Parameter(Mandatory = $false)]
        [string[]]$Arguments = @()
    )
    $prevEap = $ErrorActionPreference
    $lines = New-Object System.Collections.Generic.List[string]
    $code = -1
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        $ErrorActionPreference = 'Continue'
        $rawOut = @(& $FilePath @Arguments 2>&1)
        $code = $LASTEXITCODE
        foreach ($item in $rawOut) {
            if ($null -ne $item) {
                $lines.Add([string]$item)
            }
        }
    } catch {
        $lines.Add($_.Exception.Message)
        if ($code -eq 0 -or $code -eq -1) { $code = 1 }
    } finally {
        $ErrorActionPreference = $prevEap
    }
    if (Test-Path -LiteralPath 'Function:\Write-ToolkitTrace') {
        Write-ToolkitTrace 'CMD' ($FilePath + ' ' + ($Arguments -join ' ') + ' => exit ' + $code + ', ' + $lines.Count + ' line(s), ' + [int]$sw.Elapsed.TotalMilliseconds + ' ms')
    }
    return [PSCustomObject]@{
        ExitCode = $code
        Output   = @($lines.ToArray())
    }
}

function Test-ToolkitAdministrator {
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($id)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {
        return $false
    }
}

function Test-ToolkitInteractiveSession {
    if ($env:TOOLKIT_NONINTERACTIVE -eq '1') { return $false }
    try {
        if (-not [Environment]::UserInteractive) { return $false }
        if ([Console]::IsInputRedirected) { return $false }
        return $true
    } catch {
        return $false
    }
}

function ConvertTo-ToolkitNativeRegPath {
    param([string]$Path)
    $m = [regex]::Match($Path, '^(?i)(HKLM|HKEY_LOCAL_MACHINE|HKCU|HKEY_CURRENT_USER):?\\(.*)$')
    if (-not $m.Success) { return $null }
    $hive = [Microsoft.Win32.RegistryHive]::LocalMachine
    if ($m.Groups[1].Value -match '^(?i)HKCU|HKEY_CURRENT_USER$') { $hive = [Microsoft.Win32.RegistryHive]::CurrentUser }
    return @($hive, $m.Groups[2].Value.TrimEnd('\'))
}

function Open-ToolkitNativeRegKey {
    param([string]$Path)
    $parts = ConvertTo-ToolkitNativeRegPath -Path $Path
    if ($null -eq $parts) { return $null }
    $view = [Microsoft.Win32.RegistryView]::Default
    if ([Environment]::Is64BitOperatingSystem) { $view = [Microsoft.Win32.RegistryView]::Registry64 }
    $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey($parts[0], $view)
    try {
        return $base.OpenSubKey($parts[1], $false)
    } finally {
        $base.Dispose()
    }
}

function Test-ToolkitRegistryKey {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )
    try {
        $k = Open-ToolkitNativeRegKey -Path $Path
        if ($null -eq $k) {
            if ($null -eq (ConvertTo-ToolkitNativeRegPath -Path $Path)) { return (Test-Path -LiteralPath $Path) }
            return $false
        }
        $k.Dispose()
        return $true
    } catch {
        return (Test-Path -LiteralPath $Path)
    }
}

function Get-ToolkitRegistryItem {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )
    try {
        $k = Open-ToolkitNativeRegKey -Path $Path
        if ($null -eq $k) {
            if ($null -eq (ConvertTo-ToolkitNativeRegPath -Path $Path)) {
                return (Get-ItemProperty -LiteralPath $Path -ErrorAction Stop)
            }
            return $null
        }
        try {
            $h = [ordered]@{}
            foreach ($n in $k.GetValueNames()) {
                $key = $n
                if ([string]::IsNullOrEmpty($key)) { $key = '(default)' }
                $h[$key] = $k.GetValue($n, $null, [Microsoft.Win32.RegistryValueOptions]::None)
            }
            return [PSCustomObject]$h
        } finally {
            $k.Dispose()
        }
    } catch {
        try { return (Get-ItemProperty -LiteralPath $Path -ErrorAction Stop) } catch { return $null }
    }
}

function Get-ToolkitRegValue {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [Parameter(Mandatory = $true)]
        [string]$Name,
        [Parameter(Mandatory = $false)]
        $DefaultValue = $null
    )
    $item = Get-ToolkitRegistryItem -Path $Path
    if ($null -eq $item) { return $DefaultValue }
    return (Get-ToolkitSafeProperty -InputObject $item -PropertyName $Name -DefaultValue $DefaultValue)
}

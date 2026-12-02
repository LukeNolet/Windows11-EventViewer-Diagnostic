# ============================================================================
# Component : Toolkit-RegistryTree
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: SafeHelpers (Get-ToolkitItemCount)
# Purpose   : Read registry keys in the native 64-bit view and say WHY a key has no
#             data: Present, Empty, MissingKey, AccessDenied or Error.
#               Get-ToolkitRegistryKeyState - one key: Status, Values, SubKeys, Error
#               Get-ToolkitRegistryTree     - a key and its sub-keys, breadth first,
#                                             with depth and key-count limits
#               Get-ToolkitDictValue        - value from a hashtable / ordered dictionary
#                                             or a default
#               Test-ToolkitGuid, ConvertTo-ToolkitGuidKey - GUID-named keys
#             Get-ToolkitRegistryItem returns $null for both a missing key and a key
#             the session may not read; diagnostics must tell those apart.
# Source    : Windows11-Intune-MDM-Diagnostic 1.0.0, renamed with the Toolkit-
#             prefix. Written there first, moved here so later tools reuse it.
# ============================================================================
Set-StrictMode -Version 2.0

# --- Registry (native 64-bit view, with access-denied detection) --------------
# Get-ToolkitRegistryItem returns $null for both "missing" and "denied"; the
# enrollment checks must tell those apart, so this local reader reports the
# status of every key: Present, Empty, MissingKey or AccessDenied.
function Open-ToolkitRegistryKeyChecked {
    param([Parameter(Mandatory = $true)][string]$Path)
    $m = [regex]::Match($Path, '^(?i)(HKLM|HKEY_LOCAL_MACHINE|HKCU|HKEY_CURRENT_USER|HKU|HKEY_USERS):?\\(.*)$')
    if (-not $m.Success) { throw ('Unsupported registry path: ' + $Path) }
    $hiveName = $m.Groups[1].Value.ToUpperInvariant()
    $hive = [Microsoft.Win32.RegistryHive]::LocalMachine
    if ($hiveName -eq 'HKCU' -or $hiveName -eq 'HKEY_CURRENT_USER') { $hive = [Microsoft.Win32.RegistryHive]::CurrentUser }
    if ($hiveName -eq 'HKU' -or $hiveName -eq 'HKEY_USERS') { $hive = [Microsoft.Win32.RegistryHive]::Users }
    $view = [Microsoft.Win32.RegistryView]::Default
    if ([Environment]::Is64BitOperatingSystem) { $view = [Microsoft.Win32.RegistryView]::Registry64 }
    $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey($hive, $view)
    try {
        return $base.OpenSubKey($m.Groups[2].Value.TrimEnd('\'), $false)
    } finally {
        $base.Dispose()
    }
}

function Get-ToolkitRegistryKeyState {
    param([Parameter(Mandatory = $true)][string]$Path)
    $state = [ordered]@{ Path = $Path; Status = 'MissingKey'; Values = [ordered]@{}; SubKeys = @(); Error = '' }
    $k = $null
    try {
        $k = Open-ToolkitRegistryKeyChecked -Path $Path
    } catch [System.Security.SecurityException] {
        $state.Status = 'AccessDenied'; $state.Error = $_.Exception.Message
        return [PSCustomObject]$state
    } catch [System.UnauthorizedAccessException] {
        $state.Status = 'AccessDenied'; $state.Error = $_.Exception.Message
        return [PSCustomObject]$state
    } catch {
        $state.Status = 'Error'; $state.Error = $_.Exception.Message
        return [PSCustomObject]$state
    }
    if ($null -eq $k) { return [PSCustomObject]$state }
    try {
        foreach ($n in $k.GetValueNames()) {
            $name = $n
            if ([string]::IsNullOrEmpty($name)) { $name = '(default)' }
            try {
                $v = $k.GetValue($n, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                if ($v -is [byte[]]) { $v = 'hex:' + (($v | Select-Object -First 64 | ForEach-Object { $_.ToString('x2') }) -join '') }
                elseif ($v -is [string[]]) { $v = ($v -join ' | ') }
                $state.Values[$name] = $v
            } catch {
                $state.Values[$name] = '<unreadable: ' + $_.Exception.Message + '>'
            }
        }
        try { $state.SubKeys = @($k.GetSubKeyNames()) } catch { $state.SubKeys = @(); $state.Error = $_.Exception.Message }
        if ($state.Values.Count -eq 0 -and (Get-ToolkitItemCount $state.SubKeys) -eq 0) { $state.Status = 'Empty' } else { $state.Status = 'Present' }
    } finally {
        $k.Dispose()
    }
    return [PSCustomObject]$state
}

function Get-ToolkitRegistryTree {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [ValidateRange(0, 6)][int]$MaxDepth = 3,
        [ValidateRange(1, 20000)][int]$MaxKeys = 2000
    )
    $out = New-Object System.Collections.Generic.List[object]
    $queue = New-Object System.Collections.Generic.Queue[object]
    $queue.Enqueue(@($Path, 0))
    while ($queue.Count -gt 0 -and $out.Count -lt $MaxKeys) {
        $item = $queue.Dequeue()
        $st = Get-ToolkitRegistryKeyState -Path $item[0]
        $out.Add($st)
        if ($st.Status -eq 'Present' -and $item[1] -lt $MaxDepth) {
            foreach ($sk in @($st.SubKeys)) { $queue.Enqueue(@(($item[0] + '\' + $sk), ($item[1] + 1))) }
        }
    }
    return @($out.ToArray())
}

function Get-ToolkitDictValue {
    param($Dictionary, [string]$Name, $Default = $null)
    if ($null -eq $Dictionary) { return $Default }
    if ($Dictionary.Contains($Name)) { return $Dictionary[$Name] }
    return $Default
}

function Test-ToolkitGuid {
    param([AllowEmptyString()][string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return $false }
    return ($Text -match '^\{?[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}\}?$')
}

function ConvertTo-ToolkitGuidKey {
    param([AllowEmptyString()][string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return '' }
    return $Text.Trim('{', '}', ' ').ToUpperInvariant()
}

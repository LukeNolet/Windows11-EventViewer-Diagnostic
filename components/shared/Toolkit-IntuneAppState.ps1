# ============================================================================
# Component : Toolkit-IntuneAppState
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: SafeHelpers, HResult, RegistryTree, RegistrySnapshot
# Purpose   : Intune app and script deployment results (read-only).
#               Get-ToolkitIntuneExtensionState - Intune Management Extension: Win32
#                   app enforcement state and error codes, PowerShell script results,
#                   the log files and recent error lines; can copy the logs.
#               Get-ToolkitMsiLobState - MSI line-of-business apps from the
#                   EnterpriseDesktopAppManagement CSP with Status and LastError.
# Source    : Windows11-Intune-MDM-Diagnostic 1.1.0, renamed with the Toolkit-
#             prefix so the Event Viewer tool or an all-in-one script can
#             include it unchanged.
# ============================================================================
Set-StrictMode -Version 2.0

# Intune Management Extension: Win32 app and script results, and its logs.
function Get-ToolkitIntuneExtensionState {
    param([string]$OutputDir = '', [bool]$CopyLogs = $false)
    $st = [ordered]@{ Installed = $false; Win32Apps = @(); Win32AppCount = 0; Win32AppFailures = 0; ScriptPolicies = 0; ScriptFailures = 0
        Logs = @(); ErrorLines = @(); LogsCopiedTo = ''; DeniedKeys = 0; Notes = @() }
    $base = 'HKLM:\SOFTWARE\Microsoft\IntuneManagementExtension'
    $root = Get-ToolkitRegistryKeyState -Path $base
    if ($root.Status -eq 'AccessDenied') { $st.DeniedKeys++ }
    $st.Installed = ($root.Status -eq 'Present') -or (Test-Path -LiteralPath (Join-Path ${env:ProgramFiles(x86)} 'Microsoft Intune Management Extension'))
    $apps = New-Object System.Collections.Generic.List[object]
    $w = Get-ToolkitRegistrySnapshot -Path ($base + '\Win32Apps') -MaxDepth 3 -MaxKeys 1500
    $st.DeniedKeys += $w.DeniedKeys
    foreach ($r in @($w.Rows | Where-Object { $_.ValueName -eq 'EnforcementStateMessage' })) {
        $enf = ''; $err = ''
        try { $j = $r.ValueData | ConvertFrom-Json; $enf = [string](Get-ToolkitSafeProperty $j 'EnforcementState' ''); $err = [string](Get-ToolkitSafeProperty $j 'ErrorCode' '') } catch {}
        $appKey = Split-Path -Leaf $r.KeyPath
        if ($appKey -eq 'EnforcementStateMessage') { $appKey = Split-Path -Leaf (Split-Path -Parent $r.KeyPath) }
        $hex = ''
        if ($err -and $err -ne '0') { $hex = ConvertTo-ToolkitHResult $err }
        $apps.Add([PSCustomObject]@{ App = $appKey; EnforcementState = $enf; ErrorCode = $hex; ErrorName = $(if ($hex) { Format-ToolkitHResultList @($hex) } else { '' }) })
    }
    $st.Win32Apps = @($apps.ToArray())
    $st.Win32AppCount = $apps.Count
    $st.Win32AppFailures = @($apps | Where-Object { $_.ErrorCode }).Count
    $s = Get-ToolkitRegistrySnapshot -Path ($base + '\SideCarPolicies\Scripts\Reports') -MaxDepth 3 -MaxKeys 800
    $st.DeniedKeys += $s.DeniedKeys
    $res = @($s.Rows | Where-Object { $_.ValueName -eq 'Result' })
    $st.ScriptPolicies = $res.Count
    $st.ScriptFailures = @($res | Where-Object { $_.ValueData -match '(?i)fail' }).Count
    $logDir = Join-Path $env:ProgramData 'Microsoft\IntuneManagementExtension\Logs'
    if (Test-Path -LiteralPath $logDir) {
        try {
            $files = @(Get-ChildItem -LiteralPath $logDir -Filter '*.log' -File -ErrorAction Stop | Sort-Object LastWriteTime -Descending)
            $st.Logs = @($files | ForEach-Object { [PSCustomObject]@{ Name = $_.Name; SizeKB = [Math]::Round($_.Length / 1KB, 1); LastWrite = $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss') } })
            $lines = New-Object System.Collections.Generic.List[string]
            foreach ($n in @('IntuneManagementExtension.log', 'AgentExecutor.log', 'AppWorkload.log')) {
                $p = Join-Path $logDir $n
                if (-not (Test-Path -LiteralPath $p)) { continue }
                try {
                    foreach ($l in @(Get-Content -LiteralPath $p -Tail 3000 -ErrorAction Stop | Where-Object { $_ -match '(?i)\berror\b|exception|failed' } | Select-Object -Last 25)) {
                        $t = $l
                        if ($t.Length -gt 400) { $t = $t.Substring(0, 400) }
                        $lines.Add($n + ': ' + $t)
                    }
                } catch { $st.Notes = @($st.Notes) + @($n + ': ' + $_.Exception.Message) }
            }
            $st.ErrorLines = @($lines.ToArray())
            if ($CopyLogs -and $OutputDir) {
                $dest = Join-Path $OutputDir 'IME_Logs'
                [void](New-Item -ItemType Directory -Path $dest -Force)
                foreach ($f in $files) { try { Copy-Item -LiteralPath $f.FullName -Destination $dest -ErrorAction Stop } catch {} }
                $st.LogsCopiedTo = $dest
            }
        } catch {
            $st.Notes = @($st.Notes) + @('IME logs: ' + $_.Exception.Message)
            if ($_.Exception -is [System.UnauthorizedAccessException]) { $st.DeniedKeys++ }
        }
    }
    return [PSCustomObject]$st
}

# MSI line-of-business apps delivered by MDM (EnterpriseDesktopAppManagement CSP).
function Get-ToolkitMsiLobState {
    $snap = Get-ToolkitRegistrySnapshot -Path 'HKLM:\SOFTWARE\Microsoft\EnterpriseDesktopAppManagement' -MaxDepth 3 -MaxKeys 600
    $apps = New-Object System.Collections.Generic.List[object]
    foreach ($g in @($snap.Rows | Group-Object KeyPath)) {
        $vals = @{}
        foreach ($r in $g.Group) { $vals[$r.ValueName] = $r.ValueData }
        if (-not ($vals.ContainsKey('Status') -or $vals.ContainsKey('LastError'))) { continue }
        $le = ''
        if ($vals.ContainsKey('LastError') -and $vals['LastError'] -and $vals['LastError'] -ne '0') { $le = ConvertTo-ToolkitHResult $vals['LastError'] }
        $apps.Add([PSCustomObject]@{ ProductCode = (Split-Path -Leaf $g.Name); Status = [string]$vals['Status']; LastError = $le; LastErrorName = $(if ($le) { Format-ToolkitHResultList @($le) } else { '' }) })
    }
    return [PSCustomObject]@{ Present = $snap.Present; Apps = @($apps.ToArray()); Failures = @($apps | Where-Object { $_.LastError }).Count; DeniedKeys = $snap.DeniedKeys }
}

# ============================================================================
# Component : Toolkit-SecureBootStatus
# Version   : 1.0.1
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: nothing (read-only registry access)
# Purpose   : One shared, read-only interpretation of the Windows UEFI CA 2023
#             (Secure Boot certificate) servicing state, so every tool reports
#             the same verdict. Matches the logic of
#             Windows11-SecureBoot2023-Audit-Enroll v3.1.0 (Check-SecureBoot2023):
#               UEFICA2023Status  Updated                -> OK
#                                 InProgress / PendingReboot -> Staged (info)
#                                 NotStarted / not set   -> NotStarted (info:
#                                                           Windows services it
#                                                           automatically)
#               WindowsUEFICA2023Capable 0 / 1 / 2       -> informational
#               UEFICA2023Error   non-zero               -> Attention
#               UEFICA2023Status  Failed                 -> Attention (1.0.1)
#               UEFISecureBootEnabled 0                  -> Attention
#             Only a disabled Secure Boot or a recorded servicing error is
#             "needs attention". A PC that simply has not received the 2023
#             certificates yet is NOT a fault (earlier Event Viewer builds
#             flagged it, which produced false "ATTENTION NEEDED" banners).
# ============================================================================
Set-StrictMode -Version 2.0

function Get-ToolkitSecureBootState {
    $result = [ordered]@{
        Enabled        = 'Unknown'
        Status         = ''
        Capable        = ''
        ErrorCode      = ''
        ErrorEvent     = ''
        Verdict        = 'Unknown'
        NeedsAttention = $false
        Summary        = ''
        ReadError      = ''
    }
    try {
        $statePath = 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State'
        if (Test-Path -LiteralPath $statePath) {
            $st = Get-ItemProperty -LiteralPath $statePath -ErrorAction Stop
            $p = $st.PSObject.Properties['UEFISecureBootEnabled']
            if ($null -ne $p -and $null -ne $p.Value) { $result.Enabled = [string]$p.Value }
        } else {
            $result.Enabled = 'NotSupported'
        }
        $svcPath = 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\Servicing'
        if (Test-Path -LiteralPath $svcPath) {
            $sv = Get-ItemProperty -LiteralPath $svcPath -ErrorAction Stop
            foreach ($pair in @(@('Status', 'UEFICA2023Status'), @('Capable', 'WindowsUEFICA2023Capable'), @('ErrorCode', 'UEFICA2023Error'), @('ErrorEvent', 'UEFICA2023ErrorEvent'))) {
                $p = $sv.PSObject.Properties[$pair[1]]
                if ($null -ne $p -and $null -ne $p.Value) { $result[$pair[0]] = [string]$p.Value }
            }
        }
    } catch {
        $result.ReadError = $_.Exception.Message
    }

    $errInt = [int64]0
    $hasErr = $false
    if (-not [string]::IsNullOrWhiteSpace($result.ErrorCode)) {
        if ([int64]::TryParse($result.ErrorCode, [ref]$errInt)) { $hasErr = ($errInt -ne 0) } else { $hasErr = $true }
    }

    if ($result.Enabled -eq '0') {
        $result.Verdict = 'SecureBootDisabled'
        $result.NeedsAttention = $true
        $result.Summary = 'Secure Boot is disabled in firmware.'
    } elseif ($hasErr -or $result.Status -eq 'Failed') {
        $result.Verdict = 'ServicingError'
        $result.NeedsAttention = $true
        if ($hasErr) {
            $result.Summary = 'Secure Boot 2023 certificate servicing recorded error ' + $result.ErrorCode + $(if ($result.ErrorEvent) { ' (event ' + $result.ErrorEvent + ')' } else { '' }) + '.'
        } else {
            $result.Summary = 'Secure Boot 2023 certificate servicing reported status Failed' + $(if ($result.ErrorEvent) { ' (event ' + $result.ErrorEvent + ')' } else { '' }) + '.'
        }
    } elseif ($result.Status -eq 'Updated') {
        $result.Verdict = 'Updated'
        $result.Summary = 'Windows UEFI CA 2023 certificates are applied.'
    } elseif ($result.Status -eq 'InProgress' -or $result.Status -eq 'PendingReboot') {
        $result.Verdict = 'Staged'
        $result.Summary = 'Secure Boot 2023 certificate update is staged (' + $result.Status + '); it completes over the next reboot(s).'
    } elseif ($result.Enabled -eq 'NotSupported') {
        $result.Verdict = 'NotSupported'
        $result.Summary = 'Secure Boot state key not present (legacy BIOS or unsupported VM).'
    } else {
        $result.Verdict = 'NotStarted'
        $result.Summary = 'Secure Boot 2023 certificate update has not started yet; Windows Update services it automatically.'
    }
    return [PSCustomObject]$result
}

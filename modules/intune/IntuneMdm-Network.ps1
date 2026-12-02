# ============================================================================
# Component : IntuneMdm-Network
# Version   : 1.2.1
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Phases J and K: network reachability and Windows component integrity.
#             Embedded unchanged into the launcher by tools/sync-components.mjs.
# ============================================================================
# ===========================================================================
# Phase J - Network connectivity (read-only)
# Host names from Microsoft Learn: Network endpoints for Microsoft Intune,
# Windows Autopilot requirements, Diagnose MDM enrollment failures.
# ===========================================================================
$script:ImdEndpoints = @(
    @{ Host = 'login.microsoftonline.com'; Purpose = 'Microsoft Entra authentication'; Port = 443 },
    @{ Host = 'enterpriseregistration.windows.net'; Purpose = 'Microsoft Entra device registration'; Port = 443 },
    @{ Host = 'enrollment.manage.microsoft.com'; Purpose = 'Intune enrollment discovery'; Port = 443 },
    @{ Host = 'EnterpriseEnrollment.manage.microsoft.com'; Purpose = 'Intune enrollment'; Port = 443 },
    @{ Host = 'manage.microsoft.com'; Purpose = 'Intune management service'; Port = 443 },
    @{ Host = 'graph.microsoft.com'; Purpose = 'Microsoft Graph (used by Intune components)'; Port = 443 },
    @{ Host = 'ztd.dds.microsoft.com'; Purpose = 'Windows Autopilot deployment service'; Port = 443 },
    @{ Host = 'login.live.com'; Purpose = 'Windows Autopilot / device authentication'; Port = 443 },
    @{ Host = 'www.msftconnecttest.com'; Purpose = 'Network Connectivity Status Indicator (NCSI), HTTP'; Port = 80 }
)

function Get-ImdNetworkDiagnostics {
    param($Context)
    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($ep in $script:ImdEndpoints) {
        $h = $ep.Host
        $dns = 'NotResolved'; $addr = ''
        try { $a = @([System.Net.Dns]::GetHostAddresses($h)); if ($a.Count -gt 0) { $dns = 'Resolved'; $addr = [string]$a[0] } } catch { $dns = 'Failed: ' + $_.Exception.Message }
        $tcp = 'NotTested'; $tls = $null; $http = 'NotTested'
        if ($dns -eq 'Resolved') {
            $tcp = Test-ToolkitTcpPort -HostName $h -Port $ep.Port
            if ($tcp -eq 'Connected') {
                if ($ep.Port -eq 443) {
                    $tls = Test-ToolkitTlsHandshake -HostName $h
                    if ($tls.Result -eq 'TlsOk') { $http = Test-ToolkitHttpReachability -Url ('https://' + $h + '/') }
                } else {
                    $http = Test-ToolkitHttpReachability -Url ('http://' + $h + '/connecttest.txt')
                }
            }
        }
        $stage = 'OK'
        if ($dns -ne 'Resolved') { $stage = 'DNS' }
        elseif ($tcp -ne 'Connected') { $stage = 'TCP' }
        elseif ($null -ne $tls -and $tls.Result -ne 'TlsOk') { $stage = 'TLS' }
        elseif ($http -notmatch '^HTTP ') { $stage = 'HTTP' }
        $rows.Add([PSCustomObject]@{
            Host = $h; Purpose = $ep.Purpose; Port = $ep.Port; Dns = $dns; Address = $addr; Tcp = $tcp
            Tls = $(if ($null -ne $tls) { $tls.Result } else { 'n/a' }); TlsPolicyErrors = $(if ($null -ne $tls) { $tls.PolicyErrors } else { '' })
            TlsIssuer = $(if ($null -ne $tls) { $tls.Issuer } else { '' }); Http = $http; FailedStage = $stage
            Note = 'A HTTP response (even 401/403/404) proves HTTP reachability only; authenticated service access is shown by enrollment and sync events.'
        })
    }
    $proxy = Get-ToolkitProxyConfiguration -IsSystem $Context.IsSystem
    $tlsIssues = @($rows | Where-Object { $_.Tls -eq 'TlsFailed' })
    return [PSCustomObject]@{
        Endpoints = @($rows.ToArray()); Proxy = $proxy
        AllRequiredOk = (@($rows | Where-Object { $_.FailedStage -ne 'OK' }).Count -eq 0)
        Failures = @($rows | Where-Object { $_.FailedStage -ne 'OK' } | ForEach-Object { $_.Host + ' (' + $_.FailedStage + ')' })
        PossibleTlsInspection = ($tlsIssues.Count -gt 0)
        Note = 'Microsoft Learn: SSL traffic inspection is not supported for *.manage.microsoft.com and *.dm.microsoft.com.'
    }
}

# ===========================================================================
# Phase K - Windows component integrity
# ===========================================================================
$script:ImdManagementBinaries = @('windows.internal.management.dll', 'DeviceEnroller.exe', 'omadmclient.exe', 'dmenrollengine.dll', 'MdmDiagnosticsTool.exe', 'dsregcmd.exe')

function Get-ImdComponentIntegrity {
    param([Parameter(Mandatory = $true)]$Context, $ServiceCrash, [int]$LookbackDays = 30, [string]$LogDir = '')
    $ci = [ordered]@{ DismCheckHealth = 'NotRun'; SfcVerify = 'NotRun'; SfcReason = ''; Binaries = @(); Cbs = $null; FailedUpdates = @(); PendingServicing = @(); Notes = @() }
    $notes = New-Object System.Collections.Generic.List[string]
    $ci.Binaries = Get-ToolkitFileSignatureInfo -Names $script:ImdManagementBinaries
    $ci.Cbs = Get-ToolkitCbsSummary
    try {
        $tl = Get-ToolkitUpdateTimeline -Since ((Get-Date).AddDays(-1 * $LookbackDays))
        $ci.FailedUpdates = @($tl.FailedInWindow | ForEach-Object { [PSCustomObject]@{ Date = $_.DateText; KB = $_.KB; HResult = $_.HResult; Title = $_.Title } })
    } catch { $notes.Add('Update history: ' + $_.Exception.Message) }
    try { $rb = Get-ToolkitPendingReboot; $ci.PendingServicing = @($rb.Reasons) } catch {}
    if (-not $Context.IsAdmin) {
        $notes.Add('DISM and SFC checks need Administrator; skipped in this context.')
        $ci.Notes = @($notes.ToArray())
        return [PSCustomObject]$ci
    }
    $dism = Invoke-ToolkitProcessWithActivity -FilePath (Join-Path ([Environment]::SystemDirectory) 'dism.exe') -ArgumentList '/Online /Cleanup-Image /CheckHealth' -Label 'DISM CheckHealth (read-only)' -Quiet
    $ci.DismCheckHealth = ConvertFrom-ToolkitDismCheckHealth -Lines @($dism.Output) -ExitCode $dism.ExitCode
    # SFC /VERIFYONLY only when justified: DISM reports damage, a management
    # binary has an invalid signature, or the enrollment service keeps crashing.
    $badSig = @($ci.Binaries | Where-Object { $_.Exists -and $_.Signature -and $_.Signature -ne 'Valid' })
    $reason = ''
    if ($ci.DismCheckHealth -eq 'Repairable' -or $ci.DismCheckHealth -eq 'NotRepairable') { $reason = 'DISM CheckHealth reported ' + $ci.DismCheckHealth }
    elseif ($badSig.Count -gt 0) { $reason = 'Signature not valid: ' + (@($badSig | ForEach-Object { $_.File }) -join ', ') }
    elseif ($null -ne $ServiceCrash -and (Test-ToolkitCurrentStatus $ServiceCrash.Status) -and $ServiceCrash.Count -ge 3) { $reason = 'DmEnrollmentSvc crashes are current (' + $ServiceCrash.Count + ', ' + $ServiceCrash.Status + ')' }
    if ($reason) {
        $ci.SfcReason = $reason
        $sfc = Invoke-ToolkitProcessWithActivity -FilePath (Join-Path ([Environment]::SystemDirectory) 'sfc.exe') -ArgumentList '/VERIFYONLY' -Label 'SFC VerifyOnly (read-only)' -Quiet
        $ci.SfcVerify = ConvertFrom-ToolkitSfcVerify -Lines @($sfc.Output) -ExitCode $sfc.ExitCode
    } else {
        $ci.SfcReason = 'Not justified by the evidence (DISM healthy, signatures valid, no current service crashes).'
    }
    $notes.Add('Version differences between Windows files are normal servicing and are not treated as corruption.')
    $ci.Notes = @($notes.ToArray())
    return [PSCustomObject]$ci
}

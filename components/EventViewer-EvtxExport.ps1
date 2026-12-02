# ============================================================================
# Component : EventViewer-EvtxExport
# Version   : 2.14.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Portable .evtx exports (wevtutil epl, al, localemetadata).
#             Embedded unchanged into both launchers by tools/sync-components.mjs.
# ============================================================================
# ============================================================================
# MODULE 6: PORTABLE .EVTX EXPORTS (WEVTUTIL EPL + WEVTUTIL AL / LOCALEMETADATA)
# ============================================================================
function Export-EvdPortableEvtxLogs {
    param(
        [Parameter(Mandatory = $true)]
        [string]$EvtxDir,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]]$Notes,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [string[]]$ExtraChannels = @()
    )
    Enter-EvdStep -Label 'Exporting portable .evtx event logs (wevtutil epl + al)'
    [void](New-Item -ItemType Directory -Path $EvtxDir -Force)

    $wevtutil = Join-Path $env:SystemRoot 'System32\wevtutil.exe'
    $channels = @(
        'System',
        'Application',
        'Setup',
        'Microsoft-Windows-WindowsUpdateClient/Operational',
        'Microsoft-Windows-Ntfs/Operational',
        'Microsoft-Windows-Diagnostics-Performance/Operational',
        'Microsoft-Windows-DriverFrameworks-UserMode/Operational'
    )
    # Optional channels (Hyper-V, DxgKrnl, WSL) for a PC with NVIDIA, WSL or Docker; a channel this PC
    # does not have is skipped below like any other (wevtutil gl fails), and the manifest says so.
    foreach ($extra in @($ExtraChannels)) {
        if (-not [string]::IsNullOrWhiteSpace($extra) -and ($channels -notcontains $extra)) { $channels += $extra }
    }

    $manifest = [System.Collections.Generic.List[object]]::new()
    $idx = 0
    $totalCh = Get-ToolkitItemCount $channels
    foreach ($ch in $channels) {
        $idx++
        Write-ToolkitActivityStatus -Text ('Exporting ' + $ch + ' (' + $idx + ' of ' + $totalCh + ')')

        $safeName = ($ch -replace '[\\/:\*\?"<>\|]', '_')
        $outEvtx = Join-Path $EvtxDir ($safeName + '.evtx')

        $glRes = Invoke-ToolkitNativeCommand -FilePath $wevtutil -Arguments @('gl', $ch)
        if ($glRes.ExitCode -ne 0) {
            Write-Host ('  - [SKIP] ' + $ch + ' (channel not present on this OS edition)') -ForegroundColor DarkGray
            $manifest.Add([PSCustomObject]@{ Channel = $ch; Enabled = 'NotPresent'; ExportExitCode = $glRes.ExitCode; ArchiveExitCode = ''; SizeMB = 0; Status = 'Skipped-NotPresent' })
            continue
        }

        [object[]]$enabledLine = @($glRes.Output | Where-Object { $_ -match '^\s*enabled\s*:' } | Select-Object -First 1)
        $isEnabled = $(if ((Get-ToolkitItemCount $enabledLine) -gt 0) { (([string]$enabledLine[0] -split ':', 2)[1]).Trim() } else { 'Unknown' })

        $eplRes = Invoke-ToolkitNativeCommand -FilePath $wevtutil -Arguments @('epl', $ch, $outEvtx, '/ow:true')
        if ($eplRes.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $outEvtx)) {
            $errText = ($eplRes.Output -join ' ').Trim()
            $failStatus = $(if ($isEnabled -eq 'false') { 'Skipped-Disabled' } else { 'ExportFailed' })
            if ($failStatus -eq 'Skipped-Disabled') {
                Write-Host ('  - [SKIP] ' + $ch + ' (channel disabled and has no active log file)') -ForegroundColor DarkGray
            } else {
                Write-Host ('  - [WARN] Failed to export ' + $ch + ' (exit ' + $eplRes.ExitCode + ')') -ForegroundColor Yellow
                if ($null -ne $Notes) { $Notes.Add("wevtutil epl failed for $ch (exit $($eplRes.ExitCode)): $errText") }
            }
            $manifest.Add([PSCustomObject]@{ Channel = $ch; Enabled = $isEnabled; ExportExitCode = $eplRes.ExitCode; ArchiveExitCode = ''; SizeMB = 0; Status = $failStatus })
            continue
        }

        $alRes = Invoke-ToolkitNativeCommand -FilePath $wevtutil -Arguments @('al', $outEvtx)
        $sizeMB = [math]::Round(((Get-Item -LiteralPath $outEvtx).Length) / 1MB, 2)
        if ($alRes.ExitCode -eq 0) {
            Write-Host ('  - [OK]   ' + $ch + ' (' + $sizeMB + ' MB, Enabled=' + $isEnabled + ', LocaleMetaData archived)') -ForegroundColor Green
            $status = 'ExportedAndArchived'
        } else {
            $alErr = ($alRes.Output -join ' ').Trim()
            Write-Host ('  - [WARN] ' + $ch + ' exported (' + $sizeMB + ' MB), but wevtutil al exited ' + $alRes.ExitCode) -ForegroundColor Yellow
            if ($null -ne $Notes) { $Notes.Add("wevtutil al warning for $ch (exit $($alRes.ExitCode)): $alErr") }
            $status = 'ExportedWithoutArchive'
        }

        $manifest.Add([PSCustomObject]@{
            Channel = $ch; Enabled = $isEnabled; ExportExitCode = $eplRes.ExitCode; ArchiveExitCode = $alRes.ExitCode; SizeMB = $sizeMB; Status = $status
        })
    }

    $manifestPath = Join-Path $EvtxDir 'evtx_export_manifest.csv'
    $manifest | Export-Csv -LiteralPath $manifestPath -NoTypeInformation -Encoding $script:EvdCsvEncoding
    Write-Host ''
    return @($manifest.ToArray())
}

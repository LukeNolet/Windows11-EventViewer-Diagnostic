# Export-PortableEvtxLogs.ps1 -- Module 5: Portable .evtx Exports (wevtutil epl + wevtutil al / LocaleMetaData)
# Version: 2.5.0 (Extracted from standalone Invoke-EventViewerDiagnostics.cmd)
# Encoding: Pure 7-bit ASCII, strict CRLF, zero BOM. Dot-source in PowerShell 5.1+ / 7.x.
Set-StrictMode -Version 2.0

# ============================================================================
# MODULE 5: PORTABLE .EVTX EXPORTS (WEVTUTIL EPL + WEVTUTIL AL / LOCALEMETADATA)
# ============================================================================
function Export-PortableEvtxLogs {
    param(
        [Parameter(Mandatory = $true)]
        [string]$EvtxDir,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]]$Notes
    )
    Write-Host '[BUNDLE 1/4] Exporting portable .evtx channels (wevtutil epl + wevtutil al)...' -ForegroundColor Cyan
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

    $manifest = New-Object System.Collections.Generic.List[object]
    $idx = 0
    $totalCh = Get-ItemCount $channels
    foreach ($ch in $channels) {
        $idx++
        $pct = 68 + [int][math]::Floor(($idx / $totalCh) * 12)
        Set-TerminalProgress -State 1 -Percent $pct

        $safeName = ($ch -replace '[\\/:\*\?"<>\|]', '_')
        $outEvtx = Join-Path $EvtxDir ($safeName + '.evtx')

        $glRes = Invoke-NativeCommand -FilePath $wevtutil -Arguments @('gl', $ch)
        if ($glRes.ExitCode -ne 0) {
            Write-Host ('  - [SKIP] ' + $ch + ' (channel not present on this OS edition)') -ForegroundColor DarkGray
            $manifest.Add([PSCustomObject]@{ Channel = $ch; Enabled = 'NotPresent'; ExportExitCode = $glRes.ExitCode; ArchiveExitCode = ''; SizeMB = 0; Status = 'Skipped-NotPresent' })
            continue
        }

        [object[]]$enabledLine = @($glRes.Output | Where-Object { $_ -match '^\s*enabled\s*:' } | Select-Object -First 1)
        $isEnabled = $(if ((Get-ItemCount $enabledLine) -gt 0) { (([string]$enabledLine[0] -split ':', 2)[1]).Trim() } else { 'Unknown' })

        $eplRes = Invoke-NativeCommand -FilePath $wevtutil -Arguments @('epl', $ch, $outEvtx, '/ow:true')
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

        $alRes = Invoke-NativeCommand -FilePath $wevtutil -Arguments @('al', $outEvtx)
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
    $manifest | Export-Csv -LiteralPath $manifestPath -NoTypeInformation -Encoding UTF8
    Write-Host ''
    return @($manifest.ToArray())
}

# Compress-DiagnosticBundle.ps1 -- Module 8: Archive Packaging (Compress-Archive + Inbox tar.exe >2 GB Support)
# Version: 2.5.0 (Extracted from standalone Invoke-EventViewerDiagnostics.cmd)
# Encoding: Pure 7-bit ASCII, strict CRLF, zero BOM. Dot-source in PowerShell 5.1+ / 7.x.
Set-StrictMode -Version 2.0

# ============================================================================
# MODULE 8: ARCHIVE PACKAGING (COMPRESS-ARCHIVE + INBOX TAR.EXE >2 GB SUPPORT)
# ============================================================================
function Compress-DiagnosticBundle {
    param(
        [Parameter(Mandatory = $true)]
        [string]$StagingDir,
        [Parameter(Mandatory = $true)]
        [string]$ZipPath,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]]$Notes
    )
    Set-TerminalProgress -State 1 -Percent 96
    Write-Host '[BUNDLE 4/4] Packaging portable diagnostic archive (Compress-Archive / inbox tar.exe)...' -ForegroundColor Cyan

    $maxPs51Bytes = [int64]1932735283
    [object[]]$oversized = @(Get-ChildItem -LiteralPath $StagingDir -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Length -ge $maxPs51Bytes })
    $tarExe = Join-Path $env:SystemRoot 'System32\tar.exe'
    $zipped = $false

    if ((Get-ItemCount $oversized) -gt 0) {
        $names = ($oversized | ForEach-Object { $_.Name + ' (' + [math]::Round($_.Length / 1GB, 2) + ' GB)' }) -join ', '
        if ($null -ne $Notes) { $Notes.Add("Large file(s) detected ($names); routing archive creation through inbox tar.exe to bypass PS 5.1 2 GB limit.") }
        Write-Host ('  - [INFO] Large file(s) detected; using inbox tar.exe for ZIP64 packaging: ' + $names) -ForegroundColor Cyan
    }

    $canUseCompressArchive = ((Get-ItemCount $oversized) -eq 0) -and ($null -ne (Get-Command -Name 'Compress-Archive' -ErrorAction SilentlyContinue))
    if ($canUseCompressArchive) {
        try {
            if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force -ErrorAction Stop }
            [string[]]$childPaths = @(Get-ChildItem -LiteralPath $StagingDir -Force | Select-Object -ExpandProperty FullName)
            if ((Get-ItemCount $childPaths) -eq 0) { throw 'Staging directory is empty.' }
            Compress-Archive -LiteralPath $childPaths -DestinationPath $ZipPath -CompressionLevel Optimal -Force -ErrorAction Stop
            $zipped = (Test-Path -LiteralPath $ZipPath)
        } catch {
            if ($null -ne $Notes) { $Notes.Add('Compress-Archive fell back to inbox tar.exe: ' + $_.Exception.Message) }
            if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue }
        }
    }

    if (-not $zipped -and (Test-Path -LiteralPath $tarExe)) {
        if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue }
        $tarRes = Invoke-NativeCommand -FilePath $tarExe -Arguments @('-a', '-c', '-f', $ZipPath, '-C', $StagingDir, '.')
        if ($tarRes.ExitCode -eq 0 -and (Test-Path -LiteralPath $ZipPath)) {
            $zipped = $true
            Write-Host '[INFO] Packaged diagnostic archive via inbox System32\tar.exe.' -ForegroundColor Cyan
        } else {
            $tarErr = ($tarRes.Output -join ' ').Trim()
            if ($null -ne $Notes) { $Notes.Add("tar.exe packaging failed (exit $($tarRes.ExitCode)): $tarErr") }
            if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue }
        }
    }

    if ($zipped) {
        $zipSizeMB = [math]::Round((Get-Item -LiteralPath $ZipPath).Length / 1MB, 2)
        Remove-Item -LiteralPath $StagingDir -Recurse -Force -ErrorAction SilentlyContinue
        Write-Host ('[EXPORT] Portable diagnostic bundle saved (' + $zipSizeMB + ' MB): ' + $ZipPath) -ForegroundColor Green
        return [PSCustomObject]@{ Zipped = $true; OutputPath = $ZipPath }
    }

    Write-Host ('[WARN] Archive compression could not complete; uncompressed diagnostic folder retained at: ' + $StagingDir) -ForegroundColor Yellow
    return [PSCustomObject]@{ Zipped = $false; OutputPath = $StagingDir }
}

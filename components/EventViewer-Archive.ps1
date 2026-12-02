# ============================================================================
# Component : EventViewer-Archive
# Version   : 2.14.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Archive packaging (Compress-Archive, .NET ZipFile, tar.exe) and the export space check.
#             Embedded unchanged into both launchers by tools/sync-components.mjs.
# ============================================================================
# ============================================================================
# MODULE 9: ARCHIVE PACKAGING (COMPRESS-ARCHIVE / .NET ZIPFILE / TAR.EXE)
# ============================================================================
function Compress-EvdDiagnosticBundle {
    param(
        [Parameter(Mandatory = $true)]
        [string]$StagingDir,
        [Parameter(Mandatory = $true)]
        [string]$ZipPath,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]]$Notes
    )
    Enter-EvdStep -Label 'Packaging the ZIP bundle (.NET ZipArchive, Compress-Archive or tar.exe)'

    # Guard against Windows PowerShell 5.1 (.NET Framework 4.x) ZipArchive 2 GB per-file limit
    $maxSafeBytes = [int64]1932735283
    [object[]]$oversized = @(Get-ChildItem -LiteralPath $StagingDir -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Length -ge $maxSafeBytes })
    $tarExe = Join-Path $env:SystemRoot 'System32\tar.exe'
    $zipped = $false

    if ((Get-ToolkitItemCount $oversized) -gt 0) {
        $names = ($oversized | ForEach-Object { $_.Name + ' (' + [math]::Round($_.Length / 1GB, 2) + ' GB)' }) -join ', '
        if ($null -ne $Notes) { $Notes.Add("Large file(s) detected ($names); routing archive creation through tar.exe (if present) to bypass PS 5.x 2 GB limit.") }
        Write-Host ('  - [INFO] Large file(s) detected; checking tar.exe for ZIP64 packaging: ' + $names) -ForegroundColor Cyan
    }

    # Preferred: write the ZIP with System.IO.Compression.ZipArchive and forward-slash entry names.
    # Compress-Archive in Windows PowerShell 5.1 stores names with backslashes (companion\x.txt),
    # which the ZIP format does not allow and some tools and Linux unzip show as one odd file name.
    if ((Get-ToolkitItemCount $oversized) -eq 0) {
        $zipStream = $null
        $zipArchive = $null
        try {
            if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force -ErrorAction Stop }
            Add-Type -AssemblyName System.IO.Compression -ErrorAction Stop
            Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
            [object[]]$stageFiles = @(Get-ChildItem -LiteralPath $StagingDir -Recurse -File -Force -ErrorAction Stop)
            if ((Get-ToolkitItemCount $stageFiles) -eq 0) { throw 'Staging directory is empty.' }
            $rootLen = $StagingDir.TrimEnd('\').Length + 1
            $zipStream = [System.IO.File]::Open($ZipPath, [System.IO.FileMode]::Create, [System.IO.FileAccess]::ReadWrite)
            $zipArchive = New-Object System.IO.Compression.ZipArchive($zipStream, [System.IO.Compression.ZipArchiveMode]::Create)
            foreach ($sf in $stageFiles) {
                $entryName = $sf.FullName.Substring($rootLen).Replace('\', '/')
                [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zipArchive, $sf.FullName, $entryName, [System.IO.Compression.CompressionLevel]::Optimal)
            }
            $zipArchive.Dispose()
            $zipArchive = $null
            $zipStream.Dispose()
            $zipStream = $null
            $zipped = (Test-Path -LiteralPath $ZipPath)
        } catch {
            if ($null -ne $Notes) { $Notes.Add('ZipArchive packaging failed, trying Compress-Archive: ' + $_.Exception.Message) }
            if ($null -ne $zipArchive) { try { $zipArchive.Dispose() } catch {} }
            if ($null -ne $zipStream) { try { $zipStream.Dispose() } catch {} }
            if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue }
        }
    }

    $hasCompressCmdlet = ($null -ne (Get-Command -Name 'Compress-Archive' -ErrorAction SilentlyContinue))
    if (-not $zipped -and (Get-ToolkitItemCount $oversized) -eq 0 -and $hasCompressCmdlet) {
        try {
            if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force -ErrorAction Stop }
            [string[]]$childPaths = @(Get-ChildItem -LiteralPath $StagingDir -Force | Select-Object -ExpandProperty FullName)
            if ((Get-ToolkitItemCount $childPaths) -eq 0) { throw 'Staging directory is empty.' }
            Compress-Archive -LiteralPath $childPaths -DestinationPath $ZipPath -CompressionLevel Optimal -Force -ErrorAction Stop
            $zipped = (Test-Path -LiteralPath $ZipPath)
        } catch {
            if ($null -ne $Notes) { $Notes.Add('Compress-Archive fell back to .NET ZipFile: ' + $_.Exception.Message) }
            if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue }
        }
    } elseif (-not $zipped -and (Get-ToolkitItemCount $oversized) -eq 0) {
        if ($null -ne $Notes) { $Notes.Add('Compress-Archive cmdlet unavailable; using .NET System.IO.Compression.ZipFile fallback.') }
    }

    # Compatibility fallback: .NET Framework 4.5+ System.IO.Compression.ZipFile (used when Compress-Archive is missing or fails)
    if (-not $zipped -and (Get-ToolkitItemCount $oversized) -eq 0) {
        try {
            if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force -ErrorAction Stop }
            Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
            [System.IO.Compression.ZipFile]::CreateFromDirectory($StagingDir, $ZipPath, [System.IO.Compression.CompressionLevel]::Optimal, $false)
            $zipped = (Test-Path -LiteralPath $ZipPath)
            if ($zipped) { Write-Host '[INFO] Packaged diagnostic archive via .NET System.IO.Compression.ZipFile fallback.' -ForegroundColor Cyan }
        } catch {
            if ($null -ne $Notes) { $Notes.Add('.NET ZipFile fallback failed: ' + $_.Exception.Message) }
            if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue }
        }
    }

    if (-not $zipped -and (Test-Path -LiteralPath $tarExe)) {
        if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue }
        $tarRes = Invoke-ToolkitNativeCommand -FilePath $tarExe -Arguments @('-a', '-c', '-f', $ZipPath, '-C', $StagingDir, '.')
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

# ============================================================================
# BUNDLE OUTPUT FOLDER (the ZIP goes to the logs folder, not next to the script)
# ============================================================================
function Get-EvdBundleOutputDir {
    # Returns the folder for the Mode 1 ZIP, its staging folder and the report copy: the logs
    # folder under the script's folder (the same folder as the debug log and transcript). It is
    # created when missing. When it cannot be written, Resolve-ToolkitWritableDir falls back to
    # %TEMP% (then %PUBLIC%\Documents) and says so. Needs only the signed-in user's rights.
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$ScriptDir,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]]$Notes
    )
    if ([string]::IsNullOrWhiteSpace($ScriptDir)) { $ScriptDir = [string]$env:TEMP }
    $logsDir = Join-Path $ScriptDir 'logs'
    try {
        if (-not (Test-Path -LiteralPath $logsDir)) { [void][System.IO.Directory]::CreateDirectory($logsDir) }
    } catch {
        if ($null -ne $Notes) { $Notes.Add('The logs folder could not be created for the ZIP bundle: ' + $_.Exception.Message) }
    }
    return (Resolve-ToolkitWritableDir -PreferredDir $logsDir -Notes $Notes)
}

# ============================================================================
# EXPORT SPACE CHECK (typed confirmation when the full export could fill the drive)
# ============================================================================
function Confirm-EvdExportSpace {
    # Returns the export mode to use: '1' (full bundle) or '2' (CSV + report, no .evtx copies).
    param(
        [Parameter(Mandatory = $true)]
        [string]$PreferredDir,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]]$Notes
    )
    $channels = @('System', 'Application', 'Setup', 'Microsoft-Windows-WindowsUpdateClient/Operational', 'Microsoft-Windows-Ntfs/Operational', 'Microsoft-Windows-Diagnostics-Performance/Operational', 'Microsoft-Windows-DriverFrameworks-UserMode/Operational')
    $logBytes = [int64]0
    foreach ($ch in $channels) {
        try { $logBytes += [int64](Get-ToolkitSafeProperty -InputObject (Get-WinEvent -ListLog $ch -ErrorAction Stop) -PropertyName 'FileSize' -DefaultValue 0) } catch {}
    }
    # Staging copy + ZIP + companion files and report (about 64 MB)
    $needBytes = ($logBytes * 2) + 64MB
    $outDir = $PreferredDir
    try { $outDir = Get-EvdBundleOutputDir -ScriptDir $PreferredDir -Notes $Notes } catch { return '1' }
    $drive = $null
    try { $drive = New-Object System.IO.DriveInfo ([System.IO.Path]::GetPathRoot($outDir)) } catch { return '1' }
    if ($null -eq $drive -or -not $drive.IsReady) { return '1' }
    $freeAfter = [int64]$drive.AvailableFreeSpace - $needBytes
    $reserve = [int64][math]::Max(2GB, [double]$drive.TotalSize * 0.05)
    $needMb = [math]::Round($needBytes / 1MB)
    $freeMb = [math]::Round([double]$drive.AvailableFreeSpace / 1MB)
    if ($freeAfter -ge $reserve) { return '1' }

    $isSystemDrive = ($drive.Name.TrimEnd('\') -ieq ([string]$env:SystemDrive).TrimEnd('\'))
    Write-Host ''
    Write-Host ('[WARN] The full export needs about ' + $needMb + ' MB on ' + $drive.Name + ' but only ' + $freeMb + ' MB is free.') -ForegroundColor Yellow
    if ($isSystemDrive) {
        Write-Host '       This is the Windows drive. Filling it can stop updates and make Windows unstable.' -ForegroundColor Yellow
    }
    $ok = Read-ToolkitTypedConfirmation -Word 'CONTINUE' -Prompt ('Write the full .evtx + ZIP export to ' + $drive.Name + ' anyway') -Details @(
        ('Space needed: about ' + $needMb + ' MB; free now: ' + $freeMb + ' MB.'),
        'Anything else skips the .evtx copies and writes the CSV and AI report only (Mode 2).',
        'Tip: copy the script to a USB drive or another disk with more space and run it from there.'
    ) -NonInteractive ($env:EVD_NONINTERACTIVE -eq '1')
    if ($ok) {
        if ($null -ne $Notes) { $Notes.Add('Low free space on ' + $drive.Name + ' (' + $freeMb + ' MB free, about ' + $needMb + ' MB needed); full export confirmed by typing CONTINUE.') }
        return '1'
    }
    Write-Host '[INFO] Switching to Mode 2: CSV + AI report, no .evtx copies.' -ForegroundColor Cyan
    if ($null -ne $Notes) { $Notes.Add('Low free space on ' + $drive.Name + ' (' + $freeMb + ' MB free, about ' + $needMb + ' MB needed); switched to Mode 2 (no .evtx export).') }
    return '2'
}

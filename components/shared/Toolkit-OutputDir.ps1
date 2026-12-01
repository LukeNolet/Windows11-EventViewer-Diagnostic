# ============================================================================
# Component : Toolkit-OutputDir
# Version   : 1.0.1
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: nothing
# Purpose   : Pick the first writable folder for reports/bundles: the preferred
#             folder (normally the script folder), then %TEMP%, then
#             %PUBLIC%\Documents. Each candidate is proven writable with a
#             probe file. A redirect is announced with Write-Host and added to
#             the optional notes list. Throws when nothing is writable.
# Source    : Windows11-EventViewer-Diagnostic v2.5.0 (Resolve-WritableOutputDir),
#             renamed with the Toolkit- prefix. Behaviour is unchanged.
#             1.0.1: a drive root keeps its backslash ("E:\" when the tool runs
#             from the root of a USB drive). "E:" alone means "the current
#             folder on drive E:", which .NET path APIs resolve differently.
# ============================================================================
Set-StrictMode -Version 2.0

function Resolve-ToolkitWritableDir {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PreferredDir,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]]$Notes
    )
    $pubDocs = $(if (-not [string]::IsNullOrWhiteSpace($env:PUBLIC)) { Join-Path $env:PUBLIC 'Documents' } else { '' })
    $candidates = @($PreferredDir, $env:TEMP, $pubDocs)
    foreach ($dir in $candidates) {
        if ([string]::IsNullOrWhiteSpace($dir)) { continue }
        $cleanDir = $dir.TrimEnd('\')
        if ($cleanDir -match '^[A-Za-z]:$') { $cleanDir += '\' }
        if (-not (Test-Path -LiteralPath $cleanDir)) { continue }
        $probe = Join-Path $cleanDir ('.tk_write_test_' + [Guid]::NewGuid().ToString('N') + '.tmp')
        try {
            [System.IO.File]::WriteAllText($probe, 'ok', [System.Text.Encoding]::ASCII)
            Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
            if ($cleanDir.TrimEnd('\') -ne $PreferredDir.TrimEnd('\')) {
                if ($null -ne $Notes) { $Notes.Add("Preferred folder was not writable; output redirected to: $cleanDir") }
                Write-Host ('[WARN] Preferred folder is not writable; saving output to: ' + $cleanDir) -ForegroundColor Yellow
            }
            return $cleanDir
        } catch {
            continue
        }
    }
    throw 'No writable output directory was found (tested preferred folder, %TEMP%, and %PUBLIC%\Documents).'
}

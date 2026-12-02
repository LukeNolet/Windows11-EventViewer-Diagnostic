# ============================================================================
# Component : Toolkit-ComponentHealth
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: nothing
# Purpose   : Read Windows component store and system file results.
#               ConvertFrom-ToolkitDismCheckHealth - Healthy, Repairable, NotRepairable
#               ConvertFrom-ToolkitSfcVerify       - NoViolations, ViolationsFound,
#                                                    CouldNotRun
#               Get-ToolkitCbsSummary              - "Cannot repair member file" lines
#                                                    in CBS.log, dism.log errors (7 days)
#               Get-ToolkitFileSignatureInfo       - version and Authenticode status of
#                                                    System32 files
#             Parsing only. The tool decides whether DISM or SFC runs at all.
# Source    : Windows11-Intune-MDM-Diagnostic 1.0.0, renamed with the Toolkit-
#             prefix. Written there first, moved here so later tools reuse it.
# ============================================================================
Set-StrictMode -Version 2.0

function ConvertFrom-ToolkitDismCheckHealth {
    param([AllowEmptyCollection()][string[]]$Lines, [int]$ExitCode)
    $t = (@($Lines) -join ' ')
    if ($t -match '(?i)No component store corruption detected') { return 'Healthy' }
    if ($t -match '(?i)component store is repairable') { return 'Repairable' }
    if ($t -match '(?i)not repairable') { return 'NotRepairable' }
    if ($ExitCode -ne 0) { return ('Error (exit ' + $ExitCode + ')') }
    return 'Unknown (output not recognised; read the DISM log)'
}

function ConvertFrom-ToolkitSfcVerify {
    param([AllowEmptyCollection()][string[]]$Lines, [int]$ExitCode)
    $t = (@($Lines) -join ' ')
    if ($t -match '(?i)did not find any integrity violations') { return 'NoViolations' }
    if ($t -match '(?i)found integrity violations') { return 'ViolationsFound' }
    if ($t -match '(?i)could not perform the requested operation') { return 'CouldNotRun' }
    return ('Unknown (exit ' + $ExitCode + ')')
}

function Get-ToolkitCbsSummary {
    $res = [ordered]@{ CannotRepairLines = 0; LastCannotRepair = ''; DismErrorLines7d = 0; Note = '' }
    $cbs = Join-Path $env:windir 'Logs\CBS\CBS.log'
    try {
        if (Test-Path -LiteralPath $cbs) {
            $tail = @(Get-Content -LiteralPath $cbs -Tail 20000 -ErrorAction Stop)
            $hits = @($tail | Where-Object { $_ -match 'Cannot repair member file' })
            $res.CannotRepairLines = $hits.Count
            if ($hits.Count -gt 0) { $res.LastCannotRepair = ([string]$hits[-1]).Substring(0, [Math]::Min(19, ([string]$hits[-1]).Length)) }
        }
    } catch { $res.Note = 'CBS.log: ' + $_.Exception.Message }
    $dl = Join-Path $env:windir 'Logs\DISM\dism.log'
    try {
        if (Test-Path -LiteralPath $dl) {
            $since = (Get-Date).AddDays(-7)
            $count = 0
            foreach ($l in @(Get-Content -LiteralPath $dl -Tail 5000 -ErrorAction Stop)) {
                if ($l -match '^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}), Error') {
                    $d = [datetime]::MinValue
                    if ([datetime]::TryParseExact($Matches[1], 'yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$d) -and $d -ge $since) { $count++ }
                }
            }
            $res.DismErrorLines7d = $count
        }
    } catch { $res.Note = ($res.Note + ' dism.log: ' + $_.Exception.Message).Trim() }
    return [PSCustomObject]$res
}

function Get-ToolkitFileSignatureInfo {
    param([Parameter(Mandatory = $true)][string[]]$Names)
    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($n in @($Names)) {
        $p = Join-Path ([Environment]::SystemDirectory) $n
        if (-not (Test-Path -LiteralPath $p)) { $rows.Add([PSCustomObject]@{ File = $n; Exists = $false; FileVersion = ''; ProductVersion = ''; LastWriteTime = ''; Signature = ''; SignerSubject = '' }); continue }
        $fi = Get-Item -LiteralPath $p
        $sig = ''; $signer = ''
        try { $s = Get-AuthenticodeSignature -FilePath $p -ErrorAction Stop; $sig = [string]$s.Status; if ($s.SignerCertificate) { $signer = $s.SignerCertificate.Subject } } catch { $sig = 'Error: ' + $_.Exception.Message }
        $rows.Add([PSCustomObject]@{
            File = $n; Exists = $true; FileVersion = [string]$fi.VersionInfo.FileVersion; ProductVersion = [string]$fi.VersionInfo.ProductVersion
            LastWriteTime = $fi.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'); Signature = $sig; SignerSubject = $signer
        })
    }
    return @($rows.ToArray())
}

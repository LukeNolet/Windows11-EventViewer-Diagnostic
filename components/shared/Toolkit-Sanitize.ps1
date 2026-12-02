# ============================================================================
# Component : Toolkit-Sanitize
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: nothing
# Purpose   : Replace identifying values with stable tokens before a report is shared.
#               New-ToolkitSanitizer          - state: known literals (computer name,
#                                               serial, domain ...) and the token map
#               ConvertTo-ToolkitSanitizedText - e-mail / UPN, literals, domain SIDs,
#                                               GUIDs, 40-hex thumbprints, IPv4, IPv6,
#                                               user profile folder names
#               Get-ToolkitSanitizerToken     - <KIND-n>; one value, one token
#               Export-ToolkitSanitizedCopy   - sanitized copies of the text files in
#                                               a folder plus README_SANITIZED.txt;
#                                               binary files are left out
#             The token map is never written to disk. Well-known SIDs, 0.0.0.0,
#             loopback, times and error codes are kept.
# Source    : Windows11-Intune-MDM-Diagnostic 1.0.0, renamed with the Toolkit-
#             prefix. Written there first, moved here so later tools reuse it.
# ============================================================================
Set-StrictMode -Version 2.0

# --- Sanitizer -----------------------------------------------------------------------
# Replaces identifying values with stable tokens (<GUID-1>, <USER-1>, ...). The
# same value always gets the same token inside one run, so relationships stay
# readable (an enrollment GUID and its task folder keep the same token). The
# token map itself is never written to disk.
function New-ToolkitSanitizer {
    param([string[]]$Literals = @(), [hashtable]$LiteralKinds = @{})
    $lit = New-Object System.Collections.Generic.List[object]
    foreach ($l in @($Literals)) {
        if ([string]::IsNullOrEmpty($l)) { continue }
        $v = $l.Trim()
        if ($v.Length -lt 3) { continue }
        $kind = 'NAME'
        if ($LiteralKinds.ContainsKey($v)) { $kind = $LiteralKinds[$v] }
        if (@($lit | Where-Object { $_.Value -ieq $v }).Count -eq 0) { $lit.Add([PSCustomObject]@{ Value = $v; Kind = $kind }) }
    }
    return [PSCustomObject]@{
        Map = @{}; Counters = @{}
        Literals = @($lit.ToArray() | Sort-Object { $_.Value.Length } -Descending)
    }
}

function Get-ToolkitSanitizerToken {
    param([Parameter(Mandatory = $true)]$Sanitizer, [string]$Kind, [string]$Value)
    $key = $Kind + '|' + $Value.ToUpperInvariant()
    if ($Sanitizer.Map.ContainsKey($key)) { return $Sanitizer.Map[$key] }
    if (-not $Sanitizer.Counters.ContainsKey($Kind)) { $Sanitizer.Counters[$Kind] = 0 }
    $Sanitizer.Counters[$Kind] = $Sanitizer.Counters[$Kind] + 1
    $tok = '<' + $Kind + '-' + $Sanitizer.Counters[$Kind] + '>'
    $Sanitizer.Map[$key] = $tok
    return $tok
}

function ConvertTo-ToolkitSanitizedText {
    param([AllowEmptyString()][string]$Text, [Parameter(Mandatory = $true)]$Sanitizer)
    if ([string]::IsNullOrEmpty($Text)) { return $Text }
    $s = $Text
    $san = $Sanitizer
    # 1. E-mail addresses and UPNs (first, so a domain literal cannot split one)
    $s = [regex]::Replace($s, '[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}', { param($m) Get-ToolkitSanitizerToken -Sanitizer $san -Kind 'USER' -Value $m.Value })
    # 2. Known literal values (computer name, serial number, domain and tenant names, accounts)
    foreach ($l in @($san.Literals)) {
        $tok = Get-ToolkitSanitizerToken -Sanitizer $san -Kind $l.Kind -Value $l.Value
        $s = [regex]::Replace($s, [regex]::Escape($l.Value), $tok.Replace('$', '$$'), [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    }
    # 3. Domain account SIDs (well-known short SIDs such as S-1-5-18 are kept)
    $s = [regex]::Replace($s, 'S-1-(5-21|12-1)(-\d+){3,5}', { param($m) Get-ToolkitSanitizerToken -Sanitizer $san -Kind 'SID' -Value $m.Value })
    # 4. GUIDs (tenant, device, enrollment, Autopilot and correlation IDs)
    $s = [regex]::Replace($s, '(?i)\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b', { param($m) Get-ToolkitSanitizerToken -Sanitizer $san -Kind 'GUID' -Value $m.Value })
    # 5. Certificate thumbprints (40 hex characters)
    $s = [regex]::Replace($s, '(?i)\b[0-9a-f]{40}\b', { param($m) Get-ToolkitSanitizerToken -Sanitizer $san -Kind 'THUMBPRINT' -Value $m.Value })
    # 6. IPv4 addresses (0.x.x.x, such as the 0.0.0.0 OS version of an incomplete record, and loopback are kept)
    $s = [regex]::Replace($s, '\b(25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(\.(25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)){3}\b', {
        param($m)
        if ($m.Value.StartsWith('0.') -or $m.Value.StartsWith('127.')) { return $m.Value }
        Get-ToolkitSanitizerToken -Sanitizer $san -Kind 'IP' -Value $m.Value
    })
    # 7. IPv6 addresses (needs "::" or at least four colons, so times such as 12:30:45 are kept)
    $s = [regex]::Replace($s, '(?i)(?<![\w:])(?:[0-9a-f]{0,4}:){2,7}[0-9a-f]{0,4}(?![\w:])', {
        param($m)
        $v = $m.Value
        $colons = ($v.ToCharArray() | Where-Object { $_ -eq ':' }).Count
        if ($v.Contains('::') -or $colons -ge 4) { if ($v -ne '::') { return (Get-ToolkitSanitizerToken -Sanitizer $san -Kind 'IP' -Value $v) } }
        return $v
    })
    # 8. User profile folder names
    $s = [regex]::Replace($s, '(?i)(\\Users\\)(?!Public\\|Default\\|All Users\\)([^\\/"<>|\r\n]+)', { param($m) $m.Groups[1].Value + (Get-ToolkitSanitizerToken -Sanitizer $san -Kind 'PROFILE' -Value $m.Groups[2].Value) })
    return $s
}

function Export-ToolkitSanitizedCopy {
    param([Parameter(Mandatory = $true)][string]$SourceDir, [Parameter(Mandatory = $true)][string]$DestDir, [Parameter(Mandatory = $true)]$Sanitizer)
    if (-not (Test-Path -LiteralPath $DestDir)) { [void](New-Item -ItemType Directory -Path $DestDir -Force) }
    $copied = New-Object System.Collections.Generic.List[string]
    $skipped = New-Object System.Collections.Generic.List[string]
    foreach ($f in @(Get-ChildItem -LiteralPath $SourceDir -File -ErrorAction SilentlyContinue)) {
        if ($f.Extension -match '(?i)^\.(txt|csv|json|log|html|xml)$') {
            try {
                $text = [System.IO.File]::ReadAllText($f.FullName)
                $clean = ConvertTo-ToolkitSanitizedText -Text $text -Sanitizer $Sanitizer
                $enc = New-Object System.Text.UTF8Encoding($false)
                if ($f.Extension -ieq '.csv') { $enc = New-Object System.Text.UTF8Encoding($true) }
                [System.IO.File]::WriteAllText((Join-Path $DestDir $f.Name), $clean, $enc)
                $copied.Add($f.Name)
            } catch { $skipped.Add($f.Name + ' (' + $_.Exception.Message + ')') }
        } else { $skipped.Add($f.Name + ' (binary or raw diagnostic data: not included)') }
    }
    $readme = @(
        'SANITIZED EXPORT',
        '',
        'Identifiers in these files were replaced with tokens such as <GUID-1>, <USER-1>,',
        '<COMPUTER-1>, <SERIAL-1>, <SID-1>, <THUMBPRINT-1>, <IP-1>, <DOMAIN-1>, <TENANT-1>',
        'and <PROFILE-1>. One value always maps to the same token within this export.',
        'The mapping is not stored anywhere.',
        '',
        'Not included: the MDM diagnostic CAB, its expanded files and any other binary or',
        'raw files, because they cannot be sanitized reliably.',
        '',
        'Review the files before sharing: free text written by other programs (event',
        'messages, log lines) can contain names this tool does not recognise.',
        '',
        'Included: ' + ($copied.ToArray() -join ', '),
        'Skipped: ' + ($skipped.ToArray() -join ', ')
    ) -join [Environment]::NewLine
    [System.IO.File]::WriteAllText((Join-Path $DestDir 'README_SANITIZED.txt'), $readme, (New-Object System.Text.UTF8Encoding($false)))
    return [PSCustomObject]@{ Folder = $DestDir; Included = @($copied.ToArray()); Skipped = @($skipped.ToArray()) }
}

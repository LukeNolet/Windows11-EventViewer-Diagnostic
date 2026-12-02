# ============================================================================
# Component : EventViewer-Events
# Version   : 2.15.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Event rating, noise filter, error translations and safe Get-WinEvent helpers.
#             Embedded unchanged into both launchers by tools/sync-components.mjs.
# ============================================================================
# ============================================================================
# MODULE 3: EVENT RATING, NOISE FILTERING & SAFE GET-WINEVENT HELPERS
# ============================================================================
$script:CommonErrorTranslations = @{
    '41'         = 'Kernel-Power 41: The system rebooted without cleanly shutting down first (power loss, crash, or holding the power button).'
    '6008'       = 'EventLog 6008: The previous system shutdown was unexpected.'
    '1001'       = 'BugCheck / WER-SystemErrorReporting 1001: The computer rebooted from a bugcheck (blue screen); the stop code is in the message (0x116, 0x117, 0x141 and 0x142 are GPU timeout / reset stop codes, see SECTION 18).'
    '1000'       = 'Application Error 1000: An application process crashed (faulting module and exception code are in the message).'
    '1002'       = 'Application Hang 1002: An application stopped responding and was closed.'
    '7'          = 'disk 7: The device has a bad block.'
    '11'         = 'disk / storage controller 11: The driver detected a controller error.'
    '51'         = 'disk 51: An error was detected on the device during a paging operation.'
    '129'        = 'storage controller 129: A reset to the device was issued (I/O timeout or stall).'
    '153'        = 'disk 153: An I/O operation was retried.'
    '18'         = 'WHEA-Logger 18: A fatal hardware error (machine check) was reported.'
    '19'         = 'WHEA-Logger 19: A corrected hardware error was reported.'
    '7000'       = 'Service Control Manager 7000: A service failed to start.'
    '7031'       = 'Service Control Manager 7031: A service terminated unexpectedly.'
    '0x80070005' = '0x80070005 (E_ACCESSDENIED): Access denied.'
    '0x80070002' = '0x80070002 (ERROR_FILE_NOT_FOUND): The system cannot find the file specified.'
    '0x80070643' = '0x80070643 (ERROR_INSTALL_FAILURE): Fatal error during installation.'
    '0x800705B4' = '0x800705B4 (ERROR_TIMEOUT): The operation timed out.'
    '0x80073712' = '0x80073712 (ERROR_SXS_COMPONENT_STORE_CORRUPT): The component store is in an inconsistent state.'
    '0x800F081F' = '0x800F081F (CBS_E_SOURCE_MISSING): Source for a package or file was not found.'
    '0x800F0831' = '0x800F0831 (CBS_E_STORE_CORRUPTION): The component store (CBS store) is corrupted.'
    '0x800F0922' = '0x800F0922 (CBS_E_INSTALLERS_FAILED): Processing of advanced installers or generic commands failed.'
    '0x800F0906' = '0x800F0906: Windows could not download the files needed to repair or install the package.'
    '0x800F0954' = '0x800F0954: Optional feature or repair payload could not be fetched (often a WSUS / Group Policy source setting).'
    '0x8024402C' = '0x8024402C (WU_E_PT_WINHTTP_NAME_NOT_RESOLVED): The Windows Update server name could not be resolved.'
    '0x80240034' = '0x80240034 (WU_E_DOWNLOAD_FAILED): An update failed to download.'
}

# Provider regex each numeric Event ID translation applies to (IDs repeat across providers)
$script:ErrorTranslationProviders = @{
    '41'   = '(?i)Kernel-Power'
    '6008' = '(?i)^EventLog$'
    '1001' = '(?i)WER-SystemErrorReporting|BugCheck|Windows Error Reporting'
    '1000' = '(?i)^Application Error$'
    '1002' = '(?i)^Application Hang$'
    '7'    = '(?i)^(disk|stornvme|storahci|storvsc)$'
    '11'   = '(?i)^(disk|stornvme|storahci|storvsc|iaStor\w*)$'
    '51'   = '(?i)^(disk|ntfs|Microsoft-Windows-Ntfs)$'
    '129'  = '(?i)^(disk|stornvme|storahci|storvsc|iaStor\w*)$'
    '153'  = '(?i)^(disk|stornvme|storahci|storvsc)$'
    '18'   = '(?i)WHEA-Logger'
    '19'   = '(?i)WHEA-Logger'
    '7000' = '(?i)^Service Control Manager$'
    '7031' = '(?i)^Service Control Manager$'
}

function Get-EvdEventImportanceRating {
    param(
        [string]$ProviderName = '',
        [string]$LogName = '',
        [int]$EventId = 0,
        [int]$Level = 4,
        [string]$Message = ''
    )
    $prov = [string]$ProviderName
    $msg = [string]$Message
    $isBugCheck1001 = ($EventId -eq 1001 -and ($LogName -eq 'System' -or $prov -match '(?i)WER-SystemErrorReporting|BugCheck'))
    # Event IDs are only unique per provider, so each CRITICAL ID is matched together with its provider
    $isCriticalId = (
        ($EventId -eq 41 -and $prov -match '(?i)Kernel-Power') -or
        ($EventId -eq 6008 -and $prov -match '(?i)^EventLog$') -or
        ($EventId -eq 18 -and $prov -match '(?i)WHEA-Logger') -or
        ($EventId -in @(7, 51, 129, 153) -and $prov -match '(?i)^(disk|stornvme|storahci|storvsc|iaStor\w*|nvme\w*)$') -or
        ($EventId -in @(55, 98) -and $prov -match '(?i)Ntfs') -or
        ($EventId -eq 1102 -and $prov -match '(?i)Eventlog') -or
        ($EventId -eq 1801 -and $prov -match '(?i)TPM-WMI')
    )

    if ($isCriticalId -or $isBugCheck1001 -or ($Level -eq 1) -or
        ($prov -match '(?i)WER-SystemErrorReporting|BugCheck|BitLocker') -or
        ($msg -match '(?i)bugcheck|machine check|unrecoverable|bad block|reset to device')) {
        return [PSCustomObject]@{ Score = 5; Tier = 'CRITICAL'; PriorityTag = '[CRITICAL-P0]'; Label = '5/5 [CRITICAL-P0]' }
    }
    if ($EventId -in @(11, 17, 19, 20, 47, 1000, 1001, 1002, 104, 1795, 1796, 4101, 4625, 4719, 4740, 7000, 7001, 7023, 7031, 7034, 1116, 1117, 24620) -or
        ($prov -match '(?i)Kernel-PnP|Display|nvlddmkm|DxgKrnl|amdkmdag|igfx|Netwtw|DriverFrameworks|WHEA-Logger')) {
        return [PSCustomObject]@{ Score = 4; Tier = 'HIGH'; PriorityTag = '[HIGH-P1]'; Label = '4/5 [HIGH-P1]' }
    }
    if ($EventId -in @(1074, 1808) -or ($Level -in @(2, 3))) {
        return [PSCustomObject]@{ Score = 3; Tier = 'MEDIUM'; PriorityTag = '[MEDIUM-P2]'; Label = '3/5 [MEDIUM-P2]' }
    }
    return [PSCustomObject]@{ Score = 2; Tier = 'LOW'; PriorityTag = '[LOW-P3]'; Label = '2/5 [LOW-P3]' }
}

function Test-EvdIsBenignEventNoise {
    param(
        [string]$ProviderName = '',
        [string]$LogName = '',
        [int]$EventId = 0,
        [int]$Level = 4,
        [string]$Message = ''
    )
    $prov = [string]$ProviderName
    $msg = [string]$Message
    if ($prov -eq 'Microsoft-Windows-DistributedCOM' -and $EventId -eq 10016 -and $Level -ge 2) { return $true }
    if ($msg -match '(?i)application-specific permission settings do not grant Local Activation') { return $true }
    if ($prov -eq 'Microsoft-Windows-DeviceSetupManager' -and $EventId -in @(131, 200, 201, 202) -and $Level -ge 3) { return $true }
    # Only Check 6 calls this filter, and Check 6 queries Levels 1-2 only, so Information-level (Level 4)
    # rules could never match and were removed. The SPP rule below still matches its known benign IDs.
    if ($prov -eq 'Microsoft-Windows-Security-SPP' -and ($Level -ge 3 -or $EventId -in @(16384, 16394))) { return $true }
    if ($prov -eq 'Microsoft-Windows-Time-Service' -and $EventId -in @(129, 134) -and $Level -ge 3) { return $true }
    return $false
}

function Show-EvdTerminalOnlyErrorTranslations {
    param(
        [Parameter(Mandatory = $false)]
        [object[]]$Events = @()
    )
    if ((Get-ToolkitItemCount $Events) -eq 0) { return }
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $lines = [System.Collections.Generic.List[string]]::new()
    foreach ($ev in @($Events)) {
        if ($null -eq $ev) { continue }
        $eid = ([string](Get-ToolkitSafeProperty -InputObject $ev -PropertyName 'EventId' -DefaultValue '')).Trim()
        $msg = [string](Get-ToolkitSafeProperty -InputObject $ev -PropertyName 'Message' -DefaultValue '')
        $evProv = [string](Get-ToolkitSafeProperty -InputObject $ev -PropertyName 'ProviderName' -DefaultValue '')
        # Only translate an ID when the event comes from the provider the translation describes
        $provOk = $true
        if ($script:ErrorTranslationProviders.ContainsKey($eid)) {
            $provOk = ($evProv -match $script:ErrorTranslationProviders[$eid])
        }
        if (-not [string]::IsNullOrEmpty($eid) -and $provOk -and $script:CommonErrorTranslations.ContainsKey($eid)) {
            $val = $script:CommonErrorTranslations[$eid]
            if ($seen.Add($val)) { $lines.Add($val) }
        }
        foreach ($m in @([regex]::Matches($msg, '(?i)0x[0-9a-f]{8}'))) {
            $hx = '0x' + $m.Value.Substring(2).ToUpperInvariant()
            if (-not $script:CommonErrorTranslations.ContainsKey($hx)) { continue }
            $val = $script:CommonErrorTranslations[$hx]
            if ($seen.Add($val)) { $lines.Add($val) }
        }
    }
    if ((Get-ToolkitItemCount $lines) -eq 0) { return }
    Write-Host '[INFO] Terminal-Only Error Reference (not added to raw CSV):' -ForegroundColor DarkCyan
    foreach ($ln in $lines) {
        Write-Host ('  -> ' + $ln) -ForegroundColor Cyan
    }
    Write-Host ''
}

function Get-EvdLogProviderLookup {
    param(
        [Parameter(Mandatory = $true)]
        [string]$LogName
    )
    $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    try {
        $logCfg = Get-WinEvent -ListLog $LogName -ErrorAction Stop
        $provNames = @(Get-ToolkitSafeProperty -InputObject $logCfg -PropertyName 'ProviderNames' -DefaultValue @())
        foreach ($name in $provNames) {
            if (-not [string]::IsNullOrEmpty([string]$name)) { [void]$set.Add([string]$name) }
        }
    } catch {}
    return ,$set
}

function Select-EvdRegisteredProviders {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$CandidateNames,
        [Parameter(Mandatory = $true)]
        [System.Collections.Generic.HashSet[string]]$ProviderLookup
    )
    $matched = [System.Collections.Generic.List[string]]::new()
    foreach ($name in $CandidateNames) {
        if ($ProviderLookup.Count -eq 0 -or $ProviderLookup.Contains($name)) {
            $matched.Add($name)
        }
    }
    return @($matched.ToArray())
}

function Write-EvdProviderSkip {
    param(
        [Parameter(Mandatory = $true)]
        [string]$What,
        [Parameter(Mandatory = $true)]
        [string]$LogName,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]]$Notes
    )
    # A check whose event provider is not registered was not run, so it must never print [PASS]
    Write-Host ('[SKIP] ' + $What + ': provider not registered in the ' + $LogName + ' log on this host (check not run).') -ForegroundColor DarkGray
    if ($null -ne $Notes) { $Notes.Add($What + ' check skipped: provider not registered in the ' + $LogName + ' log.') }
}

function Invoke-EvdSafeWinEventQuery {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$FilterHashtable,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]]$Notes
    )
    $effectiveFilter = @{}
    foreach ($k in $FilterHashtable.Keys) {
        if ($script:CurrentAllTime -and $k -eq 'StartTime') { continue }
        $effectiveFilter[$k] = $FilterHashtable[$k]
    }
    try {
        return @(Get-WinEvent -FilterHashtable $effectiveFilter -ErrorAction Stop)
    } catch {
        $fqid = [string]$_.FullyQualifiedErrorId
        $msg = [string]$_.Exception.Message
    }

    if ($fqid -like '*NoMatchingEventsFound*' -or $msg -like '*No events were found*') {
        return @()
    }

    $isOverlapErr = ($fqid -like '*LogsAndProvidersDontOverlap*' -or $msg -like '*do not write events*')
    [object[]]$provList = $(if ($effectiveFilter.ContainsKey('ProviderName')) { @($effectiveFilter['ProviderName']) } else { @() })
    if (-not $isOverlapErr -or (Get-ToolkitItemCount $provList) -le 1) {
        if ($null -ne $Notes) {
            $logLabel = $(if ($effectiveFilter.ContainsKey('LogName')) { [string]$effectiveFilter['LogName'] } else { 'Unknown' })
            $Notes.Add("Get-WinEvent query note ($logLabel): $msg")
        }
        return @()
    }

    $merged = [System.Collections.Generic.List[object]]::new()
    foreach ($singleProv in $provList) {
        $subFilter = $effectiveFilter.Clone()
        $subFilter['ProviderName'] = [string]$singleProv
        try {
            foreach ($ev in @(Get-WinEvent -FilterHashtable $subFilter -ErrorAction Stop)) { $merged.Add($ev) }
        } catch {}
    }
    return @($merged.ToArray())
}

function Get-EvdSafeEventTimestamp {
    param($EventRecord)
    $tc = Get-ToolkitSafeProperty -InputObject $EventRecord -PropertyName 'TimeCreated' -DefaultValue $null
    if ($null -eq $tc) { return 'Unknown' }
    try {
        return ([datetime]$tc).ToString('yyyy-MM-dd HH:mm:ss')
    } catch {
        return [string]$tc
    }
}

function Get-EvdSafeEventId {
    param($EventRecord)
    $idVal = Get-ToolkitSafeProperty -InputObject $EventRecord -PropertyName 'Id' -DefaultValue $null
    if ($null -ne $idVal) {
        $parsedId = 0
        if ([int]::TryParse([string]$idVal, [ref]$parsedId)) { return $parsedId }
    }
    $legacyId = Get-ToolkitSafeProperty -InputObject $EventRecord -PropertyName 'EventIdentifier' -DefaultValue 0
    $parsedLegacy = 0
    if ([int]::TryParse([string]$legacyId, [ref]$parsedLegacy)) { return $parsedLegacy }
    return 0
}

function Get-EvdSafeProviderName {
    param($EventRecord)
    $pn = [string](Get-ToolkitSafeProperty -InputObject $EventRecord -PropertyName 'ProviderName' -DefaultValue '')
    if (-not [string]::IsNullOrWhiteSpace($pn)) { return $pn }
    return [string](Get-ToolkitSafeProperty -InputObject $EventRecord -PropertyName 'Source' -DefaultValue 'UnknownProvider')
}

function Format-EvdEventMessage {
    param(
        $EventRecord,
        [int]$MaxLength = 0
    )
    $raw = Get-ToolkitSafeProperty -InputObject $EventRecord -PropertyName 'Message' -DefaultValue $null
    $text = ''
    if (-not [string]::IsNullOrWhiteSpace([string]$raw)) {
        $text = ([string]$raw -replace '\r?\n', ' ' -replace '\s{2,}', ' ').Trim()
    } else {
        $props = @(Get-ToolkitSafeProperty -InputObject $EventRecord -PropertyName 'Properties' -DefaultValue @())
        $vals = [System.Collections.Generic.List[string]]::new()
        foreach ($pr in $props) {
            $v = Get-ToolkitSafeProperty -InputObject $pr -PropertyName 'Value' -DefaultValue $null
            if ($null -ne $v -and -not [string]::IsNullOrWhiteSpace([string]$v)) {
                $vals.Add(([string]$v -replace '\r?\n', ' ').Trim())
            }
        }
        if ((Get-ToolkitItemCount $vals) -gt 0) {
            $text = '[RawProperties] ' + ($vals -join ' | ')
        } else {
            $text = '(Event description unavailable on this host)'
        }
    }
    if ($MaxLength -gt 3 -and $text.Length -gt $MaxLength) {
        return ($text.Substring(0, $MaxLength - 3) + '...')
    }
    return $text
}

function Add-EvdTriagedEvent {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[object]]$TargetList,
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.HashSet[string]]$DedupKeys,
        [Parameter(Mandatory = $true)]
        [string]$Category,
        [Parameter(Mandatory = $true)]
        $EventRecord
    )
    if ($null -eq $EventRecord) { return }
    $logName = [string](Get-ToolkitSafeProperty -InputObject $EventRecord -PropertyName 'LogName' -DefaultValue '')
    $recId = [string](Get-ToolkitSafeProperty -InputObject $EventRecord -PropertyName 'RecordId' -DefaultValue '')
    # Deduplicate by LogName|RecordId across categories so general Check 6 never duplicates Check 2-5 rows
    $key = "$logName|$recId"
    if (-not [string]::IsNullOrEmpty($recId) -and (-not $DedupKeys.Add($key))) {
        return
    }
    # Derive the level name from the numeric Level (LevelDisplayName is localized, so on non-English
    # Windows it never matched the English Critical/Error/Warning names used by the report tallies)
    $levelDisplay = ''
    $levelNumRaw = Get-ToolkitSafeProperty -InputObject $EventRecord -PropertyName 'Level' -DefaultValue 4
    $lvlNum = 4
    try { $lvlNum = [int](@($levelNumRaw) | Select-Object -Last 1) } catch { $lvlNum = 4 }
    if ([string]::IsNullOrEmpty($levelDisplay)) {
        switch ($lvlNum) {
            1 { $levelDisplay = 'Critical' }
            2 { $levelDisplay = 'Error' }
            3 { $levelDisplay = 'Warning' }
            4 { $levelDisplay = 'Information' }
            default { $levelDisplay = "Level $lvlNum" }
        }
    }
    $evIdVal = Get-EvdSafeEventId -EventRecord $EventRecord
    $provNameVal = Get-EvdSafeProviderName -EventRecord $EventRecord
    $msgVal = Format-EvdEventMessage -EventRecord $EventRecord -MaxLength 0
    $imp = Get-EvdEventImportanceRating -ProviderName $provNameVal -LogName $logName -EventId $evIdVal -Level $lvlNum -Message $msgVal

    $TargetList.Add([PSCustomObject]@{
        Category         = $Category
        ImportanceRating = $imp.Label
        ImportanceScore  = $imp.Score
        ImportanceTier   = $imp.Tier
        TimeCreated      = (Get-EvdSafeEventTimestamp -EventRecord $EventRecord)
        LogName          = $logName
        EventId          = $evIdVal
        ProviderName     = $provNameVal
        Level            = $levelDisplay
        RecordId         = $recId
        Message          = $msgVal
    })
}

function Save-EvdTriageCsv {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[object]]$Events,
        [Parameter(Mandatory = $true)]
        [string]$Path
    )
    if ((Get-ToolkitItemCount $Events) -gt 0) {
        $Events | Export-Csv -LiteralPath $Path -NoTypeInformation -Encoding $script:EvdCsvEncoding
    } else {
        $header = '"Category","ImportanceRating","ImportanceScore","ImportanceTier","TimeCreated","LogName","EventId","ProviderName","Level","RecordId","Message"'
        [System.IO.File]::WriteAllText($Path, ($header + [Environment]::NewLine), [System.Text.Encoding]::UTF8)
    }
}

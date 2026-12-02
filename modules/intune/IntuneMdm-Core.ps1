# ============================================================================
# Component : IntuneMdm-Core
# Version   : 1.2.1
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Console lines, run notes, collection steps, output helpers, approval check and the system inventory (Phase A).
#             Embedded unchanged into the launcher by tools/sync-components.mjs.
# ============================================================================
# ===========================================================================
# Tool code. Functions use the Imd prefix (never the shared Toolkit prefix).
# ===========================================================================

# --- Console lines ----------------------------------------------------------
function Write-ImdLine {
    param(
        [Parameter(Mandatory = $true)][ValidateSet('PASS', 'WARN', 'FAIL', 'INFO', 'SKIP', 'ACTION', 'ERROR')][string]$Tag,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text
    )
    $color = 'Gray'
    switch ($Tag) {
        'PASS' { $color = 'Green' }
        'WARN' { $color = 'Yellow' }
        'FAIL' { $color = 'Red' }
        'ERROR' { $color = 'Red' }
        'ACTION' { $color = 'Cyan' }
        'SKIP' { $color = 'DarkGray' }
        default { $color = 'Gray' }
    }
    Write-Host ('[' + $Tag + '] ' + $Text) -ForegroundColor $color
    Add-ImdRunNote -Text ('[' + $Tag + '] ' + $Text)
}

$script:ImdRunNotes = New-Object System.Collections.Generic.List[string]
function Add-ImdRunNote {
    param([string]$Text)
    if ($script:ImdRunNotes.Count -lt 5000) { $script:ImdRunNotes.Add($Text) }
}

# --- Rights-aware collection steps --------------------------------------------
# Every collection step declares the rights it needs (see Toolkit-CollectionStep).
# Without them it is skipped or marked Partial, and the coverage table in every
# report says what was not collected and how to get it.
$script:ImdCoverage = $null
function Invoke-ImdStep {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [string]$Area = '',
        [string]$Requires = 'None',
        [Parameter(Mandatory = $true)]$Ctx,
        [Parameter(Mandatory = $true)][scriptblock]$Action,
        [string]$PartialNote = ''
    )
    if ($null -eq $script:ImdCoverage) { $script:ImdCoverage = New-ToolkitCoverage }
    $res = Invoke-ToolkitCollectionStep -Coverage $script:ImdCoverage -Name $Name -Area $Area -Requires $Requires -Context $Ctx -ScriptBlock $Action -PartialNote $PartialNote
    $last = $script:ImdCoverage.Rows[$script:ImdCoverage.Rows.Count - 1]
    switch ($last.Status) {
        'Skipped' { Write-ImdLine -Tag SKIP -Text ($Name + ': ' + $last.Reason + ' ' + $last.HowToGetFull) }
        'AccessDenied' { Write-ImdLine -Tag WARN -Text ($Name + ': access denied (' + $last.Reason + '). ' + $last.HowToGetFull) }
        'Failed' { Write-ImdLine -Tag WARN -Text ($Name + ': failed (' + $last.Reason + ')') }
        default { }
    }
    return $res
}

# Marks the last row for a step as Partial when part of it was denied.
function Add-ImdCoverageDenied {
    param([string]$Name, [int]$DeniedKeys)
    if ($DeniedKeys -le 0 -or $null -eq $script:ImdCoverage) { return }
    [void](Add-ToolkitCoverageNote -Coverage $script:ImdCoverage -Name $Name -Reason ($DeniedKeys.ToString() + ' registry key(s) or file(s) could not be read.') -HowToGetFull 'Run elevated or as SYSTEM.')
}

# Documented meanings only. Sources (README "Sources"): MDM registration error
# values (MDMRegistration.h), Diagnose MDM enrollment failures, Troubleshoot
# Windows enrollment errors / auto-enrollment, Troubleshoot hybrid joined
# devices, System Error Codes (0-499), NTSTATUS values.

# --- Output helpers -------------------------------------------------------------
$script:ImdUtf8Bom = New-Object System.Text.UTF8Encoding($true)
$script:ImdUtf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Write-ImdTextFile {
    param([Parameter(Mandatory = $true)][string]$Path, [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text)
    [System.IO.File]::WriteAllText($Path, $Text, $script:ImdUtf8NoBom)
}

function Write-ImdCsvFile {
    param([Parameter(Mandatory = $true)][string]$Path, [Parameter(Mandatory = $false)]$Rows, [string[]]$Columns = @())
    $list = @($Rows)
    if ($list.Count -eq 0) {
        $header = ''
        if ($Columns.Count -gt 0) { $header = '"' + ($Columns -join '","') + '"' }
        [System.IO.File]::WriteAllText($Path, $header + [Environment]::NewLine, $script:ImdUtf8Bom)
        return
    }
    $csv = @($list | ConvertTo-Csv -NoTypeInformation)
    [System.IO.File]::WriteAllLines($Path, [string[]]$csv, $script:ImdUtf8Bom)
}

function ConvertTo-ImdJson {
    param([Parameter(Mandatory = $false)]$InputObject, [int]$Depth = 8)
    if ($null -eq $InputObject) { return 'null' }
    return ($InputObject | ConvertTo-Json -Depth $Depth)
}

function Format-ImdDate {
    param($Value)
    if ($null -eq $Value) { return '' }
    try { return ([datetime]$Value).ToString('yyyy-MM-dd HH:mm:ss') } catch { return [string]$Value }
}

# --- Approval gate for every change --------------------------------------------------
# A change runs only when ALL of these hold: its -Allow* switch was given, the
# run is not -WhatIf, ShouldProcess approves (-Confirm), and the operator types
# the confirmation word (or TOOLKIT_CONFIRM pre-approves that one word).
$script:ImdActionLog = New-Object System.Collections.Generic.List[object]

function Add-ImdActionRecord {
    param([string]$Stage, [string]$Action, [string]$Target, [string]$Outcome, [string]$Detail = '')
    $rec = [PSCustomObject]@{
        Time = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); Stage = $Stage; Action = $Action
        Target = $Target; Outcome = $Outcome; Detail = $Detail
    }
    $script:ImdActionLog.Add($rec)
    if (-not [string]::IsNullOrEmpty($script:ImdActionLogPath)) {
        try {
            $line = $rec.Time + ' | ' + $Stage + ' | ' + $Action + ' | ' + $Target + ' | ' + $Outcome + $(if ($Detail) { ' | ' + $Detail } else { '' })
            [System.IO.File]::AppendAllText($script:ImdActionLogPath, $line + [Environment]::NewLine, $script:ImdUtf8NoBom)
        } catch {}
    }
}
$script:ImdActionLogPath = ''

function Test-ImdActionApproved {
    param(
        [Parameter(Mandatory = $true)][string]$Stage,
        [Parameter(Mandatory = $true)][string]$Action,
        [Parameter(Mandatory = $true)][string]$Target,
        [Parameter(Mandatory = $true)][bool]$Allowed,
        [Parameter(Mandatory = $true)][string]$AllowSwitch,
        [Parameter(Mandatory = $true)][string]$Word,
        [Parameter(Mandatory = $false)][string[]]$Details = @()
    )
    if (-not $Allowed) {
        Write-ImdLine -Tag SKIP -Text ($Action + ': not authorized (add ' + $AllowSwitch + ' to allow it).')
        Add-ImdActionRecord -Stage $Stage -Action $Action -Target $Target -Outcome 'NotAuthorized' -Detail ('missing ' + $AllowSwitch)
        return $false
    }
    if ($script:ImdWhatIf) {
        Write-Host ('What if: Performing the operation "' + $Action + '" on target "' + $Target + '".')
        Add-ImdActionRecord -Stage $Stage -Action $Action -Target $Target -Outcome 'WhatIf'
        return $false
    }
    $sp = $true
    if ($null -ne $script:ImdCmdlet) {
        try { $sp = $script:ImdCmdlet.ShouldProcess($Target, $Action) } catch { $sp = $false }
    }
    if (-not $sp) {
        Add-ImdActionRecord -Stage $Stage -Action $Action -Target $Target -Outcome 'DeclinedByShouldProcess'
        return $false
    }
    $ok = Read-ToolkitTypedConfirmation -Word $Word -Prompt $Action -Details $Details -NonInteractive ($env:TOOLKIT_NONINTERACTIVE -eq '1')
    if (-not $ok) {
        Add-ImdActionRecord -Stage $Stage -Action $Action -Target $Target -Outcome 'NotConfirmed' -Detail ('typed word ' + $Word + ' not given')
        return $false
    }
    Add-ImdActionRecord -Stage $Stage -Action $Action -Target $Target -Outcome 'Approved' -Detail ('typed ' + $Word)
    return $true
}


function Get-ImdSystemInventory {
    $inv = [ordered]@{
        ComputerName = [Environment]::MachineName; Manufacturer = ''; Model = ''; BiosVersion = ''; SerialNumber = ''
        Os = $null; InstallDate = ''; LastBoot = ''; PendingReboot = $null; SystemDriveFreeGB = -1; SystemDriveSizeGB = -1
        TimeSync = $null; LocalAdministrators = $null; Tpm = $null; SecureBoot = $null; BitLocker = $null
        PartOfDomain = $null; Domain = ''; CollectedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss zzz'); Errors = @()
    }
    $errs = New-Object System.Collections.Generic.List[string]
    try {
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
        $inv.Manufacturer = [string]$cs.Manufacturer; $inv.Model = [string]$cs.Model
        $inv.PartOfDomain = [bool]$cs.PartOfDomain; $inv.Domain = [string]$cs.Domain
    } catch { $errs.Add('Win32_ComputerSystem: ' + $_.Exception.Message) }
    try {
        $b = Get-CimInstance -ClassName Win32_BIOS -ErrorAction Stop
        $inv.BiosVersion = [string]$b.SMBIOSBIOSVersion; $inv.SerialNumber = ([string]$b.SerialNumber).Trim()
    } catch { $errs.Add('Win32_BIOS: ' + $_.Exception.Message) }
    try {
        $os = Get-ToolkitOsInfo
        $inv.Os = $os
        $inv.InstallDate = Format-ImdDate (Get-ToolkitSafeProperty $os 'InstallDate' $null)
        $inv.LastBoot = Format-ImdDate (Get-ToolkitSafeProperty $os 'LastBoot' $null)
    } catch { $errs.Add('OsInfo: ' + $_.Exception.Message) }
    try { $inv.PendingReboot = Get-ToolkitPendingReboot } catch { $errs.Add('PendingReboot: ' + $_.Exception.Message) }
    try {
        $d = Get-CimInstance -ClassName Win32_LogicalDisk -Filter ("DeviceID='" + $env:SystemDrive + "'") -ErrorAction Stop
        $inv.SystemDriveFreeGB = [Math]::Round([double]$d.FreeSpace / 1GB, 1)
        $inv.SystemDriveSizeGB = [Math]::Round([double]$d.Size / 1GB, 1)
    } catch { $errs.Add('Disk: ' + $_.Exception.Message) }
    $inv.TimeSync = Get-ToolkitTimeSync
    $inv.LocalAdministrators = Get-ToolkitLocalAdministrators
    $inv.Tpm = Get-ToolkitTpmStatus
    try { $inv.SecureBoot = Get-ToolkitSecureBootState } catch { $errs.Add('SecureBoot: ' + $_.Exception.Message) }
    try {
        # Never reads recovery passwords: only whether such a protector exists.
        $inv.BitLocker = Get-ToolkitBitLockerState -MountPoint $env:SystemDrive
    } catch { $errs.Add('BitLocker: ' + $_.Exception.Message) }
    $inv.Errors = @($errs.ToArray())
    return [PSCustomObject]$inv
}

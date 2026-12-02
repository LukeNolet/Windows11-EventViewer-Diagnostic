# ============================================================================
# Component : Toolkit-Dsregcmd
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: BoundedCommand, RegistryTree (Get-ToolkitDictValue); takes the
#             object from ExecutionContext (Get-ToolkitExecutionContext)
# Purpose   : Read dsregcmd /status (Microsoft Entra join, PRT, MDM URLs).
#               Get-ToolkitDsregStatus         - run it (90 s limit), parse, join type
#                                                and context notes
#               ConvertFrom-ToolkitDsregOutput - "Name : Value" fields, also as
#                                                "<Section>/Name"
#               Resolve-ToolkitJoinType        - HybridJoined, EntraJoined,
#                                                OnPremDrsJoined, DomainJoined, Workgroup
#               Get-ToolkitDsregField          - one field or an empty string
#             Run as SYSTEM, the user fields (AzureAdPrt, NgcSet, WamDefaultSet)
#             describe SYSTEM, not the signed-in user; the notes say so.
# Source    : Windows11-Intune-MDM-Diagnostic 1.0.0, renamed with the Toolkit-
#             prefix. Written there first, moved here so later tools reuse it.
# ============================================================================
Set-StrictMode -Version 2.0

$script:ToolkitDsregFields = @('AzureAdJoined', 'EnterpriseJoined', 'DomainJoined', 'DomainName', 'DeviceId', 'Thumbprint',
    'DeviceCertificateValidity', 'KeyContainerId', 'KeyProvider', 'TpmProtected', 'DeviceAuthStatus', 'TenantName', 'TenantId',
    'MdmUrl', 'MdmTouUrl', 'MdmComplianceUrl', 'NgcSet', 'WorkplaceJoined', 'WamDefaultSet', 'AzureAdPrt', 'AzureAdPrtUpdateTime',
    'AzureAdPrtExpiryTime', 'EnterprisePrt', 'AcquirePrtDiagnostics', 'Attempt Status', 'Server Error Code', 'User Identity',
    'Credential Type', 'KeySignTest', 'AadRecoveryEnabled', 'User Context', 'Error Phase', 'Client ErrorCode', 'Server ErrorCode',
    'AD Connectivity Test', 'AD Configuration Test', 'DRS Discovery Test', 'DRS Connectivity Test', 'Token Acquisition Test')

function ConvertFrom-ToolkitDsregOutput {
    param([AllowEmptyCollection()][string[]]$Lines)
    $fields = [ordered]@{}
    $section = ''
    foreach ($raw in @($Lines)) {
        if ($null -eq $raw) { continue }
        $line = [string]$raw
        if ($line -match '^\s*\|\s*(.+?)\s*\|\s*$') { $section = $Matches[1].Trim(); continue }
        $m = [regex]::Match($line, '^\s*([A-Za-z][A-Za-z0-9 ()\-/]*?)\s*:\s*(.*)$')
        if (-not $m.Success) { continue }
        $name = $m.Groups[1].Value.Trim()
        $value = $m.Groups[2].Value.Trim()
        if (-not $fields.Contains($name)) { $fields[$name] = $value }
        $qual = $section + '/' + $name
        if (-not $fields.Contains($qual)) { $fields[$qual] = $value }
    }
    return $fields
}

function Resolve-ToolkitJoinType {
    param([string]$AzureAdJoined, [string]$EnterpriseJoined, [string]$DomainJoined)
    $a = ($AzureAdJoined -eq 'YES'); $e = ($EnterpriseJoined -eq 'YES'); $d = ($DomainJoined -eq 'YES')
    if ($a -and $d) { return 'HybridJoined' }
    if ($a) { return 'EntraJoined' }
    if ($e -and $d) { return 'OnPremDrsJoined' }
    if ($d) { return 'DomainJoined' }
    if ([string]::IsNullOrEmpty($AzureAdJoined) -and [string]::IsNullOrEmpty($DomainJoined)) { return 'Unknown' }
    return 'Workgroup'
}

function Get-ToolkitDsregStatus {
    param([Parameter(Mandatory = $true)]$Context)
    $st = [ordered]@{
        Ran = $false; ExitCode = -1; RawOutput = @(); Fields = [ordered]@{}; JoinType = 'Unknown'
        RunContext = $Context.ContextKind; UserFieldsValid = (-not $Context.IsSystem); Notes = @()
    }
    $r = Invoke-ToolkitBoundedCommand -FilePath 'dsregcmd.exe' -Arguments @('/status') -TimeoutSeconds 90
    $st.Ran = $r.Started; $st.ExitCode = $r.ExitCode; $st.RawOutput = @($r.Output)
    if ($r.TimedOut) { $st.Notes = @('dsregcmd /status timed out after 90 seconds.') }
    $st.Fields = ConvertFrom-ToolkitDsregOutput -Lines $r.Output
    $st.JoinType = Resolve-ToolkitJoinType -AzureAdJoined ([string](Get-ToolkitDictValue $st.Fields 'AzureAdJoined' '')) -EnterpriseJoined ([string](Get-ToolkitDictValue $st.Fields 'EnterpriseJoined' '')) -DomainJoined ([string](Get-ToolkitDictValue $st.Fields 'DomainJoined' ''))
    $notes = New-Object System.Collections.Generic.List[string]
    foreach ($n in @($st.Notes)) { $notes.Add($n) }
    if ($Context.IsSystem) {
        $notes.Add('Run as SYSTEM: User State and SSO State (AzureAdPrt, NgcSet, WamDefaultSet) describe SYSTEM, not the end user. AzureAdPrt=NO here is not a user sign-in failure.')
    } elseif ($Context.IsAdmin) {
        $notes.Add('Run elevated: WamDefaultSet can show an error from an elevated prompt (Microsoft Learn); run once more in the user''s normal prompt for user state.')
    }
    $st.Notes = @($notes.ToArray())
    return [PSCustomObject]$st
}

function Get-ToolkitDsregField {
    param($Entra, [string]$Name)
    if ($null -eq $Entra) { return '' }
    return [string](Get-ToolkitDictValue $Entra.Fields $Name '')
}

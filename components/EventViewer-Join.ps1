# ============================================================================
# Component : EventViewer-Join
# Version   : 2.14.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Device join, Entra ID, domain and MDM state (read-only commands).
#             Embedded unchanged into both launchers by tools/sync-components.mjs.
# ============================================================================
# ============================================================================
# MODULE 7D: DEVICE JOIN, ENTRA ID, DOMAIN AND MDM STATE (READ-ONLY COMMANDS)
# ============================================================================
# LOCAL-ONLY: no command here contacts the network (no ping, no domain controller locator,
# no secure channel test, no time source query). nltest and w32tm are not run.
# Every run: dsregcmd /status (join type, tenant, device and PRT state; local state only).
# Domain-joined PCs : gpresult /r /scope:computer (applied computer policies, local) and
#                     Group Policy Operational errors in the window.
# Entra joined / hybrid / registered / MDM-enrolled PCs: the MDM enrollments under
#                     HKLM\SOFTWARE\Microsoft\Enrollments and the errors in the AAD,
#                     User Device Registration and DeviceManagement logs.
# Nothing here changes the device: no /leave, /refreshprt, /sc_reset or gpupdate.
function Protect-EvdIdentityText {
    # Replaces the computer name and the name of the account running the tool in report text
    # (the dsregcmd "Device Name" line, profile paths in dism.log, gpresult). Whole-name,
    # case-insensitive. Names shorter than 3 characters are left alone (they would over-match).
    # The computer name goes first because the account name can be part of it.
    param(
        [Parameter(Mandatory = $false)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Text
    )
    if ([string]::IsNullOrEmpty($Text)) { return $Text }
    $out = $Text
    try {
        foreach ($pair in @(@([string]$env:COMPUTERNAME, '<computer name masked>'), @([string]$env:USERNAME, '<account name masked>'))) {
            $nm = [string]$pair[0]
            if ($nm.Length -ge 3) {
                $out = [regex]::Replace($out, ('(?<![A-Za-z0-9_])' + [regex]::Escape($nm) + '(?![A-Za-z0-9_])'), [string]$pair[1], [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
            }
        }
    } catch { return $Text }
    return $out
}

function Invoke-EvdReadOnlyCommand {
    # Runs a console tool with a time limit (nltest and gpresult can wait a long time for
    # a domain controller that cannot be reached). Output is decoded with the OEM code page.
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,
        [Parameter(Mandatory = $false)]
        [string]$Arguments = '',
        [Parameter(Mandatory = $false)]
        [int]$TimeoutSeconds = 60
    )
    $res = [PSCustomObject]@{ Ran = $false; ExitCode = -1; TimedOut = $false; Output = @(); Error = '' }
    if (-not (Test-Path -LiteralPath $FilePath)) { $res.Error = 'not found: ' + $FilePath; return $res }
    $proc = $null
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $FilePath
        $psi.Arguments = $Arguments
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true
        if ($env:OS -eq 'Windows_NT') {
            $enc = Get-ToolkitOemEncoding
            $psi.StandardOutputEncoding = $enc
            $psi.StandardErrorEncoding = $enc
        }
        $proc = [System.Diagnostics.Process]::Start($psi)
        $outTask = $proc.StandardOutput.ReadToEndAsync()
        $errTask = $proc.StandardError.ReadToEndAsync()
        $res.Ran = $true
        if (-not $proc.WaitForExit([int]([math]::Max(1, $TimeoutSeconds) * 1000))) {
            try { $proc.Kill() } catch {}
            $res.TimedOut = $true
            $res.Error = 'timed out after ' + $TimeoutSeconds + ' s (stopped)'
            return $res
        }
        $proc.WaitForExit()
        $text = [string]$outTask.Result + [Environment]::NewLine + [string]$errTask.Result
        $res.ExitCode = $proc.ExitCode
        $res.Output = @(@($text -split "`r?`n") | ForEach-Object { ([string]$_).TrimEnd() } | Where-Object { $_ -ne '' })
    } catch {
        $res.Error = $_.Exception.Message
    } finally {
        if ($null -ne $proc) { try { $proc.Dispose() } catch {} }
    }
    return $res
}

# ConvertFrom-EvdDsregStatus: the "Name : Value" fields of dsregcmd /status (the field
# names are not translated). The first occurrence of a name wins. Join type from the
# Device State fields (AzureAdJoined / EnterpriseJoined / DomainJoined): YES/NO/NO Entra
# joined, NO/NO/YES domain joined, YES/NO/YES hybrid joined, NO/YES/YES on-premises DRS
# joined. WorkplaceJoined (Entra registered) is in User State, like AzureAdPrt; Microsoft
# documents that User State and SSO State need the user's own, non-elevated context.
function ConvertFrom-EvdDsregStatus {
    param(
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [string[]]$Lines = @()
    )
    $map = [ordered]@{}
    foreach ($ln in @($Lines)) {
        $m = [regex]::Match([string]$ln, '^\s*([A-Za-z][A-Za-z0-9 ]*?)\s*:\s(.*)$')
        if (-not $m.Success) { continue }
        $k = $m.Groups[1].Value.Trim()
        if (-not $map.Contains($k)) { $map[$k] = $m.Groups[2].Value.Trim() }
    }
    $f = { param([string]$Key) if ($map.Contains($Key)) { [string]$map[$Key] } else { '' } }
    $aad = ((& $f 'AzureAdJoined') -eq 'YES')
    $dom = ((& $f 'DomainJoined') -eq 'YES')
    $ent = ((& $f 'EnterpriseJoined') -eq 'YES')
    $wpj = ((& $f 'WorkplaceJoined') -eq 'YES')
    $joinType = $(if ($aad -and $dom) { 'Microsoft Entra hybrid joined (Active Directory domain + Entra ID)' }
                  elseif ($aad) { 'Microsoft Entra joined' }
                  elseif ($ent) { 'On-premises DRS joined (Active Directory domain + on-premises device registration)' }
                  elseif ($dom) { 'Active Directory domain joined (not in Entra ID)' }
                  elseif ($wpj) { 'Microsoft Entra registered (work or school account added)' }
                  elseif ($map.Count -eq 0) { 'Unknown (dsregcmd /status gave no fields)' }
                  else { 'Not joined (workgroup / personal device)' })
    return [PSCustomObject]@{
        Fields           = $map
        Parsed           = ($map.Count -gt 0)
        AzureAdJoined    = $aad
        DomainJoined     = $dom
        EnterpriseJoined = $ent
        WorkplaceJoined  = $wpj
        JoinType         = $joinType
        DomainName       = (& $f 'DomainName')
        TenantName       = (& $f 'TenantName')
        TenantId         = (& $f 'TenantId')
        DeviceId         = (& $f 'DeviceId')
        DeviceAuthStatus = (& $f 'DeviceAuthStatus')
        AzureAdPrt       = (& $f 'AzureAdPrt')
        AzureAdPrtUpdate = (& $f 'AzureAdPrtUpdateTime')
        MdmUrl           = (& $f 'MdmUrl')
    }
}

# Get-EvdJoinVerdict: one scorecard line for the join state. A PC that is not joined is
# normal ([OK]); an unreachable domain controller is normal off the corporate network or
# without VPN ([INFO]). Only a failed secure channel WITH a reachable domain controller,
# or an Entra device authentication status other than SUCCESS, is a [WARN].
function Get-EvdJoinVerdict {
    param(
        [Parameter(Mandatory = $true)]
        $Dsreg,
        [Parameter(Mandatory = $false)]
        [bool]$PartOfDomain = $false,
        [Parameter(Mandatory = $false)]
        $DcFound = $null,
        [Parameter(Mandatory = $false)]
        $SecureChannelOk = $null,
        [Parameter(Mandatory = $false)]
        [int]$MdmCount = 0
    )
    $isDomain = ($PartOfDomain -or $Dsreg.DomainJoined)
    $isCloud = ($Dsreg.AzureAdJoined -or $Dsreg.WorkplaceJoined -or $Dsreg.EnterpriseJoined)
    $parts = [System.Collections.Generic.List[string]]::new()
    $parts.Add([string]$Dsreg.JoinType)
    $status = 'OK'
    $problem = ''
    if ($isDomain) {
        if ($null -eq $DcFound) { $parts.Add('DC=not checked') }
        elseif (-not $DcFound) { $parts.Add('DC=not reachable (normal off the corporate network or without VPN)'); if ($status -eq 'OK') { $status = 'INFO' } }
        else {
            $parts.Add('DC=found')
            if ($null -ne $SecureChannelOk -and -not $SecureChannelOk) { $parts.Add('SecureChannel=FAILED'); $status = 'WARN'; $problem = 'the computer secure channel to the domain failed while a domain controller was reachable (nltest /sc_query)' }
            elseif ($SecureChannelOk) { $parts.Add('SecureChannel=OK') }
        }
    }
    if ($Dsreg.AzureAdJoined -or $Dsreg.EnterpriseJoined) {
        $das = [string]$Dsreg.DeviceAuthStatus
        if (-not [string]::IsNullOrEmpty($das)) {
            $parts.Add('DeviceAuthStatus=' + $das)
            if ($das -ne 'SUCCESS') { $status = 'WARN'; $problem = $(if ($problem) { $problem + '; ' } else { '' }) + 'Entra device authentication status is ' + $das + ' (dsregcmd /status)' }
        }
    }
    if ($MdmCount -gt 0) { $parts.Add('MDM enrollments=' + $MdmCount) }
    if (-not $isDomain -and -not $isCloud -and $MdmCount -eq 0 -and $Dsreg.Parsed) { $parts.Add('normal, nothing to fix') }
    if (-not $Dsreg.Parsed -and $status -eq 'OK') { $status = 'INFO' }
    return [PSCustomObject]@{ Status = $status; Line = ($parts -join ' | '); Problem = $problem }
}

# Get-EvdMdmEnrollments: MDM enrollments recorded under HKLM\SOFTWARE\Microsoft\Enrollments
# (only keys with a ProviderID; Intune shows as "MS DM Server"). Read-only registry access.
function Get-EvdMdmEnrollments {
    $rows = [System.Collections.Generic.List[object]]::new()
    try {
        foreach ($k in @(Get-ChildItem -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Enrollments' -ErrorAction Stop)) {
            $p = $null
            try { $p = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction Stop } catch { continue }
            $prov = [string](Get-ToolkitSafeProperty -InputObject $p -PropertyName 'ProviderID' -DefaultValue '')
            if ([string]::IsNullOrWhiteSpace($prov)) { continue }
            $rows.Add([PSCustomObject]@{
                EnrollmentId    = [string]$k.PSChildName
                ProviderID      = $prov
                UPN             = [string](Get-ToolkitSafeProperty -InputObject $p -PropertyName 'UPN' -DefaultValue '')
                EnrollmentType  = [string](Get-ToolkitSafeProperty -InputObject $p -PropertyName 'EnrollmentType' -DefaultValue '')
                EnrollmentState = [string](Get-ToolkitSafeProperty -InputObject $p -PropertyName 'EnrollmentState' -DefaultValue '')
                DiscoveryUrl    = [string](Get-ToolkitSafeProperty -InputObject $p -PropertyName 'DiscoveryServiceFullURL' -DefaultValue '')
            })
        }
    } catch {}
    return @($rows.ToArray())
}

function Get-EvdJoinDiagnostics {
    param(
        [Parameter(Mandatory = $true)]
        [datetime]$Since,
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]]$Notes
    )
    Enter-EvdStep -Label 'Device join, Entra ID, domain and MDM status (dsregcmd /status and other read-only checks)'
    $sys32 = Join-Path $env:SystemRoot 'System32'
    $commands = [System.Collections.Generic.List[object]]::new()
    $addCmd = {
        param([string]$Name, $Res)
        $commands.Add([PSCustomObject]@{ Command = $Name; Ran = $Res.Ran; ExitCode = $Res.ExitCode; TimedOut = $Res.TimedOut; Error = $Res.Error; Output = @(@($Res.Output) | ForEach-Object { Protect-EvdIdentityText -Text ([string]$_) }) })
    }

    $partOfDomain = $false
    $domainName = ''
    try {
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
        $partOfDomain = [bool](Get-ToolkitSafeProperty -InputObject $cs -PropertyName 'PartOfDomain' -DefaultValue $false)
        if ($partOfDomain) { $domainName = [string](Get-ToolkitSafeProperty -InputObject $cs -PropertyName 'Domain' -DefaultValue '') }
    } catch {}

    Write-ToolkitActivityStatus -Text 'dsregcmd /status'
    $ds = Invoke-EvdReadOnlyCommand -FilePath (Join-Path $sys32 'dsregcmd.exe') -Arguments '/status' -TimeoutSeconds 60
    & $addCmd 'dsregcmd /status' $ds
    $dsreg = ConvertFrom-EvdDsregStatus -Lines @($ds.Output)
    if (-not $ds.Ran -or -not $dsreg.Parsed) {
        if ($null -ne $Notes) { $Notes.Add('dsregcmd /status gave no readable fields (' + $(if ($ds.Error) { $ds.Error } else { 'exit ' + $ds.ExitCode }) + ').') }
    }
    if ([string]::IsNullOrEmpty($domainName) -and $dsreg.DomainJoined) { $domainName = $dsreg.DomainName }
    $isDomain = ($partOfDomain -or $dsreg.DomainJoined)

    $dcFound = $null
    $scOk = $null
    $dcName = ''
    $events = [System.Collections.Generic.List[object]]::new()
    $logNames = [System.Collections.Generic.List[string]]::new()
    if ($isDomain -and -not [string]::IsNullOrWhiteSpace($domainName)) {
        # Domain controller locator and secure channel (nltest) and the time source (w32tm) are NOT
        # checked: they would contact the network. DcFound and SecureChannelOk stay $null ("not checked").
        if ($null -ne $Notes) { $Notes.Add('Domain controller locator, secure channel and time source were not checked (local-only mode: no network calls).') }
        Write-ToolkitActivityStatus -Text 'gpresult /r /scope:computer'
        & $addCmd 'gpresult /r /scope:computer' (Invoke-EvdReadOnlyCommand -FilePath (Join-Path $sys32 'gpresult.exe') -Arguments '/r /scope:computer' -TimeoutSeconds 120)
        $logNames.Add('Microsoft-Windows-GroupPolicy/Operational')
    } elseif ($isDomain) {
        if ($null -ne $Notes) { $Notes.Add('Domain joined but the domain name could not be read; gpresult was not run.') }
    }

    Write-ToolkitActivityStatus -Text 'MDM enrollments (registry, read-only)'
    # The Enrollments key also holds Windows' built-in "Local / Cloud / Deploy Authority" entries (no UPN, no
    # management server). They are not enrollments, so they are not counted and do not make the PC look managed.
    [object[]]$mdmAll = @(Get-EvdMdmEnrollments)
    [object[]]$mdm = @($mdmAll | Where-Object { [string]$_.ProviderID -notmatch '(?i)(local|cloud|deploy)\W*authority' })
    $mdmBuiltInCount = (Get-ToolkitItemCount $mdmAll) - (Get-ToolkitItemCount $mdm)
    if ($dsreg.AzureAdJoined -or $dsreg.WorkplaceJoined -or $dsreg.EnterpriseJoined -or (Get-ToolkitItemCount $mdm) -gt 0) {
        foreach ($ln in @('Microsoft-Windows-AAD/Operational', 'Microsoft-Windows-User Device Registration/Admin', 'Microsoft-Windows-DeviceManagement-Enterprise-Diagnostics-Provider/Admin')) { $logNames.Add($ln) }
    }
    $logSummary = [System.Collections.Generic.List[object]]::new()
    foreach ($ln in $logNames) {
        Write-ToolkitActivityStatus -Text ('Errors in ' + $ln)
        [object[]]$evs = @(Invoke-EvdSafeWinEventQuery -FilterHashtable @{ LogName = $ln; Level = @(1, 2); StartTime = $Since } -Notes $Notes)
        $rows = [System.Collections.Generic.List[object]]::new()
        foreach ($e in $evs) {
            if ($null -eq $e) { continue }
            $rows.Add([PSCustomObject]@{
                TimeCreated  = (Get-EvdSafeEventTimestamp -EventRecord $e)
                LogName      = $ln
                EventId      = (Get-EvdSafeEventId -EventRecord $e)
                ProviderName = (Get-EvdSafeProviderName -EventRecord $e)
                Message      = (Format-EvdEventMessage -EventRecord $e -MaxLength 400)
            })
        }
        foreach ($r in $rows) { $events.Add($r) }
        $rec = Get-EvdRecency -Times @($rows | ForEach-Object { $_.TimeCreated }) -Now (Get-Date) -LastBoot $null
        $logSummary.Add([PSCustomObject]@{ LogName = $ln; Count = $rows.Count; Recency = $rec })
    }

    $verdict = Get-EvdJoinVerdict -Dsreg $dsreg -PartOfDomain $partOfDomain -DcFound $dcFound -SecureChannelOk $scOk -MdmCount (Get-ToolkitItemCount $mdm)
    $tag = $(if ($verdict.Status -eq 'WARN') { '[WARN]' } elseif ($verdict.Status -eq 'INFO') { '[INFO]' } else { '[OK]  ' })
    Write-Host ('  - ' + $tag + ' Device join                  : ' + $verdict.Line) -ForegroundColor $(if ($verdict.Status -eq 'WARN') { 'Yellow' } elseif ($verdict.Status -eq 'INFO') { 'Cyan' } else { 'Green' })
    if ($dsreg.AzureAdJoined -or $dsreg.WorkplaceJoined) {
        Write-Host ('  - [INFO] Entra ID                     : Tenant=' + $dsreg.TenantName + ' | AzureAdPrt=' + $(if ($dsreg.AzureAdPrt) { $dsreg.AzureAdPrt } else { 'n/a' }) + ' (for ' + $env:USERDOMAIN + '\' + $env:USERNAME + ', the account running this tool)') -ForegroundColor Gray
    }
    if ($isDomain) {
        Write-Host ('  - [INFO] Domain                       : ' + $domainName + ' | DC=' + $(if ($dcName) { $dcName } elseif ($null -eq $dcFound) { 'not checked' } elseif ($dcFound) { 'found' } else { 'not reachable' }) + ' | SecureChannel=' + $(if ($null -eq $scOk) { 'not checked' } elseif ($scOk) { 'OK' } else { 'FAILED' })) -ForegroundColor Gray
    }
    Write-Host ('  - [INFO] MDM enrollments              : ' + (Get-ToolkitItemCount $mdm) + $(if ((Get-ToolkitItemCount $mdm) -gt 0) { ' (' + ((@($mdm | ForEach-Object { $_.ProviderID }) | Select-Object -Unique) -join ', ') + ')' } else { '' })) -ForegroundColor Gray
    foreach ($ls in $logSummary) {
        if ($ls.Count -gt 0) { Write-Host ('  - [INFO] ' + $ls.LogName + ' : ' + $ls.Count + ' error(s), ' + $ls.Recency.Status + ', last ' + ([datetime]$ls.Recency.LastSeen).ToString('yyyy-MM-dd HH:mm')) -ForegroundColor Gray }
    }
    foreach ($c in $commands) {
        if ($c.TimedOut -and $null -ne $Notes) { $Notes.Add($c.Command + ' ' + $c.Error + '.') }
    }
    Write-Host ''

    return [PSCustomObject]@{
        Dsreg           = $dsreg
        JoinType        = $dsreg.JoinType
        PartOfDomain    = $partOfDomain
        IsDomain        = $isDomain
        DomainName      = $domainName
        DcFound         = $dcFound
        DcName          = $dcName
        SecureChannelOk = $scOk
        MdmEnrollments  = $mdm
        MdmBuiltInCount = $mdmBuiltInCount
        Events          = @($events.ToArray())
        LogSummary      = @($logSummary.ToArray())
        Commands        = @($commands.ToArray())
        Verdict         = $verdict
        RunAs           = '<account name masked>'
    }
}

# Save-EvdJoinFiles: Mode 1 companion files for the join checks
function Save-EvdJoinFiles {
    param(
        [Parameter(Mandatory = $false)]
        $JoinInfo = $null,
        [Parameter(Mandatory = $true)]
        [string]$CompDir
    )
    if ($null -eq $JoinInfo) { return }
    try {
        [void](New-Item -ItemType Directory -Path $CompDir -Force)
        $txt = [System.Collections.Generic.List[string]]::new()
        $txt.Add('Device join, Entra ID, domain and MDM status (read-only commands, run as ' + $JoinInfo.RunAs + ')')
        $txt.Add('Verdict: [' + $JoinInfo.Verdict.Status + '] ' + $JoinInfo.Verdict.Line)
        foreach ($c in @($JoinInfo.Commands)) {
            $txt.Add('')
            $txt.Add('=== ' + $c.Command + ' (exit ' + $c.ExitCode + $(if ($c.TimedOut) { ', timed out' } else { '' }) + $(if ($c.Error) { ', ' + $c.Error } else { '' }) + ') ===')
            foreach ($l in @($c.Output)) { $txt.Add([string]$l) }
        }
        [System.IO.File]::WriteAllLines((Join-Path $CompDir 'device_join_status.txt'), $txt.ToArray(), [System.Text.Encoding]::UTF8)
        $mdmPath = Join-Path $CompDir 'mdm_enrollments.csv'
        if ((Get-ToolkitItemCount $JoinInfo.MdmEnrollments) -gt 0) { @($JoinInfo.MdmEnrollments) | Export-Csv -LiteralPath $mdmPath -NoTypeInformation -Encoding $script:EvdCsvEncoding }
        else { [System.IO.File]::WriteAllText($mdmPath, ('"EnrollmentId","ProviderID","UPN","EnrollmentType","EnrollmentState","DiscoveryUrl"' + [Environment]::NewLine), [System.Text.Encoding]::UTF8) }
        $evPath = Join-Path $CompDir 'device_join_events.csv'
        if ((Get-ToolkitItemCount $JoinInfo.Events) -gt 0) { @($JoinInfo.Events) | Export-Csv -LiteralPath $evPath -NoTypeInformation -Encoding $script:EvdCsvEncoding }
        else { [System.IO.File]::WriteAllText($evPath, ('"TimeCreated","LogName","EventId","ProviderName","Message"' + [Environment]::NewLine), [System.Text.Encoding]::UTF8) }
        Write-Host ('  - [OK]   Device join files            : device_join_status.txt, mdm_enrollments.csv, device_join_events.csv') -ForegroundColor Green
    } catch {
        Write-Host ('  - [WARN] Device join files            : ' + $_.Exception.Message) -ForegroundColor Yellow
    }
}

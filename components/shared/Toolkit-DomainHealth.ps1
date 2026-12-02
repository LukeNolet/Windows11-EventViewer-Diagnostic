# ============================================================================
# Component : Toolkit-DomainHealth
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: BoundedCommand, Dsregcmd, EndpointTest
# Purpose   : Active Directory member health, read-only commands only.
#               Get-ToolkitDomainHealth - DC locator (nltest /dsgetdc, SRV record
#                   _ldap._tcp.dc._msdcs), site, DC ports 53/88/135/389/445/3268,
#                   SYSVOL and NETLOGON, secure channel (nltest /sc_query), time
#                   source and offset to the DC, gpresult (computer), user and
#                   computer Kerberos tickets (klist), hybrid join diagnostics and
#                   the Configuration Manager log. Never resets the secure channel,
#                   resyncs the clock, purges tickets or rejoins the domain.
#               Get-ToolkitGroupPolicyHealth - GroupPolicy/Operational errors,
#                   warnings, the last error and the last completed processing.
# Source    : Windows11-Intune-MDM-Diagnostic 1.1.0, renamed with the Toolkit-
#             prefix so the Event Viewer tool or an all-in-one script can
#             include it unchanged.
# ============================================================================
Set-StrictMode -Version 2.0

function Get-ToolkitDomainHealth {
    param([Parameter(Mandatory = $true)]$Inventory, [Parameter(Mandatory = $true)]$Entra, [string]$OutputDir = '', [bool]$IsAdmin = $false)
    $dh = [ordered]@{
        Applicable = $false; Domain = ''; DcName = ''; DcAddress = ''; DcReachable = $null; SecureChannel = 'Unknown'
        SecureChannelText = ''; TimeSource = ''; TimeOffsetSeconds = $null; GpResultSummary = @(); MdmPolicyFromGp = 'Unknown'
        HybridJoin = 'NotApplicable'; HybridDiagnostics = [ordered]@{}; CoManagement = [ordered]@{ ClientInstalled = $false; LogPresent = $false; Lines = @() }
        KerberosTickets = 'NotCollected'; MachineKerberosTickets = 'NotCollected'; Site = ''; DcLocatorDns = 'NotTested'; DcSrvTargets = @()
        DcPorts = @(); BlockedDcPorts = @(); SysvolReachable = $null; NetlogonReachable = $null; Commands = @(); Errors = @()
    }
    $joined = ([bool]$Inventory.PartOfDomain) -or ((Get-ToolkitDsregField $Entra 'DomainJoined') -eq 'YES')
    if (-not $joined) { return [PSCustomObject]$dh }
    $dh.Applicable = $true
    $dom = Get-ToolkitDsregField $Entra 'DomainName'
    if ([string]::IsNullOrEmpty($dom)) { $dom = [string]$Inventory.Domain }
    $dh.Domain = $dom
    $cmds = New-Object System.Collections.Generic.List[object]

    $dc = Invoke-ToolkitBoundedCommand -FilePath 'nltest.exe' -Arguments @('/dsgetdc:' + $dom) -TimeoutSeconds 45
    $cmds.Add([PSCustomObject]@{ Command = 'nltest /dsgetdc:' + $dom; ExitCode = $dc.ExitCode; Output = @($dc.Output) })
    if ($dc.ExitCode -eq 0) {
        $dh.DcReachable = $true
        foreach ($l in $dc.Output) {
            if ($l -match '^\s*DC:\s*\\\\(\S+)') { $dh.DcName = $Matches[1] }
            if ($l -match '^\s*Address:\s*\\\\(\S+)') { $dh.DcAddress = $Matches[1] }
        }
    } else { $dh.DcReachable = $false }

    $sc = Invoke-ToolkitBoundedCommand -FilePath 'nltest.exe' -Arguments @('/sc_query:' + $dom) -TimeoutSeconds 45
    $cmds.Add([PSCustomObject]@{ Command = 'nltest /sc_query:' + $dom; ExitCode = $sc.ExitCode; Output = @($sc.Output) })
    $scText = (@($sc.Output) -join ' ')
    $dh.SecureChannelText = $scText.Trim()
    if ($sc.ExitCode -eq 0 -and $scText -match 'NERR_Success') { $dh.SecureChannel = 'OK' }
    elseif ($dh.DcReachable -eq $false) { $dh.SecureChannel = 'NoDcReachable' }
    else { $dh.SecureChannel = 'Failed' }

    $src = Invoke-ToolkitBoundedCommand -FilePath 'w32tm.exe' -Arguments @('/query', '/source') -TimeoutSeconds 20
    $cmds.Add([PSCustomObject]@{ Command = 'w32tm /query /source'; ExitCode = $src.ExitCode; Output = @($src.Output) })
    $dh.TimeSource = ((@($src.Output) | Where-Object { $_ -and $_.Trim() }) | Select-Object -First 1)
    if ($null -eq $dh.TimeSource) { $dh.TimeSource = '' }
    if (-not [string]::IsNullOrEmpty($dh.DcName)) {
        $sk = Invoke-ToolkitBoundedCommand -FilePath 'w32tm.exe' -Arguments @('/stripchart', ('/computer:' + $dh.DcName), '/samples:3', '/dataonly') -TimeoutSeconds 30
        $cmds.Add([PSCustomObject]@{ Command = 'w32tm /stripchart /computer:<DC> /samples:3 /dataonly'; ExitCode = $sk.ExitCode; Output = @($sk.Output) })
        $offsets = New-Object System.Collections.Generic.List[double]
        foreach ($l in $sk.Output) {
            if ($l -match ',\s*([+-]?\d+(\.\d+)?)s\s*$') { $offsets.Add([double]$Matches[1]) }
        }
        if ($offsets.Count -gt 0) { $dh.TimeOffsetSeconds = [Math]::Round(($offsets | Measure-Object -Average).Average, 2) }
    }

    $gp = Invoke-ToolkitBoundedCommand -FilePath 'gpresult.exe' -Arguments @('/scope', 'computer', '/r') -TimeoutSeconds 120
    $cmds.Add([PSCustomObject]@{ Command = 'gpresult /scope computer /r'; ExitCode = $gp.ExitCode; Output = @($gp.Output) })
    $dh.GpResultSummary = @($gp.Output | Where-Object { $_ -and $_.Trim() } | Select-Object -First 80)
    if (-not [string]::IsNullOrEmpty($OutputDir)) {
        $xmlPath = Join-Path $OutputDir 'GPResult_Computer.xml'
        $gx = Invoke-ToolkitBoundedCommand -FilePath 'gpresult.exe' -Arguments @('/scope', 'computer', '/x', $xmlPath, '/f') -TimeoutSeconds 180
        $cmds.Add([PSCustomObject]@{ Command = 'gpresult /scope computer /x GPResult_Computer.xml /f'; ExitCode = $gx.ExitCode; Output = @($gx.Output) })
        if (Test-Path -LiteralPath $xmlPath) {
            try {
                $xt = [System.IO.File]::ReadAllText($xmlPath)
                if ($xt -match 'Enable automatic MDM enrollment using default') { $dh.MdmPolicyFromGp = 'AutoEnrollmentPolicyPresent' }
                elseif ($xt -match 'Disable MDM Enrollment') { $dh.MdmPolicyFromGp = 'DisableMdmEnrollmentPresent' }
                else { $dh.MdmPolicyFromGp = 'NotFoundInComputerPolicy' }
                if ($xt -match 'Disable MDM Enrollment') { $dh.MdmPolicyFromGp = 'DisableMdmEnrollmentPresent' }
            } catch { $dh.Errors = @($dh.Errors) + @('gpresult XML: ' + $_.Exception.Message) }
        }
    }

    $kl = Invoke-ToolkitBoundedCommand -FilePath 'klist.exe' -Arguments @() -TimeoutSeconds 20
    $cmds.Add([PSCustomObject]@{ Command = 'klist'; ExitCode = $kl.ExitCode; Output = @($kl.Output) })
    if ($kl.ExitCode -eq 0) {
        $count = 0
        foreach ($l in $kl.Output) { if ($l -match 'Cached Tickets:\s*\((\d+)\)') { $count = [int]$Matches[1] } }
        $dh.KerberosTickets = ('Cached tickets for this session: ' + $count)
    }

    # DC locator: the SRV records Windows uses to find a domain controller.
    try {
        $srv = @(Resolve-DnsName -Name ('_ldap._tcp.dc._msdcs.' + $dom) -Type SRV -DnsOnly -ErrorAction Stop | Where-Object { $_.Type -eq 'SRV' })
        $dh.DcLocatorDns = $(if ($srv.Count -gt 0) { 'OK' } else { 'NoRecords' })
        $dh.DcSrvTargets = @($srv | Select-Object -First 10 | ForEach-Object { [string]$_.NameTarget })
    } catch {
        if ($_.Exception.Message -match '(?i)not recognized|CommandNotFound') { $dh.DcLocatorDns = 'NotTested (Resolve-DnsName not available)' }
        else { $dh.DcLocatorDns = 'Failed: ' + $_.Exception.Message }
    }
    $site = Invoke-ToolkitBoundedCommand -FilePath 'nltest.exe' -Arguments @('/dsgetsite') -TimeoutSeconds 30
    $cmds.Add([PSCustomObject]@{ Command = 'nltest /dsgetsite'; ExitCode = $site.ExitCode; Output = @($site.Output) })
    if ($site.ExitCode -eq 0) { $dh.Site = [string](@($site.Output | Where-Object { $_ -and $_.Trim() }) | Select-Object -First 1) }
    # Ports a member needs on its domain controller (read-only TCP connect).
    $dcHost = $dh.DcName
    if ([string]::IsNullOrEmpty($dcHost)) { $dcHost = $dh.DcAddress }
    if (-not [string]::IsNullOrEmpty($dcHost)) {
        $ports = New-Object System.Collections.Generic.List[object]
        foreach ($pp in @(@(53, 'DNS'), @(88, 'Kerberos'), @(135, 'RPC endpoint mapper'), @(389, 'LDAP'), @(445, 'SMB (SYSVOL, NETLOGON)'), @(3268, 'Global catalog'))) {
            $r = Test-ToolkitTcpPort -HostName $dcHost -Port $pp[0] -TimeoutMs 3000
            $ports.Add([PSCustomObject]@{ Port = $pp[0]; Service = $pp[1]; Result = $r })
        }
        $dh.DcPorts = @($ports.ToArray())
        $dh.BlockedDcPorts = @($ports | Where-Object { $_.Result -ne 'Connected' -and $_.Port -ne 3268 -and $_.Port -ne 53 } | ForEach-Object { [string]$_.Port + ' ' + $_.Service })
        foreach ($share in @('SYSVOL', 'NETLOGON')) {
            $sv = Invoke-ToolkitBoundedCommand -FilePath 'cmd.exe' -Arguments @('/d', '/c', 'dir', ('\\' + $dom + '\' + $share)) -TimeoutSeconds 25
            $ok = ($sv.ExitCode -eq 0 -and -not $sv.TimedOut)
            if ($share -eq 'SYSVOL') { $dh.SysvolReachable = $ok } else { $dh.NetlogonReachable = $ok }
        }
    }
    if ($IsAdmin) {
        $mk = Invoke-ToolkitBoundedCommand -FilePath 'klist.exe' -Arguments @('-li', '0x3e7') -TimeoutSeconds 20
        $cmds.Add([PSCustomObject]@{ Command = 'klist -li 0x3e7'; ExitCode = $mk.ExitCode; Output = @($mk.Output) })
        if ($mk.ExitCode -eq 0) {
            $mc = 0
            foreach ($l in $mk.Output) { if ($l -match 'Cached Tickets:\s*\((\d+)\)') { $mc = [int]$Matches[1] } }
            $dh.MachineKerberosTickets = ('Cached tickets for the computer account: ' + $mc)
        }
    } else { $dh.MachineKerberosTickets = 'Needs Administrator' }

    $hd = [ordered]@{}
    foreach ($k in @('User Context', 'AD Connectivity Test', 'AD Configuration Test', 'DRS Discovery Test', 'DRS Connectivity Test', 'Token Acquisition Test', 'Error Phase', 'Client ErrorCode', 'Server ErrorCode')) {
        $v = Get-ToolkitDsregField $Entra $k
        if ($v) { $hd[$k] = $v }
    }
    $dh.HybridDiagnostics = $hd
    $jt = $Entra.JoinType
    if ($jt -eq 'HybridJoined') { $dh.HybridJoin = 'Joined' }
    elseif ($jt -eq 'DomainJoined') { $dh.HybridJoin = 'NotJoined' }

    $ccmLog = Join-Path $env:windir 'CCM\logs\CoManagementHandler.log'
    try { $dh.CoManagement.ClientInstalled = ($null -ne (Get-Service -Name 'CcmExec' -ErrorAction SilentlyContinue)) } catch {}
    if (Test-Path -LiteralPath $ccmLog) {
        $dh.CoManagement.LogPresent = $true
        try { $dh.CoManagement.Lines = @(Get-Content -LiteralPath $ccmLog -Tail 40 -ErrorAction Stop) } catch {}
    }
    $dh.Commands = @($cmds.ToArray())
    return [PSCustomObject]$dh
}

function Get-ToolkitGroupPolicyHealth {
    param([int]$Days = 7)
    $st = [ordered]@{ Site = ''; Errors = 0; Warnings = 0; LastError = ''; LastCompleted = ''; Notes = @() }
    $site = Invoke-ToolkitBoundedCommand -FilePath 'nltest.exe' -Arguments @('/dsgetsite') -TimeoutSeconds 30
    if ($site.ExitCode -eq 0) { $st.Site = [string](@($site.Output | Where-Object { $_ -and $_.Trim() }) | Select-Object -First 1) }
    try {
        $ev = @(Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-GroupPolicy/Operational'; StartTime = (Get-Date).AddDays(-1 * $Days) } -MaxEvents 3000 -ErrorAction Stop)
        $err = @($ev | Where-Object { $_.Level -eq 2 }); $warn = @($ev | Where-Object { $_.Level -eq 3 })
        $st.Errors = $err.Count; $st.Warnings = $warn.Count
        if ($err.Count -gt 0) { $m = ''; try { $m = ([string]$err[0].Message -replace '\s+', ' ') } catch {}; if ($m.Length -gt 300) { $m = $m.Substring(0, 300) }; $st.LastError = $err[0].TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' ID ' + $err[0].Id + ': ' + $m }
        $done = @($ev | Where-Object { $_.Level -eq 4 -and ([string]$_.Message) -match '(?i)completed .*policy processing' } | Select-Object -First 1)
        if ($done.Count -gt 0) { $st.LastCompleted = $done[0].TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' (event ' + $done[0].Id + ')' }
    } catch {
        if ($_.Exception.Message -notmatch '(?i)No events were found') { $st.Notes = @($st.Notes) + @('GroupPolicy/Operational: ' + $_.Exception.Message) }
    }
    return [PSCustomObject]$st
}

# ============================================================================
# Component : Toolkit-EndpointTest
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: BoundedCommand, RegistryTree
# Purpose   : Read-only reachability tests for a host name.
#               Test-ToolkitTcpPort           - Connected, Timeout or Failed: <reason>
#               Test-ToolkitTlsHandshake      - TlsOk / TlsFailed with policy errors,
#                                               issuer and subject. The validation
#                                               callback only RECORDS the result; an
#                                               invalid certificate still fails.
#               Test-ToolkitHttpReachability  - "HTTP <code>" or NoHttpResponse
#               Get-ToolkitProxyConfiguration - netsh winhttp show proxy and the
#                                               current user's Internet Settings proxy
#             An HTTP answer (even 401 / 404) proves reachability only.
# Source    : Windows11-Intune-MDM-Diagnostic 1.0.0, renamed with the Toolkit-
#             prefix. Written there first, moved here so later tools reuse it.
# ============================================================================
Set-StrictMode -Version 2.0

function Test-ToolkitTcpPort {
    param([string]$HostName, [int]$Port, [int]$TimeoutMs = 5000)
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $ar = $client.BeginConnect($HostName, $Port, $null, $null)
        if (-not $ar.AsyncWaitHandle.WaitOne($TimeoutMs)) { return 'Timeout' }
        $client.EndConnect($ar)
        return 'Connected'
    } catch {
        return ('Failed: ' + $_.Exception.Message)
    } finally { $client.Close() }
}

function Test-ToolkitTlsHandshake {
    param([string]$HostName, [int]$TimeoutMs = 8000)
    $res = [ordered]@{ Result = 'NotTested'; PolicyErrors = ''; Issuer = ''; Subject = '' }
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $ar = $client.BeginConnect($HostName, 443, $null, $null)
        if (-not $ar.AsyncWaitHandle.WaitOne($TimeoutMs)) { $res.Result = 'TcpTimeout'; return [PSCustomObject]$res }
        $client.EndConnect($ar)
        $state = @{ Errors = 'None'; Issuer = ''; Subject = '' }
        # The callback only RECORDS the result and returns the normal answer: an
        # invalid certificate still fails. Certificate validation is never disabled.
        $cbBlock = {
            param($sender, $cert, $chain, $errors)
            $state.Errors = [string]$errors
            if ($null -ne $cert) { $state.Issuer = [string]$cert.Issuer; $state.Subject = [string]$cert.Subject }
            return ($errors -eq [System.Net.Security.SslPolicyErrors]::None)
        }.GetNewClosure()
        $cb = [System.Net.Security.RemoteCertificateValidationCallback]$cbBlock
        $ssl = New-Object System.Net.Security.SslStream($client.GetStream(), $false, $cb)
        try {
            $ssl.ReadTimeout = $TimeoutMs; $ssl.WriteTimeout = $TimeoutMs
            $ssl.AuthenticateAsClient($HostName)
            $res.Result = 'TlsOk'
        } catch {
            $res.Result = 'TlsFailed'
        } finally { $ssl.Dispose() }
        $res.PolicyErrors = $state.Errors; $res.Issuer = $state.Issuer; $res.Subject = $state.Subject
    } catch {
        $res.Result = 'TcpFailed'
    } finally { $client.Close() }
    return [PSCustomObject]$res
}

function Test-ToolkitHttpReachability {
    param([string]$Url, [int]$TimeoutMs = 10000)
    try {
        $req = [System.Net.HttpWebRequest]::Create($Url)
        $req.Method = 'GET'; $req.Timeout = $TimeoutMs; $req.AllowAutoRedirect = $false
        $resp = $req.GetResponse()
        $code = [int]$resp.StatusCode
        $resp.Close()
        return ('HTTP ' + $code)
    } catch [System.Net.WebException] {
        $resp = $_.Exception.Response
        if ($null -ne $resp) { $code = [int]$resp.StatusCode; $resp.Close(); return ('HTTP ' + $code) }
        return ('NoHttpResponse: ' + $_.Exception.Status)
    } catch {
        return ('NoHttpResponse: ' + $_.Exception.Message)
    }
}

function Get-ToolkitProxyConfiguration {
    param([bool]$IsSystem = $false)
    $p = [ordered]@{ WinHttp = @(); UserProxyEnable = $null; UserProxyServer = ''; UserAutoConfigUrl = ''; UserContextNote = '' }
    $r = Invoke-ToolkitBoundedCommand -FilePath 'netsh.exe' -Arguments @('winhttp', 'show', 'proxy') -TimeoutSeconds 15
    $p.WinHttp = @($r.Output | Where-Object { $_ -and $_.Trim() })
    $is = Get-ToolkitRegistryKeyState -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    if ($is.Status -eq 'Present') {
        $p.UserProxyEnable = Get-ToolkitDictValue $is.Values 'ProxyEnable' $null
        $p.UserProxyServer = [string](Get-ToolkitDictValue $is.Values 'ProxyServer' '')
        $p.UserAutoConfigUrl = [string](Get-ToolkitDictValue $is.Values 'AutoConfigURL' '')
    }
    if ($IsSystem) { $p.UserContextNote = 'Run as SYSTEM: the user proxy values above belong to SYSTEM. Run the tool once as the signed-in user for the user proxy.' }
    return [PSCustomObject]$p
}

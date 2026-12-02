# ============================================================================
# Component : Toolkit-GraphRequest
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: SafeHelpers; Microsoft.Graph.Authentication (Invoke-MgGraphRequest) at run time
# Purpose   : Read-only Microsoft Graph GET with paging and throttling.
#               Invoke-ToolkitGraphGet    - follows @odata.nextLink; on 429 / 503 waits
#                                           Retry-After (else 2, 4, 8 ... s, max 120 s)
#                                           and retries up to MaxRetries. Returns Ok,
#                                           Status, Error, Items, Pages.
#               Get-ToolkitGraphErrorInfo - HTTP status and Retry-After from an error
#             The caller signs in (Connect-MgGraph -ContextScope Process) and checks
#             the tenant first. This component never sends anything but GET.
# Source    : Windows11-Intune-MDM-Diagnostic 1.0.0, renamed with the Toolkit-
#             prefix. Written there first, moved here so later tools reuse it.
# ============================================================================
Set-StrictMode -Version 2.0

function Get-ToolkitGraphErrorInfo {
    param($ErrorRecord)
    $status = 0; $retry = 0
    try {
        $resp = $ErrorRecord.Exception.Response
        if ($null -ne $resp) {
            $status = [int]$resp.StatusCode
            try { if ($null -ne $resp.Headers.RetryAfter -and $null -ne $resp.Headers.RetryAfter.Delta) { $retry = [int]$resp.Headers.RetryAfter.Delta.TotalSeconds } } catch {}
        }
    } catch {}
    if ($status -eq 0 -and $ErrorRecord.Exception.Message -match '\b(4\d\d|5\d\d)\b') { $status = [int]$Matches[1] }
    return [PSCustomObject]@{ Status = $status; RetryAfter = $retry; Message = $ErrorRecord.Exception.Message }
}

# GET with @odata.nextLink paging and 429 / 503 handling (Retry-After, else
# exponential backoff), as described in the Microsoft Graph throttling guidance.
function Invoke-ToolkitGraphGet {
    param([Parameter(Mandatory = $true)][string]$Uri, [int]$MaxPages = 200, [int]$MaxRetries = 5)
    $items = New-Object System.Collections.Generic.List[object]
    $next = $Uri; $pages = 0
    $res = [ordered]@{ Uri = $Uri; Ok = $true; Status = 200; Error = ''; Items = @(); Pages = 0 }
    while ($next -and $pages -lt $MaxPages) {
        $attempt = 0; $page = $null
        while ($true) {
            try {
                $page = Invoke-MgGraphRequest -Method GET -Uri $next -OutputType PSObject -ErrorAction Stop
                break
            } catch {
                $info = Get-ToolkitGraphErrorInfo -ErrorRecord $_
                if (($info.Status -eq 429 -or $info.Status -eq 503) -and $attempt -lt $MaxRetries) {
                    $wait = $info.RetryAfter
                    if ($wait -le 0) { $wait = [int][Math]::Pow(2, $attempt + 1) }
                    Write-Host ('[INFO] Graph throttled (' + $info.Status + '); waiting ' + $wait + ' s.') -ForegroundColor Gray
                    Start-Sleep -Seconds ([Math]::Min($wait, 120))
                    $attempt++
                    continue
                }
                $res.Ok = $false; $res.Status = $info.Status; $res.Error = $info.Message
                $res.Items = @($items.ToArray()); $res.Pages = $pages
                return [PSCustomObject]$res
            }
        }
        $pages++
        $val = Get-ToolkitSafeProperty $page 'value' $null
        if ($null -ne $val) { foreach ($v in @($val)) { $items.Add($v) } } elseif ($null -ne $page) { $items.Add($page) }
        $next = [string](Get-ToolkitSafeProperty $page '@odata.nextLink' '')
    }
    $res.Items = @($items.ToArray()); $res.Pages = $pages
    return [PSCustomObject]$res
}

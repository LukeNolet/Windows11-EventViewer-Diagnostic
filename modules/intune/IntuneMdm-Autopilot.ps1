# ============================================================================
# Component : IntuneMdm-Autopilot
# Version   : 1.2.1
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Phases H and I: Autopilot, Enrollment Status Page, MDM diagnostic CAB and Company Portal.
#             Embedded unchanged into the launcher by tools/sync-components.mjs.
# ============================================================================
# ===========================================================================
# Phase H - Autopilot, Enrollment Status Page and the MDM diagnostic CAB
# ===========================================================================
function Get-ImdRegistryValuesUnder {
    param($RegistryRows, [string]$Prefix)
    $vals = [ordered]@{}
    foreach ($r in @($RegistryRows)) {
        if ($r.ValueName -and $r.KeyPath.StartsWith($Prefix, [StringComparison]::OrdinalIgnoreCase)) {
            $rel = $r.KeyPath.Substring($Prefix.Length).TrimStart('\')
            $k = $r.ValueName
            if ($rel) { $k = $rel + '\' + $r.ValueName }
            if (-not $vals.Contains($k)) { $vals[$k] = $r.ValueData }
        }
    }
    return $vals
}

function Get-ImdAutopilotState {
    param($RegistryRows, $Enrollments)
    $ap = Get-ImdRegistryValuesUnder -RegistryRows $RegistryRows -Prefix 'HKLM:\SOFTWARE\Microsoft\Provisioning\Diagnostics\AutoPilot'
    $settings = Get-ImdRegistryValuesUnder -RegistryRows $RegistryRows -Prefix 'HKLM:\SOFTWARE\Microsoft\Provisioning\AutopilotSettings'
    $esp = Get-ImdRegistryValuesUnder -RegistryRows $RegistryRows -Prefix 'HKLM:\SOFTWARE\Microsoft\Windows\Autopilot\EnrollmentStatusTracking'
    $pick = { param($n) if ($ap.Contains($n)) { [string]$ap[$n] } else { '' } }
    $firstSync = New-Object System.Collections.Generic.List[object]
    foreach ($e in @($Enrollments)) {
        $fs = Get-ImdRegistryValuesUnder -RegistryRows $RegistryRows -Prefix ($e.KeyPath + '\FirstSync')
        if ($fs.Count -gt 0) { $firstSync.Add([PSCustomObject]@{ EnrollmentId = $e.EnrollmentId; Values = $fs }) }
    }
    # InstallationState / DevicePreparation values documented by Microsoft Learn:
    # 1 NotInstalled, 2 InProgress (DevicePreparation: NotRequired), 3 Completed, 4 Error.
    $appErrors = New-Object System.Collections.Generic.List[string]
    $appInProgress = 0
    $prepError = $false
    foreach ($k in $esp.Keys) {
        if ($k -match '(?i)Apps\\Tracking\\.+\\InstallationState$') {
            if ([string]$esp[$k] -eq '4') { $appErrors.Add(($k -replace '\\InstallationState$', '')) }
            if ([string]$esp[$k] -eq '2') { $appInProgress++ }
        }
        if ($k -match '(?i)DevicePreparation\\') { if ([string]$esp[$k] -eq '4') { $prepError = $true } }
    }
    $expected = @($esp.Keys | Where-Object { $_ -match '(?i)ESPTrackingInfo\\Diagnostics.*\\Expected' })
    $profilePresent = ((& $pick 'CloudAssignedTenantId') -ne '' -or (& $pick 'ZtdRegistrationId') -ne '' -or (& $pick 'DeploymentProfileName') -ne '')
    return [PSCustomObject]@{
        ProfilePresent = $profilePresent; DeploymentProfileName = (& $pick 'DeploymentProfileName')
        CloudAssignedTenantId = (& $pick 'CloudAssignedTenantId'); CloudAssignedTenantDomain = (& $pick 'CloudAssignedTenantDomain')
        CloudAssignedDeviceName = (& $pick 'CloudAssignedDeviceName'); CloudAssignedForcedEnrollment = (& $pick 'CloudAssignedForcedEnrollment')
        ZtdRegistrationId = (& $pick 'ZtdRegistrationId'); CorrelationValues = @($ap.Keys | Where-Object { $_ -match '(?i)Correlation' } | ForEach-Object { $_ + '=' + $ap[$_] })
        AllAutopilotValues = $ap; AutopilotSettings = $settings; EspValues = $esp; FirstSync = @($firstSync.ToArray())
        EspAppErrors = @($appErrors.ToArray()); EspAppsInProgress = $appInProgress; EspDevicePreparationError = $prepError
        EspExpectedEntries = $expected.Count
        Note = 'Autopilot identifiers on this PC are historical evidence until they are matched against the current cloud records (Graph mode).'
    }
}

function Invoke-ImdMdmDiagnosticCab {
    param([Parameter(Mandatory = $true)][string]$OutputDir)
    $cab = Join-Path $OutputDir 'MDMDiagnostics.cab'
    $exe = Join-Path ([Environment]::SystemDirectory) 'MdmDiagnosticsTool.exe'
    $res = [ordered]@{ Path = ''; Created = $false; ExitCode = -1; Note = '' }
    if (-not (Test-Path -LiteralPath $exe)) { $res.Note = 'MdmDiagnosticsTool.exe not found.'; return [PSCustomObject]$res }
    Write-ToolkitActivityStatus -Text 'MdmDiagnosticsTool is collecting the DeviceEnrollment, DeviceProvisioning and Autopilot areas (can take several minutes)'
    $r = Invoke-ToolkitBoundedCommand -FilePath $exe -Arguments @('-area', 'DeviceEnrollment;DeviceProvisioning;Autopilot', '-cab', $cab) -TimeoutSeconds 900
    $res.ExitCode = $r.ExitCode
    if (Test-Path -LiteralPath $cab) { $res.Created = $true; $res.Path = $cab }
    elseif ($r.TimedOut) { $res.Note = 'MdmDiagnosticsTool timed out after 15 minutes.' }
    else { $res.Note = 'MdmDiagnosticsTool did not create the CAB (exit ' + $r.ExitCode + '). ' + $r.ErrorText }
    return [PSCustomObject]$res
}

function Expand-ImdCab {
    param([Parameter(Mandatory = $true)][string]$CabPath, [Parameter(Mandatory = $true)][string]$Destination)
    if (-not (Test-Path -LiteralPath $Destination)) { [void](New-Item -ItemType Directory -Path $Destination -Force) }
    $r = Invoke-ToolkitBoundedCommand -FilePath 'expand.exe' -Arguments @($CabPath, '-f:*', $Destination) -TimeoutSeconds 300
    return ($r.ExitCode -eq 0)
}

# Reads MDMDiagReport.xml and MdmDiagReport_RegistryDump.reg from an expanded
# CAB. The XML layout is not documented, so it is searched for named values
# instead of fixed paths. Everything found is labelled historical.
function Get-ImdCabEvidence {
    param([Parameter(Mandatory = $true)][string]$Folder)
    $ev = [ordered]@{ Folder = $Folder; Files = @(); Identifiers = @(); Note = '' }
    if (-not (Test-Path -LiteralPath $Folder)) { $ev.Note = 'Folder not found.'; return [PSCustomObject]$ev }
    $files = @(Get-ChildItem -LiteralPath $Folder -Recurse -File -ErrorAction SilentlyContinue)
    $ev.Files = @($files | ForEach-Object { $_.Name })
    $ids = New-Object System.Collections.Generic.List[object]
    $seen = @{}
    $namePattern = '(?i)^(EntDMID|EnrollmentId|ZtdRegistrationId|CloudAssignedTenantId|CloudAssignedTenantDomain|DeviceId|AadDeviceId|DMPCertThumbPrint|ProviderID|.*CorrelationId)$'
    foreach ($f in $files) {
        if ($f.Name -match '(?i)^MDMDiagReport\.xml$') {
            try {
                [xml]$x = [System.IO.File]::ReadAllText($f.FullName)
                foreach ($n in $x.SelectNodes('//*')) {
                    if ($ids.Count -ge 300) { break }
                    if ($n.LocalName -match $namePattern -and $n.InnerText -and $n.ChildNodes.Count -le 1) {
                        $key = $n.LocalName + '=' + $n.InnerText
                        if (-not $seen.ContainsKey($key)) { $seen[$key] = $true; $ids.Add([PSCustomObject]@{ Source = $f.Name; Name = $n.LocalName; Value = $n.InnerText.Trim(); Historical = $true }) }
                    }
                    foreach ($a in @($n.Attributes)) {
                        if ($null -ne $a -and $a.Name -match $namePattern -and $a.Value) {
                            $key = $a.Name + '=' + $a.Value
                            if (-not $seen.ContainsKey($key)) { $seen[$key] = $true; $ids.Add([PSCustomObject]@{ Source = $f.Name; Name = $a.Name; Value = $a.Value; Historical = $true }) }
                        }
                    }
                }
            } catch { $ev.Note = 'MDMDiagReport.xml could not be parsed: ' + $_.Exception.Message }
        }
        if ($f.Name -match '(?i)RegistryDump\.reg$') {
            try {
                foreach ($line in [System.IO.File]::ReadAllLines($f.FullName)) {
                    if ($line -match '^"(EntDMID|ZtdRegistrationId|CloudAssignedTenantId|DMPCertThumbPrint)"="([^"]*)"') {
                        $key = $Matches[1] + '=' + $Matches[2]
                        if (-not $seen.ContainsKey($key)) { $seen[$key] = $true; $ids.Add([PSCustomObject]@{ Source = $f.Name; Name = $Matches[1]; Value = $Matches[2]; Historical = $true }) }
                    }
                }
            } catch {}
        }
    }
    $ev.Identifiers = @($ids.ToArray())
    return [PSCustomObject]$ev
}

# ===========================================================================
# Phase I - Company Portal
# ===========================================================================
function Get-ImdCompanyPortalState {
    param([Parameter(Mandatory = $true)]$Context, [string]$IntendedUserSid = '')
    $a = Get-ToolkitAppxPackageState -Name 'Microsoft.CompanyPortal' -AllUsers ([bool]$Context.IsAdmin)
    $cp = [ordered]@{ Installed = $a.Installed; Version = $a.Version; Status = $a.Status; PackageFullName = $a.PackageFullName; Users = @($a.Users); InstalledForIntendedUser = $null
        Provisioned = $a.Provisioned; Dependencies = @($a.Dependencies); Source = $a.Source; Error = $a.Error }
    if ($IntendedUserSid) {
        $match = @($cp.Users | Where-Object { $_.Sid -eq $IntendedUserSid -and $_.State -eq 'Installed' })
        $cp.InstalledForIntendedUser = ($match.Count -gt 0)
    } elseif (-not $Context.IsSystem -and $cp.Installed -and -not $Context.IsAdmin) {
        $cp.InstalledForIntendedUser = $true
    }
    return [PSCustomObject]$cp
}

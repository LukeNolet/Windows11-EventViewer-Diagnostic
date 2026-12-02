# ============================================================================
# Component : IntuneMdm-Entry
# Version   : 1.2.1
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Dependency check (Test-ImdDependencies) and the host entry Invoke-ImdChecks:
#             the read-only audit (inventory, Entra status, device type, collection and
#             analysis) without menus, output files or repairs. Returns the result and
#             never ends the process. Embedded unchanged into the launcher by
#             tools/sync-components.mjs.
# ============================================================================
function Test-ImdDependencies {
    # Shared dependency check (Toolkit-DependencyCheck). Administrator is recommended, not
    # required: without it the checks listed in -AdminOnlyChecks are partial, and the coverage
    # table in every report says which ones. Returns $false when this PC cannot run the tool.
    param([switch]$Graph)
    $args1 = @{
        ToolName         = 'Intune MDM Diagnostic'
        MinimumBuild     = 10240
        Admin            = $(if ($Graph) { 'None' } else { 'Recommended' })
        AdminOnlyChecks  = @('MDM and policy registry keys', 'certificate private keys', 'TPM and BitLocker detail', 'DISM component checks', 'MDM diagnostic CAB', 'Kerberos tickets of the computer account')
        Commands         = @('Get-CimInstance')
        OptionalCommands = @('Get-ScheduledTask', 'Get-WinEvent', 'Get-Service', 'Get-BitLockerVolume', 'Get-Tpm', 'Get-AppxPackage')
        Programs         = @('dsregcmd.exe')
    }
    if ($Graph) { $args1.Modules = @('Microsoft.Graph.Authentication') }
    $dep = Test-ToolkitDependencies @args1
    Write-ToolkitDependencyReport -Result $dep
    return [bool]$dep.Ok
}

function Invoke-ImdChecks {
    # Host entry: the read-only audit. No menus, no output folder, no repairs. Returns
    # Tool, ExitCode, Result (the overall status text) and Run (the full evidence object).
    param(
        [string]$ExpectedTenantId = '',
        [string]$ExpectedUserUPN = '',
        [string]$ExpectedSerialNumber = '',
        [int]$LookbackDays = 14,
        [bool]$SkipNetwork = $false
    )
    $code = 0
    $result = 'Passed'
    $run = $null
    try {
        if (-not (Test-ImdDependencies)) {
            $code = 1
            $result = 'Failed'
        } else {
            $ctx = Get-ToolkitExecutionContext -ExpectedUserUPN $ExpectedUserUPN
            $run = New-ImdRun -Mode 'Audit'
            $run.Context = $ctx
            $script:ImdCoverage = New-ToolkitCoverage
            $run.Coverage = $script:ImdCoverage
            $run.Inventory = Invoke-ImdStep -Name 'System inventory' -Area 'A Inventory' -Requires AdminForFull -Ctx $ctx -PartialNote 'Not elevated: TPM and BitLocker details need Administrator.' -Action { Get-ImdSystemInventory }
            if ($null -eq $run.Inventory) { $run.Inventory = [PSCustomObject]@{ ComputerName = [Environment]::MachineName; SerialNumber = ''; Os = $null; PartOfDomain = $false } }
            $run.Entra = Invoke-ImdStep -Name 'dsregcmd /status' -Area 'B Entra' -Requires UserForFull -Ctx $ctx -PartialNote 'Run as SYSTEM: user sign-in state describes SYSTEM.' -Action { Get-ToolkitDsregStatus -Context $ctx }
            if ($null -eq $run.Entra) { $run.Entra = [PSCustomObject]@{ Ran = $false; ExitCode = -1; RawOutput = @(); Fields = [ordered]@{}; JoinType = 'Unknown'; RunContext = $ctx.ContextKind; UserFieldsValid = $false; Notes = @() } }
            $detection = Get-ToolkitDeviceJoinProfile -Entra $run.Entra -Inventory $run.Inventory
            $run.DeviceType = Select-ImdDeviceType -Requested 'Auto' -JoinType $run.Entra.JoinType -Interactive $false -Detection $detection
            Invoke-ImdCollection -Run $run -SkipNetwork $SkipNetwork -SkipCab $true -CabPath '' -LookbackDays $LookbackDays
            Invoke-ImdAnalysis -Run $run -ExpectedTenantId $ExpectedTenantId -ExpectedSerialNumber $ExpectedSerialNumber
            $run.ExitCode = Get-ImdExitCode -Run $run
            $code = [int]$run.ExitCode
            $result = [string]$run.Overall
        }
    } catch {
        $code = 1
        $result = 'Failed'
        Write-ToolkitError $_ 'Invoke-ImdChecks'
    }
    return [pscustomobject]@{ Tool = 'IntuneMdm'; ExitCode = $code; Result = $result; Run = $run }
}

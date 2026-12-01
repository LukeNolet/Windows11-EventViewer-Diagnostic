# ============================================================================
# Component : Toolkit-BitLockerStatus
# Version   : 1.1.1
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe,
#             Administrator for full detail (Win32_EncryptableVolume)
# Depends on: nothing (read-only; it never suspends or changes BitLocker)
# Purpose   : One shared, read-only BitLocker state for a volume, so every tool
#             gives the same answer before a reboot, firmware, Secure Boot or
#             Sysprep step.
#               Get-ToolkitBitLockerState [-MountPoint C:]
#             Sources, first that answers wins:
#               1. Win32_EncryptableVolume (root\CIMV2\Security\
#                  MicrosoftVolumeEncryption): GetProtectionStatus,
#                  GetConversionStatus, GetKeyProtectors, GetKeyProtectorType,
#                  GetSuspendCount. Needs Administrator.
#               2. Get-BitLockerVolume (BitLocker module, Windows PowerShell 5.1
#                  and PowerShell 7 on editions that include BitLocker).
#             manage-bde text is not parsed: it is translated on non-English
#             Windows, which made earlier copies misread the state.
#
#   Result fields
#     MountPoint, Found, ProtectionOn ($true/$false/$null), Protection
#     (On | Off | Suspended | Unknown), ConversionStatus (FullyDecrypted,
#     FullyEncrypted, EncryptionInProgress, DecryptionInProgress,
#     EncryptionPaused, DecryptionPaused, Unknown), EncryptionPercent,
#     SuspendCount (reboots left before protection resumes, -1 unknown),
#     KeyProtectors (TPM, TpmPin, TpmStartupKey, TpmPinStartupKey,
#     RecoveryPassword, ExternalKey, PublicKey, Passphrase, TpmCertificate,
#     CngProtector), HasRecoveryPassword, HasPreBootPin, RequiresBootInput
#     (1.1.0: $true when a PIN, startup key or passphrase protector means
#     someone must be present at the next boot), Source, Error
# Source    : Merged from Get-BitLockerStatusFromCim / -FromModule (Secure Boot),
#             Get-SystemDriveBitLockerSummary (DiskCheck),
#             Get-FixedVolumeBitLockerState (Audit Mode) and
#             Test-BitLockerPreBootPin (System Repair Toolkit).
#             1.1.1: "Suspended" is reported only for a FULLY encrypted volume.
#             GetProtectionStatus returns PROTECTION OFF for a partially
#             encrypted volume too (encryption still running or paused), so a
#             volume being encrypted was wrongly shown as Suspended.
#             Resolve-ToolkitBitLockerProtection holds the rule (tested offline).
# ============================================================================
Set-StrictMode -Version 2.0

function ConvertTo-ToolkitKeyProtectorName {
    param([int]$Type)
    switch ($Type) {
        1 { return 'TPM' }
        2 { return 'ExternalKey' }
        3 { return 'RecoveryPassword' }
        4 { return 'TpmPin' }
        5 { return 'TpmStartupKey' }
        6 { return 'TpmPinStartupKey' }
        7 { return 'PublicKey' }
        8 { return 'Passphrase' }
        9 { return 'TpmCertificate' }
        10 { return 'CngProtector' }
        default { return 'Unknown' }
    }
}

function Resolve-ToolkitBitLockerProtection {
    # Protection label from the raw values. GetProtectionStatus is OFF for a partially
    # encrypted volume and when the key is in the clear (protectors disabled = suspended),
    # so only a fully encrypted volume with protectors and protection off is Suspended.
    param(
        $ProtectionOn,
        [string]$ConversionStatus = 'Unknown',
        [int]$KeyProtectorCount = 0
    )
    if ($ProtectionOn -eq $true) { return 'On' }
    if ($ProtectionOn -eq $false) {
        if ($ConversionStatus -eq 'FullyEncrypted' -and $KeyProtectorCount -gt 0) { return 'Suspended' }
        return 'Off'
    }
    return 'Unknown'
}

function Get-ToolkitBitLockerState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $false)]
        [ValidatePattern('^[A-Za-z]:$')]
        [string]$MountPoint = $env:SystemDrive
    )
    $r = [ordered]@{
        MountPoint          = $MountPoint.ToUpperInvariant()
        Found               = $false
        ProtectionOn        = $null
        Protection          = 'Unknown'
        ConversionStatus    = 'Unknown'
        EncryptionPercent   = -1
        SuspendCount        = -1
        KeyProtectors       = [string[]]@()
        HasRecoveryPassword = $false
        HasPreBootPin       = $false
        RequiresBootInput   = $false
        Source              = ''
        Error               = ''
    }
    $convNames = @('FullyDecrypted', 'FullyEncrypted', 'EncryptionInProgress', 'DecryptionInProgress', 'EncryptionPaused', 'DecryptionPaused')

    # 1. Win32_EncryptableVolume
    $vol = $null
    try {
        $filter = "DriveLetter='" + $r.MountPoint + "'"
        $vol = @(Get-CimInstance -Namespace 'root\CIMV2\Security\MicrosoftVolumeEncryption' -ClassName Win32_EncryptableVolume -Filter $filter -OperationTimeoutSec 30 -ErrorAction Stop) | Select-Object -First 1
    } catch {
        $r.Error = $_.Exception.Message
    }
    if ($null -ne $vol) {
        $r.Found = $true
        $r.Source = 'Win32_EncryptableVolume'
        try {
            $ps = Invoke-CimMethod -InputObject $vol -MethodName GetProtectionStatus -ErrorAction Stop
            if ($ps.ReturnValue -eq 0) {
                if ([int]$ps.ProtectionStatus -eq 1) { $r.ProtectionOn = $true; $r.Protection = 'On' }
                elseif ([int]$ps.ProtectionStatus -eq 0) { $r.ProtectionOn = $false; $r.Protection = 'Off' }
            }
        } catch {}
        try {
            $cs = Invoke-CimMethod -InputObject $vol -MethodName GetConversionStatus -ErrorAction Stop
            if ($cs.ReturnValue -eq 0) {
                $c = [int]$cs.ConversionStatus
                if ($c -ge 0 -and $c -lt $convNames.Count) { $r.ConversionStatus = $convNames[$c] }
                $r.EncryptionPercent = [int]$cs.EncryptionPercentage
            }
        } catch {}
        try {
            $sc = Invoke-CimMethod -InputObject $vol -MethodName GetSuspendCount -ErrorAction Stop
            if ($sc.ReturnValue -eq 0) { $r.SuspendCount = [int]$sc.SuspendCount }
        } catch {}
        try {
            $kp = Invoke-CimMethod -InputObject $vol -MethodName GetKeyProtectors -ErrorAction Stop
            $names = New-Object System.Collections.Generic.List[string]
            if ($kp.ReturnValue -eq 0) {
                foreach ($id in @($kp.VolumeKeyProtectorID)) {
                    if ([string]::IsNullOrEmpty([string]$id)) { continue }
                    try {
                        $kt = Invoke-CimMethod -InputObject $vol -MethodName GetKeyProtectorType -Arguments @{ VolumeKeyProtectorID = [string]$id } -ErrorAction Stop
                        if ($kt.ReturnValue -eq 0) { $names.Add((ConvertTo-ToolkitKeyProtectorName -Type ([int]$kt.KeyProtectorType))) }
                    } catch {}
                }
            }
            $r.KeyProtectors = [string[]]$names.ToArray()
        } catch {}
    } else {
        # 2. BitLocker module
        try {
            if (Get-Command -Name Get-BitLockerVolume -ErrorAction SilentlyContinue) {
                $bv = Get-BitLockerVolume -MountPoint $r.MountPoint -ErrorAction Stop
                if ($null -ne $bv) {
                    $r.Found = $true
                    $r.Source = 'Get-BitLockerVolume'
                    $r.Error = ''
                    $prot = [string]$bv.ProtectionStatus
                    if ($prot -eq 'On') { $r.ProtectionOn = $true; $r.Protection = 'On' }
                    elseif ($prot -eq 'Off') { $r.ProtectionOn = $false; $r.Protection = 'Off' }
                    $vs = [string]$bv.VolumeStatus
                    if ($convNames -contains $vs) { $r.ConversionStatus = $vs }
                    try { $r.EncryptionPercent = [int]$bv.EncryptionPercentage } catch {}
                    $names = New-Object System.Collections.Generic.List[string]
                    foreach ($k in @($bv.KeyProtector)) {
                        if ($null -eq $k) { continue }
                        switch ([string]$k.KeyProtectorType) {
                            'Tpm'                      { $names.Add('TPM') }
                            'TpmPin'                   { $names.Add('TpmPin') }
                            'TpmStartupKey'            { $names.Add('TpmStartupKey') }
                            'TpmPinStartupKey'         { $names.Add('TpmPinStartupKey') }
                            'RecoveryPassword'         { $names.Add('RecoveryPassword') }
                            'NumericalPassword'        { $names.Add('RecoveryPassword') }
                            'ExternalKey'              { $names.Add('ExternalKey') }
                            'Password'                 { $names.Add('Passphrase') }
                            'TpmNetworkKey'            { $names.Add('TpmCertificate') }
                            'AdAccountOrGroup'         { $names.Add('CngProtector') }
                            default                    { $names.Add([string]$k.KeyProtectorType) }
                        }
                    }
                    $r.KeyProtectors = [string[]]$names.ToArray()
                }
            }
        } catch {
            if ([string]::IsNullOrEmpty($r.Error)) { $r.Error = $_.Exception.Message }
        }
    }

    $r.HasRecoveryPassword = (@($r.KeyProtectors) -contains 'RecoveryPassword')
    $r.HasPreBootPin = ((@($r.KeyProtectors) -contains 'TpmPin') -or (@($r.KeyProtectors) -contains 'TpmPinStartupKey'))
    foreach ($kpName in @('TpmPin', 'TpmStartupKey', 'TpmPinStartupKey', 'ExternalKey', 'Passphrase')) {
        if (@($r.KeyProtectors) -contains $kpName) { $r.RequiresBootInput = $true }
    }
    $r.Protection = Resolve-ToolkitBitLockerProtection -ProtectionOn $r.ProtectionOn -ConversionStatus $r.ConversionStatus -KeyProtectorCount (@($r.KeyProtectors).Count)
    return [PSCustomObject]$r
}

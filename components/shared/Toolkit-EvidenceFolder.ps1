# ============================================================================
# Component : Toolkit-EvidenceFolder
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: nothing
# Purpose   : Protect and package a folder of diagnostic evidence.
#               Set-ToolkitAdminOnlyAcl    - Administrators and SYSTEM full control,
#                                            inheritance off, owner Administrators.
#                                            Changes ONLY the ACL of the folder given
#                                            (the tool's own output folder).
#               New-ToolkitZipFromFolder   - ZIP a folder (System.IO.Compression),
#                                            $true / $false
#             Use for reports that hold tenant, device or user identifiers.
# Source    : Windows11-Intune-MDM-Diagnostic 1.0.0, renamed with the Toolkit-
#             prefix. Written there first, moved here so later tools reuse it.
# ============================================================================
Set-StrictMode -Version 2.0

# Administrators and SYSTEM only, inheritance off. Applied to the output root,
# so every run folder and ZIP below it inherits the same restriction.
function Set-ToolkitAdminOnlyAcl {
    param([Parameter(Mandatory = $true)][string]$Path)
    try {
        $acl = New-Object System.Security.AccessControl.DirectorySecurity
        $acl.SetAccessRuleProtection($true, $false)
        $inherit = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
        $prop = [System.Security.AccessControl.PropagationFlags]::None
        foreach ($sid in @('S-1-5-32-544', 'S-1-5-18')) {
            $id = New-Object System.Security.Principal.SecurityIdentifier($sid)
            $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($id, 'FullControl', $inherit, $prop, 'Allow')))
        }
        $acl.SetOwner((New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-544')))
        Set-Acl -LiteralPath $Path -AclObject $acl -ErrorAction Stop
        return $true
    } catch {
        Write-Host ('[WARN] Could not restrict permissions on ' + $Path + ': ' + $_.Exception.Message) -ForegroundColor Yellow
        return $false
    }
}

function New-ToolkitZipFromFolder {
    param([Parameter(Mandatory = $true)][string]$SourceDir, [Parameter(Mandatory = $true)][string]$ZipPath)
    try {
        Add-Type -AssemblyName System.IO.Compression -ErrorAction SilentlyContinue
        Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force }
        [System.IO.Compression.ZipFile]::CreateFromDirectory($SourceDir, $ZipPath, [System.IO.Compression.CompressionLevel]::Optimal, $false)
        return $true
    } catch {
        Write-Host ('[WARN] ZIP not created: ' + $_.Exception.Message) -ForegroundColor Yellow
        return $false
    }
}

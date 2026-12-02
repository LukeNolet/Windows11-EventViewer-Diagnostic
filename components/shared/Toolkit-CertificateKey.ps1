# ============================================================================
# Component : Toolkit-CertificateKey
# Version   : 1.0.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7.x, Set-StrictMode 2.0 safe
# Depends on: nothing
# Purpose   : Can this session use a certificate's private key?
#               Test-ToolkitPrivateKeyAccess - opens the RSA or ECDSA key and signs a
#                   fixed hash. Returns Accessible, Provider, Algorithm, Detail.
#                   Nothing is exported, written or changed; a key that exists but
#                   cannot be used in this context (permissions, TPM, provider) is
#                   reported as not accessible with the reason.
# Source    : Windows11-Intune-MDM-Diagnostic 1.0.0, renamed with the Toolkit-
#             prefix. Written there first, moved here so later tools reuse it.
# ============================================================================
Set-StrictMode -Version 2.0

# ===========================================================================
# Phase C - Intune and device certificates
# ===========================================================================
function Test-ToolkitPrivateKeyAccess {
    param([Parameter(Mandatory = $true)][System.Security.Cryptography.X509Certificates.X509Certificate2]$Certificate)
    $res = [ordered]@{ Accessible = $null; Provider = ''; Algorithm = ''; Detail = '' }
    if (-not $Certificate.HasPrivateKey) { $res.Accessible = $false; $res.Detail = 'Certificate has no associated private key.'; return [PSCustomObject]$res }
    $key = $null
    try {
        $key = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey($Certificate)
        if ($null -ne $key) { $res.Algorithm = 'RSA' }
        if ($null -eq $key) {
            $key = [System.Security.Cryptography.X509Certificates.ECDsaCertificateExtensions]::GetECDsaPrivateKey($Certificate)
            if ($null -ne $key) { $res.Algorithm = 'ECDSA' }
        }
        if ($null -eq $key) { $res.Accessible = $false; $res.Detail = 'HasPrivateKey is true but no RSA or ECDSA key handle could be opened.'; return [PSCustomObject]$res }
        try {
            if ($key -is [System.Security.Cryptography.RSACng]) { $res.Provider = [string]$key.Key.Provider.Provider }
            elseif ($key -is [System.Security.Cryptography.ECDsaCng]) { $res.Provider = [string]$key.Key.Provider.Provider }
            elseif ($key -is [System.Security.Cryptography.RSACryptoServiceProvider]) { $res.Provider = [string]$key.CspKeyContainerInfo.ProviderName }
        } catch {}
        # Sign a fixed hash with the key. Nothing is exported or written; this
        # only proves this execution context can use the key.
        $hash = [System.Security.Cryptography.SHA256]::Create().ComputeHash([System.Text.Encoding]::ASCII.GetBytes('imd-key-access-test'))
        if ($res.Algorithm -eq 'RSA') {
            [void]$key.SignHash($hash, [System.Security.Cryptography.HashAlgorithmName]::SHA256, [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
        } else {
            [void]$key.SignHash($hash)
        }
        $res.Accessible = $true
        $res.Detail = 'Key handle opened and a test signature succeeded in this context.'
    } catch {
        $res.Accessible = $false
        $res.Detail = 'Key not usable in this context: ' + $_.Exception.Message
    } finally {
        if ($null -ne $key) { try { $key.Dispose() } catch {} }
    }
    return [PSCustomObject]$res
}

#requires -Version 7.4
<#
Creates a public Apple Distribution CSR on Windows without a Mac.
Private material stays in LOCALAPPDATA, outside the project/OneDrive.
The encrypted PKCS#8 key uses a random password protected with Windows DPAPI
(CurrentUser, no additional entropy). Keep this Windows profile until the
certificate has been exported into a separately protected signing backup.
No certificate is requested from Apple and nothing is uploaded by this script.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[A-Z0-9]{10}$')][string]$TeamId,
    [Parameter(Mandatory)][ValidatePattern('^[^,=\s]+@[^,=\s]+$')][string]$Email
)
$ErrorActionPreference = 'Stop'
if (-not $IsWindows) { throw 'This helper requires Windows and PowerShell 7.4+.' }
$projectDirectory = Split-Path -Parent $PSScriptRoot
$signingDirectory = Join-Path $env:LOCALAPPDATA "NexoBluth/signing/$TeamId"
$publicRequest = Join-Path $projectDirectory 'artifacts/NexoBluth-Apple-Distribution.certSigningRequest'
if ((Test-Path -LiteralPath $signingDirectory) -or (Test-Path -LiteralPath $publicRequest)) {
    throw 'Signing material or CSR already exists. Reuse it; do not replace the matching private key.'
}

$referenceAssemblies = @((Get-ChildItem -LiteralPath (Join-Path $PSHOME 'ref') -Filter '*.dll').FullName)
$referenceAssemblies += [System.Security.Cryptography.ProtectedData].Assembly.Location
Add-Type -ReferencedAssemblies $referenceAssemblies -TypeDefinition @'
using System;
using System.IO;
using System.Text;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;

public static class NexoAppleCsr {
    private static void WriteNew(string path, byte[] contents) {
        using (var file = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None)) {
            file.Write(contents, 0, contents.Length);
            file.Flush(true);
        }
    }

    public static string Create(string directory, string publicRequest, string email) {
        using var rsa = RSA.Create(2048);
        var passwordBytes = RandomNumberGenerator.GetBytes(48);
        var password = Convert.ToBase64String(passwordBytes).ToCharArray();
        CryptographicOperations.ZeroMemory(passwordBytes);
        try {
            var subject = new X500DistinguishedName("CN=NexoBluth Apple Distribution, E=" + email);
            var request = new CertificateRequest(subject, rsa, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
            var csr = request.CreateSigningRequestPem() + "\n";
            var encryptedKey = rsa.ExportEncryptedPkcs8PrivateKeyPem(password,
                new PbeParameters(PbeEncryptionAlgorithm.Aes256Cbc, HashAlgorithmName.SHA256, 600000)) + "\n";
            byte[] passwordUtf8 = Encoding.UTF8.GetBytes(password);
            byte[] protectedPassword;
            try {
                protectedPassword = ProtectedData.Protect(passwordUtf8, null, DataProtectionScope.CurrentUser);
            } finally {
                CryptographicOperations.ZeroMemory(passwordUtf8);
            }

            Directory.CreateDirectory(directory);
            WriteNew(Path.Combine(directory, "distribution-password.dpapi"), protectedPassword);
            WriteNew(Path.Combine(directory, "distribution-private.encrypted.pem"), Encoding.ASCII.GetBytes(encryptedKey));
            WriteNew(Path.Combine(directory, "distribution.certSigningRequest"), Encoding.ASCII.GetBytes(csr));

            // Verify the persisted DPAPI password and encrypted key, not only in-memory originals.
            var restoredPassword = ProtectedData.Unprotect(
                File.ReadAllBytes(Path.Combine(directory, "distribution-password.dpapi")), null, DataProtectionScope.CurrentUser);
            var restoredChars = Encoding.UTF8.GetChars(restoredPassword);
            CryptographicOperations.ZeroMemory(restoredPassword);
            try {
                using var restoredRsa = RSA.Create();
                restoredRsa.ImportFromEncryptedPem(File.ReadAllText(Path.Combine(directory, "distribution-private.encrypted.pem")), restoredChars);
                if (!CryptographicOperations.FixedTimeEquals(rsa.ExportSubjectPublicKeyInfo(), restoredRsa.ExportSubjectPublicKeyInfo()))
                    throw new CryptographicException("Stored private key does not match the CSR key.");
            } finally {
                Array.Clear(restoredChars, 0, restoredChars.Length);
            }
            Directory.CreateDirectory(Path.GetDirectoryName(publicRequest));
            WriteNew(publicRequest, Encoding.ASCII.GetBytes(csr));
            return Convert.ToHexString(SHA256.HashData(rsa.ExportSubjectPublicKeyInfo()));
        } finally {
            Array.Clear(password, 0, password.Length);
        }
    }
}
'@

$publicKeySha256 = [NexoAppleCsr]::Create($signingDirectory, $publicRequest, $Email)
[ordered]@{
    teamId = $TeamId
    createdUtc = [DateTime]::UtcNow.ToString('O')
    csrPath = $publicRequest
    privateDirectory = $signingDirectory
    algorithm = 'RSA-2048 / SHA-256'
    encryption = 'PKCS#8 AES-256-CBC / PBKDF2-HMAC-SHA256 / 600000 iterations'
    passwordProtection = 'Windows DPAPI CurrentUser; additional entropy: none'
    publicKeySha256 = $publicKeySha256
    restoredPrivateKeyMatches = $true
} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $signingDirectory 'metadata.json') -Encoding utf8
Write-Output "Public CSR ready: $publicRequest"
Write-Output "Encrypted private key retained locally: $signingDirectory"
Write-Output "Public key SHA-256: $publicKeySha256"
Write-Output 'Saved key/password round trip: OK'

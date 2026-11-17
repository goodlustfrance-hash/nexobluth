#requires -Version 7.5
# Assemble an encrypted P12 and DPAPI-protected GitHub secrets on Windows.
# This script does not upload anything and never prints a password/private key.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[A-Z0-9]{10}$')][string]$TeamId,
    [Parameter(Mandatory)][string]$CertificatePath,
    [Parameter(Mandatory)][string]$ProfilePath
)
$ErrorActionPreference = 'Stop'
if (-not $IsWindows) { throw 'Windows and PowerShell 7.5+ are required.' }
$directory = Join-Path $env:LOCALAPPDATA "NexoBluth/signing/$TeamId"
$references = @((Get-ChildItem -LiteralPath (Join-Path $PSHOME 'ref') -Filter '*.dll').FullName)
$references += [System.Security.Cryptography.ProtectedData].Assembly.Location
Add-Type -ReferencedAssemblies $references -TypeDefinition @'
using System;
using System.IO;
using System.Text;
using System.Text.Json;
using System.Collections.Generic;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;

public static class NexoAppleSigning {
    private static void SaveNew(string path, byte[] data) {
        using var stream = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None);
        stream.Write(data, 0, data.Length);
        stream.Flush(true);
    }
    public static void Prepare(string directory, string certificatePath, string profilePath, string teamId) {
        string p12Path = Path.Combine(directory, "distribution.p12");
        string secretsPath = Path.Combine(directory, "ci-secrets.dpapi");
        if (File.Exists(p12Path) || File.Exists(secretsPath))
            throw new IOException("Signing export exists. Reuse it, do not overwrite it.");
        using var certificate = X509CertificateLoader.LoadCertificateFromFile(certificatePath);
        if (!certificate.Subject.Contains("OU=" + teamId) || certificate.NotAfter.ToUniversalTime() <= DateTime.UtcNow)
            throw new CryptographicException("Unexpected team or expired certificate.");
        var rawPassword = ProtectedData.Unprotect(File.ReadAllBytes(Path.Combine(directory, "distribution-password.dpapi")), null, DataProtectionScope.CurrentUser);
        var passwordChars = Encoding.UTF8.GetChars(rawPassword);
        CryptographicOperations.ZeroMemory(rawPassword);
        try {
            using var key = RSA.Create();
            key.ImportFromEncryptedPem(File.ReadAllText(Path.Combine(directory, "distribution-private.encrypted.pem")), passwordChars);
            using var identity = certificate.CopyWithPrivateKey(key); // Also verifies the public key matches.
            var exportPassword = Convert.ToBase64String(RandomNumberGenerator.GetBytes(48));
            // PKCS#12 compatibility export, encrypted with a high-entropy password.
            var p12 = identity.Export(X509ContentType.Pkcs12, exportPassword);
            using (var restored = X509CertificateLoader.LoadPkcs12(p12, exportPassword, X509KeyStorageFlags.EphemeralKeySet)) {
                using var restoredKey = restored.GetRSAPrivateKey();
                using var publicKey = certificate.GetRSAPublicKey();
                var challenge = RandomNumberGenerator.GetBytes(32);
                var signature = restoredKey.SignData(challenge, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
                if (!publicKey.VerifyData(challenge, signature, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1))
                    throw new CryptographicException("P12 signing round trip failed.");
            }
            var profile = File.ReadAllBytes(profilePath);
            var secrets = new Dictionary<string,string> {
                ["NEXO_IOS_CERTIFICATE_BASE64"] = Convert.ToBase64String(p12),
                ["NEXO_IOS_CERTIFICATE_PASSWORD"] = exportPassword,
                ["NEXO_IOS_PROFILE_BASE64"] = Convert.ToBase64String(profile)
            };
            var json = JsonSerializer.SerializeToUtf8Bytes(secrets);
            try {
                var protectedSecrets = ProtectedData.Protect(json, null, DataProtectionScope.CurrentUser);
                SaveNew(secretsPath, protectedSecrets);
            } finally { CryptographicOperations.ZeroMemory(json); }
            SaveNew(p12Path, p12);
            SaveNew(Path.Combine(directory, "distribution.cer"), certificate.RawData);
            SaveNew(Path.Combine(directory, "NexoBluth_App_Store.mobileprovision"), profile);
        } finally { Array.Clear(passwordChars, 0, passwordChars.Length); }
    }
}
'@
[NexoAppleSigning]::Prepare($directory, (Resolve-Path -LiteralPath $CertificatePath).Path, (Resolve-Path -LiteralPath $ProfilePath).Path, $TeamId)
Write-Output "Encrypted P12 and DPAPI-protected CI secrets prepared: $directory"
Write-Output 'Certificate/private-key match and exported P12 signing check: OK'

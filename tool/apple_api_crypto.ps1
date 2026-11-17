#requires -Version 7.5
# Windows-only helpers. Private key material and JWTs are never logged.
if (-not $IsWindows) { throw 'Windows and PowerShell 7.5+ are required.' }
if (-not ('NexoAppleApiKey' -as [type])) {
    $references = @((Get-ChildItem -LiteralPath (Join-Path $PSHOME 'ref') -Filter '*.dll').FullName)
    $references += [System.Security.Cryptography.ProtectedData].Assembly.Location
    Add-Type -ReferencedAssemblies $references -TypeDefinition @'
using System;
using System.IO;
using System.Text;
using System.Text.Json;
using System.Security.Cryptography;
public static class NexoAppleApiKey {
    static string B64(byte[] b) => Convert.ToBase64String(b).TrimEnd('=').Replace('+','-').Replace('/','_');
    static ECDsa Import(byte[] pem) {
        var chars = Encoding.UTF8.GetChars(pem);
        var key = ECDsa.Create();
        try {
            key.ImportFromPem(chars);
            if (key.KeySize != 256 || key.ExportParameters(false).Curve.Oid.Value != "1.2.840.10045.3.1.7")
                throw new CryptographicException("Expected an Apple P-256 private key.");
            return key;
        } catch { key.Dispose(); throw; }
        finally { Array.Clear(chars); }
    }
    public static void Protect(string source, string destination) {
        var plain = File.ReadAllBytes(source);
        try {
            using var key = Import(plain);
            var protectedBytes = ProtectedData.Protect(plain, null, DataProtectionScope.CurrentUser);
            var restored = ProtectedData.Unprotect(protectedBytes, null, DataProtectionScope.CurrentUser);
            try {
                if (!CryptographicOperations.FixedTimeEquals(plain, restored))
                    throw new CryptographicException("Protected key round trip failed.");
            } finally { CryptographicOperations.ZeroMemory(restored); }
            using var file = new FileStream(destination, FileMode.CreateNew, FileAccess.Write, FileShare.None);
            file.Write(protectedBytes);
            file.Flush(true);
        } finally { CryptographicOperations.ZeroMemory(plain); }
    }
    public static string Token(string protectedPath, string keyId, string issuerId) {
        var pem = ProtectedData.Unprotect(File.ReadAllBytes(protectedPath), null, DataProtectionScope.CurrentUser);
        try {
            using var key = Import(pem);
            long now = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
            var header = B64(JsonSerializer.SerializeToUtf8Bytes(new { alg="ES256", kid=keyId, typ="JWT" }));
            var payload = B64(JsonSerializer.SerializeToUtf8Bytes(new { iss=issuerId, iat=now-10, exp=now+600, aud="appstoreconnect-v1" }));
            var data = Encoding.ASCII.GetBytes(header + "." + payload);
            var signature = key.SignData(data, HashAlgorithmName.SHA256, DSASignatureFormat.IeeeP1363FixedFieldConcatenation);
            if (!key.VerifyData(data, signature, HashAlgorithmName.SHA256, DSASignatureFormat.IeeeP1363FixedFieldConcatenation))
                throw new CryptographicException("JWT signing verification failed.");
            return header + "." + payload + "." + B64(signature);
        } finally { CryptographicOperations.ZeroMemory(pem); }
    }
}
'@
}

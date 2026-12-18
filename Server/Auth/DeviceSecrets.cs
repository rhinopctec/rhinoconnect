using System.Security.Cryptography;
using System.Text;

namespace Remotely.Server.Auth;

/// <summary>
/// Device secrets are 256 random bits, so a plain SHA-256 hash is enough to store them safely.
/// </summary>
public static class DeviceSecrets
{
    private const int SecretLength = 64;

    public static string Hash(string secret) =>
        Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(secret)));

    public static bool IsWellFormed(string? secret) =>
        secret is { Length: SecretLength } && secret.All(char.IsAsciiHexDigit);

    public static bool Verify(string secret, string savedHash) =>
        CryptographicOperations.FixedTimeEquals(
            Encoding.ASCII.GetBytes(Hash(secret)),
            Encoding.ASCII.GetBytes(savedHash));
}

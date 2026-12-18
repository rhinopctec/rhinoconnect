namespace Remotely.Server.Options;

public class ApplicationOptions
{
    public const string SectionKey = "ApplicationOptions";
    public string DbProvider { get; set; } = "SQLite";
    public string? DockerGatewayIp { get; set; }

    /// <summary>
    /// Comma-separated IP addresses of reverse proxies whose forwarded headers are trusted.
    /// </summary>
    public string? TrustedProxies { get; set; }
}

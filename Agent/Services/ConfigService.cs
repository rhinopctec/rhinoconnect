using Remotely.Shared;
using Microsoft.Extensions.Logging;
using Remotely.Shared.Models;
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.Versioning;
using System.Security.AccessControl;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Text.Json;

namespace Remotely.Agent.Services;

public interface IConfigService
{
    ConnectionInfo GetConnectionInfo();
    void SaveConnectionInfo(ConnectionInfo connectionInfo);
}

public class ConfigService : IConfigService
{
    private static readonly object _fileLock = new();
    private readonly string _debugGuid = "f2b0a595-5ea8-471b-975f-12e70e0f3497";
    private readonly ILogger<ConfigService> _logger;
    private ConnectionInfo? _connectionInfo;

    // Used only when connection info comes from the command line or a debugger.
    private readonly string _ephemeralSecret = CreateSecret();

    public ConfigService(ILogger<ConfigService> logger)
    {
        _logger = logger;
    }

    private Dictionary<string, string>? _commandLineArgs;

    private Dictionary<string, string> CommandLineArgs
    {
        get
        {
            if (_commandLineArgs is null)
            {
                _commandLineArgs = new Dictionary<string, string>();
                var args = Environment.GetCommandLineArgs();

                for (var i = 1; i < args.Length; i += 2)
                {
                    var key = args[i];
                    if (key != null)
                    {
                        key = key.Trim().Replace("-", "").ToLower();
                        var value = args[i + 1];
                        if (value != null)
                        {
                            _commandLineArgs[key] = args[i + 1].Trim();
                        }
                    }

                }
            }
            return _commandLineArgs;
        }
    }

    public ConnectionInfo GetConnectionInfo()
    {
        try
        { // For debugging purposes (i.e. launch of a bunch of instances).
            if (CommandLineArgs.TryGetValue("organization", out var orgID) &&
                CommandLineArgs.TryGetValue("host", out var hostName) &&
                CommandLineArgs.TryGetValue("device", out var deviceID))
            {
                return new ConnectionInfo()
                {
                    DeviceID = deviceID,
                    Host = hostName,
                    OrganizationID = orgID,
                    DeviceSecret = CommandLineArgs.GetValueOrDefault("secret", _ephemeralSecret)
                };
            }

            if (Environment.UserInteractive && Debugger.IsAttached)
            {
                return new ConnectionInfo()
                {
                    DeviceID = _debugGuid,
                    Host = "http://localhost:5000",
                    OrganizationID = AppConstants.DebugOrgId,
                    // Fixed, so the debug device can reconnect between runs.
                    DeviceSecret = new string('0', 64)
                };
            }


            if (_connectionInfo == null)
            {
                lock (_fileLock)
                {
                    if (!File.Exists("ConnectionInfo.json"))
                    {
                        _logger.LogError("No connection info available.  Please create ConnectionInfo.json file with appropriate values.");
                        throw new InvalidOperationException("Config file does not exist.");
                    }
                    _connectionInfo = JsonSerializer.Deserialize<ConnectionInfo>(File.ReadAllText("ConnectionInfo.json"));
                    if (_connectionInfo is not null)
                    {
                        if (string.IsNullOrWhiteSpace(_connectionInfo.DeviceSecret))
                        {
                            _connectionInfo.DeviceSecret = CreateSecret();
                        }
                        // Saving also restricts who can read the file, which the installer doesn't do.
                        WriteConnectionInfo(_connectionInfo);
                    }
                }
            }
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to retrieve connection info.");
        }

        if (_connectionInfo is null)
        {
            throw new InvalidOperationException("Unable to load config data.");
        }

        return _connectionInfo;
    }


    public void SaveConnectionInfo(ConnectionInfo connectionInfo)
    {
        lock (_fileLock)
        {
            _connectionInfo = connectionInfo;
            WriteConnectionInfo(connectionInfo);
        }
    }

    private static string CreateSecret() => Convert.ToHexString(RandomNumberGenerator.GetBytes(32));

    [SupportedOSPlatform("windows")]
    private static void RestrictToAdministrators(string path)
    {
        var security = new FileSecurity();
        security.SetAccessRuleProtection(isProtected: true, preserveInheritance: false);

        var allowed = new List<SecurityIdentifier>
        {
            new(WellKnownSidType.LocalSystemSid, null),
            new(WellKnownSidType.BuiltinAdministratorsSid, null)
        };
        using var identity = WindowsIdentity.GetCurrent();
        if (identity.User is { } currentUser)
        {
            allowed.Add(currentUser);
        }

        foreach (var sid in allowed)
        {
            security.AddAccessRule(new FileSystemAccessRule(sid, FileSystemRights.FullControl, AccessControlType.Allow));
        }
        new FileInfo(path).SetAccessControl(security);
    }

    private static void WriteConnectionInfo(ConnectionInfo connectionInfo)
    {
        // Write to a separate file first, so a crash can't leave the device without its identity.
        const string tempPath = "ConnectionInfo.json.tmp";
        File.WriteAllText(tempPath, string.Empty);
        if (OperatingSystem.IsWindows())
        {
            RestrictToAdministrators(tempPath);
        }
        else
        {
            File.SetUnixFileMode(tempPath, UnixFileMode.UserRead | UnixFileMode.UserWrite);
        }
        File.WriteAllText(tempPath, JsonSerializer.Serialize(connectionInfo));
        File.Move(tempPath, "ConnectionInfo.json", overwrite: true);
    }
}

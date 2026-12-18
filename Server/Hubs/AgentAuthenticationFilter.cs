using Microsoft.AspNetCore.SignalR;

namespace Remotely.Server.Hubs;

/// <summary>
/// Blocks every agent hub method until the connection has proven its device identity.
/// </summary>
public class AgentAuthenticationFilter(ILogger<AgentAuthenticationFilter> _logger) : IHubFilter
{
    public async ValueTask<object?> InvokeMethodAsync(
        HubInvocationContext invocationContext,
        Func<HubInvocationContext, ValueTask<object?>> next)
    {
        if (invocationContext.HubMethodName != nameof(AgentHub.DeviceCameOnline) &&
            !AgentHub.IsAuthenticated(invocationContext.Context))
        {
            _logger.LogWarning(
                "Blocked call to {method} from an unauthenticated agent connection.",
                invocationContext.HubMethodName);
            throw new HubException("Device is not authenticated.");
        }

        return await next(invocationContext);
    }
}

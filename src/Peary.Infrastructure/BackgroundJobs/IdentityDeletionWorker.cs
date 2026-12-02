using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Peary.Application.Users;

namespace Peary.Infrastructure.BackgroundJobs;

/// <summary>
/// Deletes the Entra users of deleted accounts (ADR 0007) at startup and every five minutes, so an account is gone
/// from Entra within minutes, and a failure is tried again soon.
/// </summary>
internal sealed class IdentityDeletionWorker(
    IServiceScopeFactory scopes,
    ILogger<IdentityDeletionWorker> logger) : BackgroundService
{
    private static readonly TimeSpan Interval = TimeSpan.FromMinutes(5);

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        await RunOnceAsync(stoppingToken);

        using var timer = new PeriodicTimer(Interval);
        try
        {
            while (await timer.WaitForNextTickAsync(stoppingToken))
            {
                await RunOnceAsync(stoppingToken);
            }
        }
        catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
        {
        }
    }

    private async Task RunOnceAsync(CancellationToken cancellationToken)
    {
        try
        {
            await using var scope = scopes.CreateAsyncScope();
            var handler = scope.ServiceProvider.GetRequiredService<ProcessIdentityDeletionsHandler>();
            var deleted = await handler.HandleAsync(cancellationToken);
            if (deleted > 0)
            {
                logger.LogInformation("Deleted {Count} Entra users of deleted accounts.", deleted);
            }
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
        {
        }
        catch (Exception exception)
        {
            logger.LogWarning("Deleting the Entra users of deleted accounts failed: {ErrorType}.", exception.GetType().Name);
        }
    }
}

using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Peary.Application.Attachments;

namespace Peary.Infrastructure.BackgroundJobs;

/// <summary>
/// Removes orphan blobs (no matching row in SQL, older than one hour) at startup and once a day (ADR 0006).
/// </summary>
internal sealed class OrphanBlobSweeper(
    IServiceScopeFactory scopes,
    ILogger<OrphanBlobSweeper> logger) : BackgroundService
{
    private static readonly TimeSpan Interval = TimeSpan.FromDays(1);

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
            var handler = scope.ServiceProvider.GetRequiredService<SweepOrphanBlobsHandler>();
            var deleted = await handler.HandleAsync(cancellationToken);
            if (deleted > 0)
            {
                logger.LogInformation("Removed {Count} orphan attachment blobs.", deleted);
            }
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
        {
        }
        catch (Exception exception)
        {
            logger.LogWarning(
                "Orphan blob sweep failed: {ErrorType}.",
                exception.GetType().Name);
        }
    }
}

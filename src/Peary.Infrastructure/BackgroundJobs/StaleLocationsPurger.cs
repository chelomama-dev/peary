using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Peary.Application.Locations;

namespace Peary.Infrastructure.BackgroundJobs;

/// <summary>
/// Runs <see cref="PurgeStaleLocationsHandler"/> when the API starts and then every <see cref="Interval"/>: positions
/// not updated for a day are deleted (ADR 0011). Deleting the same rows twice is harmless.
/// </summary>
public sealed partial class StaleLocationsPurger(
    IServiceScopeFactory scopes, TimeProvider time, ILogger<StaleLocationsPurger> logger) : BackgroundService
{
    // Hourly, so a position is gone at most an hour after its 24 hours, as docs/api.md and /privacidad promise
    public static readonly TimeSpan Interval = TimeSpan.FromHours(1);

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        using var timer = new PeriodicTimer(Interval, time);
        do
        {
            await PurgeOnceAsync(stoppingToken);
        }
        while (await timer.WaitForNextTickAsync(stoppingToken));
    }

    private async Task PurgeOnceAsync(CancellationToken stoppingToken)
    {
        try
        {
            await using var scope = scopes.CreateAsyncScope();
            var deleted = await scope.ServiceProvider.GetRequiredService<PurgeStaleLocationsHandler>()
                .HandleAsync(time.GetUtcNow().UtcDateTime, stoppingToken);
            LogPurged(deleted);
        }
        catch (Exception exception) when (exception is not OperationCanceledException)
        {
            // Try again on the next tick instead of stopping the API
            LogFailed(exception);
        }
    }

    [LoggerMessage(LogLevel.Information, "Deleted {Count} positions not updated for a day.")]
    private partial void LogPurged(int count);

    [LoggerMessage(LogLevel.Error, "Deleting old positions failed; trying again on the next run.")]
    private partial void LogFailed(Exception exception);
}

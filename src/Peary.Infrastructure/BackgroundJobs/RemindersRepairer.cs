using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Peary.Application.Reminders;

namespace Peary.Infrastructure.BackgroundJobs;

/// <summary>
/// Runs <see cref="RepairRemindersHandler"/> when the API starts and then every <see cref="Interval"/>; and soon after a
/// reminder couldn't be scheduled, by a request or by a run. Every replica runs it: a reminder scheduled twice is sent
/// once.
/// </summary>
public sealed partial class RemindersRepairer(
    IServiceScopeFactory scopes, RepairSignal signal, TimeProvider time, ILogger<RemindersRepairer> logger)
    : BackgroundService
{
    public static readonly TimeSpan Interval = TimeSpan.FromHours(24);

    /// <summary>After a reminder couldn't be scheduled. Twice as long each time a run leaves some again.</summary>
    public static readonly TimeSpan FirstRetry = TimeSpan.FromMinutes(1);

    public static readonly TimeSpan LastRetry = TimeSpan.FromMinutes(15);

    // Timers of this process: they don't keep it alive
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        var retry = FirstRetry;
        while (true)
        {
            signal.Clear();
            if (await RepairOnceAsync(stoppingToken))
            {
                retry = FirstRetry;
                if (!await IsRequestedAsync(stoppingToken))
                {
                    continue;
                }
            }

            await Task.Delay(retry, time, stoppingToken);
            retry = retry * 2 < LastRetry ? retry * 2 : LastRetry;
        }
    }

    /// <returns>False if nobody asked for it in <see cref="Interval"/>.</returns>
    private async Task<bool> IsRequestedAsync(CancellationToken stoppingToken)
    {
        try
        {
            await signal.WaitAsync(stoppingToken).WaitAsync(Interval, time, stoppingToken);
            return true;
        }
        catch (TimeoutException)
        {
            return false;
        }
    }

    /// <returns>Whether nothing is left to schedule.</returns>
    private async Task<bool> RepairOnceAsync(CancellationToken stoppingToken)
    {
        try
        {
            await using var scope = scopes.CreateAsyncScope();
            var result = await scope.ServiceProvider.GetRequiredService<RepairRemindersHandler>()
                .HandleAsync(time.GetUtcNow().UtcDateTime, stoppingToken);
            LogRepaired(result.Scheduled);
            return result.Complete;
        }
        catch (Exception exception) when (!stoppingToken.IsCancellationRequested)
        {
            // Try again later instead of stopping the API
            LogFailed(exception.GetType().Name);
            return false;
        }
    }

    [LoggerMessage(LogLevel.Information, "Scheduled {Count} reminders that weren't in the queue.")]
    private partial void LogRepaired(int count);

    [LoggerMessage(LogLevel.Error, "Repairing the reminders failed ({ErrorType}); trying again later.")]
    private partial void LogFailed(string errorType);
}

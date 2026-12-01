using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Peary.Application.Reminders;

namespace Peary.Infrastructure.BackgroundJobs;

/// <summary>
/// Runs <see cref="RepairRemindersHandler"/> when the API starts and then every <see cref="Interval"/>. Every replica
/// runs it: a reminder scheduled twice is sent once.
/// </summary>
public sealed partial class RemindersRepairer(
    IServiceScopeFactory scopes, TimeProvider time, ILogger<RemindersRepairer> logger) : BackgroundService
{
    public static readonly TimeSpan Interval = TimeSpan.FromHours(24);

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        using var timer = new PeriodicTimer(Interval, time);
        do
        {
            await RepairOnceAsync(stoppingToken);
        }
        while (await timer.WaitForNextTickAsync(stoppingToken));
    }

    private async Task RepairOnceAsync(CancellationToken stoppingToken)
    {
        try
        {
            await using var scope = scopes.CreateAsyncScope();
            var scheduled = await scope.ServiceProvider.GetRequiredService<RepairRemindersHandler>()
                .HandleAsync(time.GetUtcNow().UtcDateTime, stoppingToken);
            LogRepaired(scheduled);
        }
        catch (Exception exception) when (!stoppingToken.IsCancellationRequested)
        {
            // Try again on the next tick instead of stopping the API
            LogFailed(exception.GetType().Name);
        }
    }

    [LoggerMessage(LogLevel.Information, "Scheduled {Count} reminders that weren't in the queue.")]
    private partial void LogRepaired(int count);

    [LoggerMessage(LogLevel.Error, "Repairing the reminders failed ({ErrorType}); trying again on the next run.")]
    private partial void LogFailed(string errorType);
}

using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Peary.Application.Invitations;

namespace Peary.Infrastructure.BackgroundJobs;

/// <summary>
/// Runs <see cref="PurgeExpiredInvitationsHandler"/> when the API starts and then every <see cref="Interval"/>.
/// Every replica runs it; deleting the same rows twice is harmless.
/// </summary>
public sealed partial class ExpiredInvitationsPurger(
    IServiceScopeFactory scopes, TimeProvider time, ILogger<ExpiredInvitationsPurger> logger) : BackgroundService
{
    public static readonly TimeSpan Interval = TimeSpan.FromHours(24);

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
            var deleted = await scope.ServiceProvider.GetRequiredService<PurgeExpiredInvitationsHandler>()
                .HandleAsync(time.GetUtcNow().UtcDateTime, stoppingToken);
            LogPurged(deleted);
        }
        catch (Exception exception) when (exception is not OperationCanceledException)
        {
            // Try again on the next tick instead of stopping the API
            LogFailed(exception);
        }
    }

    [LoggerMessage(LogLevel.Information, "Deleted {Count} expired invitations.")]
    private partial void LogPurged(int count);

    [LoggerMessage(LogLevel.Error, "Deleting expired invitations failed; trying again on the next run.")]
    private partial void LogFailed(Exception exception);
}

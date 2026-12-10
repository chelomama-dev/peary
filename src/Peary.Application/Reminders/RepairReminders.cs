using Microsoft.Extensions.Logging;
using Peary.Domain.Errands;

namespace Peary.Application.Reminders;

/// <param name="Complete">Nothing is left to schedule: no reminder failed.</param>
public sealed record RepairResult(int Scheduled, bool Complete);

/// <summary>
/// Makes the queue match the database (ADR 0005): computes the instant of errands converted from tasks and appointments
/// (ADR 0010), then schedules every future reminder that isn't in the queue. Run in the background, not by a request.
/// </summary>
/// <remarks>
/// Every replica runs it: a reminder scheduled twice is sent once, because the second message finds it sent.
/// </remarks>
public sealed class RepairRemindersHandler(
    IReminderRepository reminders, IReminderQueue queue, ILogger<RepairRemindersHandler> logger)
{
    public const int BatchSize = 100;

    /// <summary>The queue is down, rather than something being wrong with one reminder.</summary>
    public const int MaxFailuresInARow = 3;

    /// <summary>The most one reminder can hold up the others.</summary>
    public TimeSpan QueueTimeout { get; init; } = TimeSpan.FromSeconds(15);

    public async Task<RepairResult> HandleAsync(DateTime now, CancellationToken cancellationToken)
    {
        await ComputeAsync(now, cancellationToken);
        var (scheduled, failed) = await ScheduleAsync(now, cancellationToken);
        return new RepairResult(scheduled, failed == 0);
    }

    // Nothing can ring for a date before yesterday, whatever the zone
    private async Task ComputeAsync(DateTime now, CancellationToken cancellationToken)
    {
        var from = DateOnly.FromDateTime(now).AddDays(-1);
        Guid? last = null;
        while (true)
        {
            var batch = await reminders.ListUncomputedAsync(from, last, BatchSize, cancellationToken);
            foreach (var row in batch)
            {
                DateTime at;
                try
                {
                    at = ErrandReminders.InstantOf(row.Date, row.StartTime, row.Reminder, row.TimeZone)!.Value;
                }
                catch (ArgumentException exception)
                {
                    // A zone this machine doesn't know, or a reminder the errand can't have
                    logger.LogWarning(
                        "The reminder of errand {ErrandId} of group {GroupId} can't be computed: {ErrorType}.",
                        row.ErrandId, row.GroupId, exception.GetType().Name);
                    continue;
                }

                await reminders.SetComputedAsync(row, at, cancellationToken);
            }

            if (batch.Count < BatchSize)
            {
                return;
            }

            last = batch[^1].ErrandId;
        }
    }

    private async Task<(int Count, int Failures)> ScheduleAsync(DateTime now, CancellationToken cancellationToken)
    {
        var (count, failures, failuresInARow) = (0, 0, 0);
        Reminder? last = null;
        while (true)
        {
            var batch = await reminders.ListUnscheduledAsync(now, last, BatchSize, cancellationToken);
            foreach (var reminder in batch)
            {
                using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
                timeout.CancelAfter(QueueTimeout);
                try
                {
                    await queue.ScheduleAsync(reminder, timeout.Token);
                }
                catch (Exception exception) when (!cancellationToken.IsCancellationRequested)
                {
                    logger.LogWarning(
                        "Scheduling the reminder of errand {ErrandId} of group {GroupId} failed: {ErrorType}.",
                        reminder.ErrandId, reminder.GroupId, exception.GetType().Name);
                    failures++;
                    if (++failuresInARow == MaxFailuresInARow)
                    {
                        return (count, failures);
                    }

                    continue;
                }

                failuresInARow = 0;
                await reminders.MarkScheduledAsync(reminder, cancellationToken);
                count++;
            }

            if (batch.Count < BatchSize)
            {
                return (count, failures);
            }

            last = batch[^1];
        }
    }
}

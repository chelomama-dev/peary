using Microsoft.Extensions.Logging;
using Peary.Domain.Reminders;

namespace Peary.Application.Reminders;

/// <summary>
/// Makes the queue match the database (ADR 0005): computes the instant of rows from before reminders were sent, then
/// schedules every future reminder that isn't in the queue. Run in the background, not by a request.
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

    private static readonly TimeSpan QueueTimeout = TimeSpan.FromSeconds(15);

    /// <returns>How many it scheduled.</returns>
    public async Task<int> HandleAsync(DateTime now, CancellationToken cancellationToken)
    {
        var scheduled = 0;
        foreach (var kind in Enum.GetValues<ReminderKind>())
        {
            await ComputeAsync(kind, now, cancellationToken);
        }

        foreach (var kind in Enum.GetValues<ReminderKind>())
        {
            var (count, queueIsDown) = await ScheduleAsync(kind, now, cancellationToken);
            scheduled += count;
            if (queueIsDown)
            {
                break;
            }
        }

        return scheduled;
    }

    // Nothing can ring for a date before yesterday, whatever the zone
    private async Task ComputeAsync(ReminderKind kind, DateTime now, CancellationToken cancellationToken)
    {
        var from = DateOnly.FromDateTime(now).AddDays(-1);
        Guid? last = null;
        while (true)
        {
            var batch = await reminders.ListUncomputedAsync(kind, from, last, BatchSize, cancellationToken);
            foreach (var row in batch)
            {
                DateTime at;
                try
                {
                    at = ReminderInstant.Of(row.Date, row.Time, row.MinutesBefore, row.TimeZone);
                }
                catch (ArgumentException exception)
                {
                    // A zone this machine doesn't know
                    logger.LogWarning(
                        "The reminder of {Kind} {ItemId} of group {GroupId} can't be computed: {ErrorType}.",
                        row.Kind, row.ItemId, row.GroupId, exception.GetType().Name);
                    continue;
                }

                await reminders.SetComputedAsync(row, at, cancellationToken);
            }

            if (batch.Count < BatchSize)
            {
                return;
            }

            last = batch[^1].ItemId;
        }
    }

    private async Task<(int Count, bool QueueIsDown)> ScheduleAsync(
        ReminderKind kind, DateTime now, CancellationToken cancellationToken)
    {
        var (count, failuresInARow) = (0, 0);
        Reminder? last = null;
        while (true)
        {
            var batch = await reminders.ListUnscheduledAsync(kind, now, last, BatchSize, cancellationToken);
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
                        "Scheduling the reminder of {Kind} {ItemId} of group {GroupId} failed: {ErrorType}.",
                        reminder.Kind, reminder.ItemId, reminder.GroupId, exception.GetType().Name);
                    if (++failuresInARow == MaxFailuresInARow)
                    {
                        return (count, true);
                    }

                    continue;
                }

                failuresInARow = 0;
                await reminders.MarkScheduledAsync(reminder, cancellationToken);
                count++;
            }

            if (batch.Count < BatchSize)
            {
                return (count, false);
            }

            last = batch[^1];
        }
    }
}

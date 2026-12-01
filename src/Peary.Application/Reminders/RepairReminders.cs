using Microsoft.Extensions.Logging;
using Peary.Domain.Reminders;

namespace Peary.Application.Reminders;

/// <param name="Complete">Nothing is left to schedule: no reminder failed.</param>
public sealed record RepairResult(int Scheduled, bool Complete);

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

    /// <summary>The most one reminder can hold up the others.</summary>
    public TimeSpan QueueTimeout { get; init; } = TimeSpan.FromSeconds(15);

    public async Task<RepairResult> HandleAsync(DateTime now, CancellationToken cancellationToken)
    {
        var (scheduled, failed) = (0, 0);
        foreach (var kind in Enum.GetValues<ReminderKind>())
        {
            await ComputeAsync(kind, now, cancellationToken);
        }

        foreach (var kind in Enum.GetValues<ReminderKind>())
        {
            var (count, failures, queueIsDown) = await ScheduleAsync(kind, now, cancellationToken);
            scheduled += count;
            failed += failures;
            if (queueIsDown)
            {
                break;
            }
        }

        return new RepairResult(scheduled, failed == 0);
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

    private async Task<(int Count, int Failures, bool QueueIsDown)> ScheduleAsync(
        ReminderKind kind, DateTime now, CancellationToken cancellationToken)
    {
        var (count, failures, failuresInARow) = (0, 0, 0);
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
                    failures++;
                    if (++failuresInARow == MaxFailuresInARow)
                    {
                        return (count, failures, true);
                    }

                    continue;
                }

                failuresInARow = 0;
                await reminders.MarkScheduledAsync(reminder, cancellationToken);
                count++;
            }

            if (batch.Count < BatchSize)
            {
                return (count, failures, false);
            }

            last = batch[^1];
        }
    }
}

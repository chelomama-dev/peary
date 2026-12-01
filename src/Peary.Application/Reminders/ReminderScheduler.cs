using Microsoft.Extensions.Logging;
using Peary.Application.Common;

namespace Peary.Application.Reminders;

/// <summary>
/// Puts reminders in the queue: <see cref="ReminderScheduler"/>, or <see cref="NoReminders"/> when the host has none.
/// </summary>
public interface IReminderScheduler
{
    /// <summary>
    /// Schedules the ones still to come (nulls are skipped). Called after the change is saved, so it must not throw.
    /// </summary>
    Task ScheduleAsync(IEnumerable<Reminder?> toSchedule);
}

/// <summary>Schedules nothing: no queue is configured.</summary>
internal sealed class NoReminders : IReminderScheduler
{
    public Task ScheduleAsync(IEnumerable<Reminder?> toSchedule) => Task.CompletedTask;
}

/// <remarks>
/// Best effort and inline, like the push of an assignment: the row keeps which instant was scheduled, so what fails
/// here is scheduled by <see cref="RepairRemindersHandler"/>, asked to run soon (<see cref="RepairSignal"/>). Nothing may fail the request, and above all not with a
/// <see cref="SaveConflictException"/>, which would run it again (<see cref="ConflictRetry"/>).
/// </remarks>
public sealed class ReminderScheduler(
    IReminderQueue queue,
    IReminderRepository reminders,
    RepairSignal repair,
    TimeProvider time,
    ILogger<ReminderScheduler> logger)
    : IReminderScheduler
{
    /// <summary>The most that scheduling can delay the answer, all the reminders together.</summary>
    public TimeSpan Timeout { get; init; } = TimeSpan.FromSeconds(1.5);

    public async Task ScheduleAsync(IEnumerable<Reminder?> toSchedule)
    {
        // Not the request's token: the change is saved, whether or not the caller is still waiting
        using var timeout = new CancellationTokenSource(Timeout);
        foreach (var reminder in toSchedule.OfType<Reminder>().Where(r => r.At > time.UtcNow()))
        {
            try
            {
                // WaitAsync too: the limit holds even if the queue's client doesn't watch the token
                await queue.ScheduleAsync(reminder, timeout.Token).WaitAsync(timeout.Token);
                await reminders.MarkScheduledAsync(reminder, timeout.Token);
            }
            catch (Exception exception)
            {
                repair.Request();
                // Only the type: the message isn't ours
                logger.LogWarning(
                    "Scheduling the reminder of {Kind} {ItemId} of group {GroupId} failed: {ErrorType}.",
                    reminder.Kind, reminder.ItemId, reminder.GroupId, exception.GetType().Name);
                if (timeout.IsCancellationRequested)
                {
                    return;
                }
            }
        }
    }
}

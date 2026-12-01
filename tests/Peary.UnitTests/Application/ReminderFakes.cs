using Peary.Application.Common;
using Peary.Application.Reminders;
using Peary.Domain.Events;
using Peary.Domain.Tasks;

namespace Peary.UnitTests.Application;

/// <summary>The queue, up to the message.</summary>
internal sealed class FakeReminderQueue : IReminderQueue
{
    public List<Reminder> Scheduled { get; } = [];
    public Func<Reminder, Exception?> FailFor { get; set; } = _ => null;
    public bool Hang { get; set; }
    public int Attempts { get; private set; }

    public async Task ScheduleAsync(Reminder reminder, CancellationToken cancellationToken)
    {
        Attempts++;
        if (FailFor(reminder) is { } failure)
        {
            throw failure;
        }

        if (Hang)
        {
            await Task.Delay(Timeout.Infinite, cancellationToken);
        }

        Scheduled.Add(reminder);
    }
}

/// <summary>The marks and lists of the database, over a <see cref="FakeStore"/>.</summary>
internal sealed class FakeReminders(FakeStore store) : IReminderRepository
{
    private int _uncomputedPages;

    public Exception? FailMarkSent { get; set; }
    public bool HangMarkSent { get; set; }
    public CancellationToken MarkSentToken { get; private set; }
    public List<UncomputedReminder> Uncomputed { get; } = [];
    public List<(UncomputedReminder Reminder, DateTime At)> Computed { get; } = [];

    public Task MarkScheduledAsync(Reminder reminder, CancellationToken cancellationToken)
    {
        Mark(reminder, nameof(TaskItem.ReminderScheduledFor));
        return Task.CompletedTask;
    }

    public async Task MarkSentAsync(Reminder reminder, CancellationToken cancellationToken)
    {
        MarkSentToken = cancellationToken;
        if (FailMarkSent is not null)
        {
            throw FailMarkSent;
        }

        if (HangMarkSent)
        {
            await Task.Delay(Timeout.Infinite, CancellationToken.None);
        }

        Mark(reminder, nameof(TaskItem.ReminderSentFor));
    }

    public Task<IReadOnlyList<Reminder>> ListUnscheduledAsync(
        ReminderKind kind, DateTime now, Reminder? after, int take, CancellationToken cancellationToken)
    {
        var all = kind == ReminderKind.Task
            ? store.Tasks.Select(Reminder.ToSchedule)
            : store.Events.Select(Reminder.ToSchedule);
        return Task.FromResult<IReadOnlyList<Reminder>>(
        [
            .. all.OfType<Reminder>()
                .Where(r => r.At > now)
                .OrderBy(r => r.At).ThenBy(r => r.ItemId)
                .Where(r => after is null
                    || r.At > after.At
                    || (r.At == after.At && r.ItemId.CompareTo(after.ItemId) > 0))
                .Take(take),
        ]);
    }

    public Task<IReadOnlyList<UncomputedReminder>> ListUncomputedAsync(
        ReminderKind kind, DateOnly from, Guid? afterId, int take, CancellationToken cancellationToken)
    {
        // A run that goes around in circles
        Assert.True(++_uncomputedPages < 100);
        return Task.FromResult<IReadOnlyList<UncomputedReminder>>(
        [
            .. Uncomputed.Where(r => r.Kind == kind && r.Date >= from)
                .OrderBy(r => r.ItemId)
                .Where(r => afterId is not { } id || r.ItemId.CompareTo(id) > 0)
                .Take(take),
        ]);
    }

    public Task SetComputedAsync(UncomputedReminder reminder, DateTime at, CancellationToken cancellationToken)
    {
        Computed.Add((reminder, at));
        return Task.CompletedTask;
    }

    private void Mark(Reminder reminder, string property)
    {
        object? item = reminder.Kind == ReminderKind.Task
            ? store.Tasks.Find(t => t.Id == reminder.ItemId && t.ReminderAt == reminder.At)
            : store.Events.Find(e => e.Id == reminder.ItemId && e.ReminderAt == reminder.At);
        item?.GetType().GetProperty(property)!.SetValue(item, reminder.At);
    }
}

internal sealed class RecordingScheduler : IReminderScheduler
{
    public List<Reminder> Scheduled { get; } = [];

    public Task ScheduleAsync(IEnumerable<Reminder?> reminders)
    {
        Scheduled.AddRange(reminders.OfType<Reminder>());
        return Task.CompletedTask;
    }
}

using Peary.Application.Common;
using Peary.Application.Reminders;
using Peary.Domain.Errands;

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
        Mark(reminder, nameof(Errand.ReminderScheduledFor));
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

        Mark(reminder, nameof(Errand.ReminderSentFor));
    }

    public Task<IReadOnlyList<Reminder>> ListUnscheduledAsync(
        DateTime now, Reminder? after, int take, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyList<Reminder>>(
        [
            .. store.Errands.Select(Reminder.ToSchedule).OfType<Reminder>()
                .Where(r => r.At > now)
                .OrderBy(r => r.At).ThenBy(r => r.ErrandId)
                .Where(r => after is null
                    || r.At > after.At
                    || (r.At == after.At && r.ErrandId.CompareTo(after.ErrandId) > 0))
                .Take(take),
        ]);

    public Task<IReadOnlyList<UncomputedReminder>> ListUncomputedAsync(
        DateOnly from, Guid? afterId, int take, CancellationToken cancellationToken)
    {
        // A run that goes around in circles
        Assert.True(++_uncomputedPages < 100);
        return Task.FromResult<IReadOnlyList<UncomputedReminder>>(
        [
            .. Uncomputed.Where(r => r.Date >= from)
                .OrderBy(r => r.ErrandId)
                .Where(r => afterId is not { } id || r.ErrandId.CompareTo(id) > 0)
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
        var errand = store.Errands.Find(e => e.Id == reminder.ErrandId && e.ReminderAt == reminder.At);
        errand?.GetType().GetProperty(property)!.SetValue(errand, reminder.At);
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

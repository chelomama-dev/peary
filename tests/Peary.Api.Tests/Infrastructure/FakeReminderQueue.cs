using System.Collections.Concurrent;
using Peary.Application.Reminders;

namespace Peary.Api.Tests.Infrastructure;

/// <summary>Stands in for Service Bus. Shared by every test, like the factory, so each one looks for its own ids.</summary>
public sealed class FakeReminderQueue : IReminderQueue
{
    private readonly ConcurrentQueue<Reminder> _scheduled = new();

    /// <summary>What the queue does with a reminder of this group, instead of taking it.</summary>
    public ConcurrentDictionary<Guid, Func<Task>> Behaviours { get; } = new();

    public async Task ScheduleAsync(Reminder reminder, CancellationToken cancellationToken)
    {
        if (Behaviours.TryGetValue(reminder.GroupId, out var behaviour))
        {
            await behaviour();
        }

        _scheduled.Enqueue(reminder);
    }

    public IReadOnlyList<Reminder> ScheduledFor(Guid itemId) => [.. _scheduled.Where(r => r.ErrandId == itemId)];
}

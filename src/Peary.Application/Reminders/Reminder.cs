using Peary.Domain.Events;
using Peary.Domain.Tasks;

namespace Peary.Application.Reminders;

public enum ReminderKind
{
    Task,
    Event,
}

/// <summary>
/// A reminder as the queue knows it (ADR 0005): only IDs and the UTC instant it was scheduled for. What it says, and
/// whether it's still true, is read from the database when it's sent.
/// </summary>
public sealed record Reminder(ReminderKind Kind, Guid GroupId, Guid ItemId, DateTime At)
{
    /// <summary>The task's reminder, or null if it has none or it's already in the queue.</summary>
    public static Reminder? ToSchedule(TaskItem task) =>
        task.ReminderAt is { } at && at != task.ReminderScheduledFor
            ? new Reminder(ReminderKind.Task, task.GroupId, task.Id, at)
            : null;

    /// <summary>The event's reminder, or null if it has none or it's already in the queue.</summary>
    public static Reminder? ToSchedule(CalendarEvent calendarEvent) =>
        calendarEvent.ReminderAt is { } at && at != calendarEvent.ReminderScheduledFor
            ? new Reminder(ReminderKind.Event, calendarEvent.GroupId, calendarEvent.Id, at)
            : null;
}

/// <summary>A row with a reminder whose instant was never computed: it's from before reminders were sent.</summary>
public sealed record UncomputedReminder(
    ReminderKind Kind, Guid GroupId, Guid ItemId, DateOnly Date, TimeOnly Time, int MinutesBefore, string TimeZone);

/// <summary>The queue (Service Bus, in Infrastructure).</summary>
public interface IReminderQueue
{
    /// <summary>Delivers the reminder to the worker at its instant.</summary>
    Task ScheduleAsync(Reminder reminder, CancellationToken cancellationToken);
}

/// <summary>
/// The marks of the reminders, set right away and only on rows whose <c>ReminderAt</c> is still the reminder's. They
/// don't count as a change of the row: a request that read it before can still save it.
/// </summary>
public interface IReminderRepository
{
    Task MarkScheduledAsync(Reminder reminder, CancellationToken cancellationToken);

    Task MarkSentAsync(Reminder reminder, CancellationToken cancellationToken);

    /// <summary>
    /// The reminders of every group later than <paramref name="now"/> that aren't in the queue, by instant and ID,
    /// after <paramref name="after"/> (null: from the start).
    /// </summary>
    Task<IReadOnlyList<Reminder>> ListUnscheduledAsync(
        ReminderKind kind, DateTime now, Reminder? after, int take, CancellationToken cancellationToken);

    /// <summary>
    /// The rows of every group from <paramref name="from"/> on whose instant was never computed, by ID, after
    /// <paramref name="afterId"/> (null: from the start).
    /// </summary>
    Task<IReadOnlyList<UncomputedReminder>> ListUncomputedAsync(
        ReminderKind kind, DateOnly from, Guid? afterId, int take, CancellationToken cancellationToken);

    /// <summary>
    /// Sets the instant of a row that still has none and is as it was read (its zone too). This one does count as a
    /// change of the row.
    /// </summary>
    Task SetComputedAsync(UncomputedReminder reminder, DateTime at, CancellationToken cancellationToken);
}

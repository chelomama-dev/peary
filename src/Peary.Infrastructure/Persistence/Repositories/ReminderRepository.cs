using Microsoft.EntityFrameworkCore;
using Peary.Application.Reminders;
using Peary.Domain.Tasks;
using Peary.Infrastructure.Persistence.Configurations;

namespace Peary.Infrastructure.Persistence.Repositories;

/// <remarks>
/// One UPDATE with every condition: no read in between for a change to slip into, and no save to conflict. The version
/// of the row stays (<see cref="RowVersion"/>) unless its instant changes.
/// </remarks>
internal sealed class ReminderRepository(PearyDbContext db) : IReminderRepository
{
    public Task MarkScheduledAsync(Reminder reminder, CancellationToken cancellationToken) =>
        reminder.Kind == ReminderKind.Task
            ? db.Tasks
                .Where(t => t.GroupId == reminder.GroupId && t.Id == reminder.ItemId && t.ReminderAt == reminder.At)
                .ExecuteUpdateAsync(s => s.SetProperty(t => t.ReminderScheduledFor, reminder.At), cancellationToken)
            : db.Events
                .Where(e => e.GroupId == reminder.GroupId && e.Id == reminder.ItemId && e.ReminderAt == reminder.At)
                .ExecuteUpdateAsync(s => s.SetProperty(e => e.ReminderScheduledFor, reminder.At), cancellationToken);

    public Task MarkSentAsync(Reminder reminder, CancellationToken cancellationToken) =>
        reminder.Kind == ReminderKind.Task
            ? db.Tasks
                .Where(t => t.GroupId == reminder.GroupId && t.Id == reminder.ItemId && t.ReminderAt == reminder.At)
                .ExecuteUpdateAsync(s => s.SetProperty(t => t.ReminderSentFor, reminder.At), cancellationToken)
            : db.Events
                .Where(e => e.GroupId == reminder.GroupId && e.Id == reminder.ItemId && e.ReminderAt == reminder.At)
                .ExecuteUpdateAsync(s => s.SetProperty(e => e.ReminderSentFor, reminder.At), cancellationToken);

    public async Task<IReadOnlyList<Reminder>> ListUnscheduledAsync(
        ReminderKind kind, DateTime now, Reminder? after, int take, CancellationToken cancellationToken)
    {
        // A done task has no ReminderAt
        var rows = kind == ReminderKind.Task
            ? db.Tasks
                .Where(t => t.ReminderAt > now && t.ReminderScheduledFor != t.ReminderAt)
                .Select(t => new { t.GroupId, t.Id, At = t.ReminderAt!.Value })
            : db.Events
                .Where(e => e.ReminderAt > now && e.ReminderScheduledFor != e.ReminderAt)
                .Select(e => new { e.GroupId, e.Id, At = e.ReminderAt!.Value });
        if (after is not null)
        {
            var (at, id) = (after.At, after.ItemId);
            rows = rows.Where(r => r.At > at || (r.At == at && r.Id.CompareTo(id) > 0));
        }

        var page = await rows.OrderBy(r => r.At).ThenBy(r => r.Id).Take(take).ToListAsync(cancellationToken);
        return [.. page.Select(r => new Reminder(kind, r.GroupId, r.Id, r.At))];
    }

    public async Task<IReadOnlyList<UncomputedReminder>> ListUncomputedAsync(
        ReminderKind kind, DateOnly from, Guid? afterId, int take, CancellationToken cancellationToken)
    {
        var rows = kind == ReminderKind.Task
            ? from task in db.Tasks
              where task.ReminderAt == null
                  && task.ReminderMinutesBefore != null
                  && task.Status == TaskItemStatus.Open
                  && task.DueDate >= @from
              join taskGroup in db.Groups.IgnoreAutoIncludes() on task.GroupId equals taskGroup.Id
              select new
              {
                  task.GroupId,
                  task.Id,
                  Date = task.DueDate!.Value,
                  Time = task.DueTime!.Value,
                  Minutes = task.ReminderMinutesBefore!.Value,
                  taskGroup.TimeZone,
              }
            : from calendarEvent in db.Events
              where calendarEvent.ReminderAt == null
                  && calendarEvent.ReminderMinutesBefore != null
                  && calendarEvent.StartDate >= @from
              join eventGroup in db.Groups.IgnoreAutoIncludes() on calendarEvent.GroupId equals eventGroup.Id
              select new
              {
                  calendarEvent.GroupId,
                  calendarEvent.Id,
                  Date = calendarEvent.StartDate,
                  Time = calendarEvent.StartTime!.Value,
                  Minutes = calendarEvent.ReminderMinutesBefore!.Value,
                  eventGroup.TimeZone,
              };
        if (afterId is { } last)
        {
            rows = rows.Where(r => r.Id.CompareTo(last) > 0);
        }

        var page = await rows.OrderBy(r => r.Id).Take(take).ToListAsync(cancellationToken);
        return
        [
            .. page.Select(r => new UncomputedReminder(kind, r.GroupId, r.Id, r.Date, r.Time, r.Minutes, r.TimeZone)),
        ];
    }

    // A new version: a request that read the row without its instant must not save it as it was, e.g. with a reminder
    // removed but the instant kept
    public Task SetComputedAsync(UncomputedReminder reminder, DateTime at, CancellationToken cancellationToken)
    {
        var version = Guid.NewGuid();
        return reminder.Kind == ReminderKind.Task
            ? db.Tasks
                .Where(t => t.GroupId == reminder.GroupId
                    && t.Id == reminder.ItemId
                    && t.ReminderAt == null
                    && t.Status == TaskItemStatus.Open
                    && t.DueDate == reminder.Date
                    && t.DueTime == reminder.Time
                    && t.ReminderMinutesBefore == reminder.MinutesBefore
                    && db.Groups.Any(g => g.Id == t.GroupId && g.TimeZone == reminder.TimeZone))
                .ExecuteUpdateAsync(
                    s => s.SetProperty(t => t.ReminderAt, at)
                        .SetProperty(t => EF.Property<Guid>(t, RowVersion.PropertyName), version),
                    cancellationToken)
            : db.Events
                .Where(e => e.GroupId == reminder.GroupId
                    && e.Id == reminder.ItemId
                    && e.ReminderAt == null
                    && e.StartDate == reminder.Date
                    && e.StartTime == reminder.Time
                    && e.ReminderMinutesBefore == reminder.MinutesBefore
                    && db.Groups.Any(g => g.Id == e.GroupId && g.TimeZone == reminder.TimeZone))
                .ExecuteUpdateAsync(
                    s => s.SetProperty(e => e.ReminderAt, at)
                        .SetProperty(e => EF.Property<Guid>(e, RowVersion.PropertyName), version),
                    cancellationToken);
    }
}

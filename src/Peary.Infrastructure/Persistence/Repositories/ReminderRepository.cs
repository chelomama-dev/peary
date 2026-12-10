using Microsoft.EntityFrameworkCore;
using Peary.Application.Reminders;
using Peary.Domain.Errands;
using Peary.Infrastructure.Persistence.Configurations;

namespace Peary.Infrastructure.Persistence.Repositories;

/// <remarks>
/// One UPDATE with every condition: no read in between for a change to slip into, and no save to conflict. The version
/// of the row stays (<see cref="RowVersion"/>) unless its instant changes.
/// </remarks>
internal sealed class ReminderRepository(PearyDbContext db) : IReminderRepository
{
    public Task MarkScheduledAsync(Reminder reminder, CancellationToken cancellationToken) =>
        db.Errands
            .Where(e => e.GroupId == reminder.GroupId && e.Id == reminder.ErrandId && e.ReminderAt == reminder.At)
            .ExecuteUpdateAsync(s => s.SetProperty(e => e.ReminderScheduledFor, reminder.At), cancellationToken);

    public Task MarkSentAsync(Reminder reminder, CancellationToken cancellationToken) =>
        db.Errands
            .Where(e => e.GroupId == reminder.GroupId && e.Id == reminder.ErrandId && e.ReminderAt == reminder.At)
            .ExecuteUpdateAsync(s => s.SetProperty(e => e.ReminderSentFor, reminder.At), cancellationToken);

    public async Task<IReadOnlyList<Reminder>> ListUnscheduledAsync(
        DateTime now, Reminder? after, int take, CancellationToken cancellationToken)
    {
        // A done errand has no ReminderAt
        var rows = db.Errands
            .Where(e => e.ReminderAt > now && e.ReminderScheduledFor != e.ReminderAt)
            .Select(e => new { e.GroupId, e.Id, At = e.ReminderAt!.Value });
        if (after is not null)
        {
            var (at, id) = (after.At, after.ErrandId);
            rows = rows.Where(r => r.At > at || (r.At == at && r.Id.CompareTo(id) > 0));
        }

        var page = await rows.OrderBy(r => r.At).ThenBy(r => r.Id).Take(take).ToListAsync(cancellationToken);
        return [.. page.Select(r => new Reminder(r.GroupId, r.Id, r.At))];
    }

    public async Task<IReadOnlyList<UncomputedReminder>> ListUncomputedAsync(
        DateOnly from, Guid? afterId, int take, CancellationToken cancellationToken)
    {
        var rows =
            from errand in db.Errands
            where errand.ReminderAt == null
                && errand.Reminder != ErrandReminder.None
                && errand.Status == ErrandStatus.Open
                && errand.Date >= @from
            join errandGroup in db.Groups.IgnoreAutoIncludes() on errand.GroupId equals errandGroup.Id
            select new
            {
                errand.GroupId,
                errand.Id,
                errand.Date,
                errand.StartTime,
                errand.Reminder,
                errandGroup.TimeZone,
            };
        if (afterId is { } last)
        {
            rows = rows.Where(r => r.Id.CompareTo(last) > 0);
        }

        var page = await rows.OrderBy(r => r.Id).Take(take).ToListAsync(cancellationToken);
        return
        [
            .. page.Select(r => new UncomputedReminder(r.GroupId, r.Id, r.Date, r.StartTime, r.Reminder, r.TimeZone)),
        ];
    }

    // A new version: a request that read the row without its instant must not save it as it was, e.g. with a reminder
    // removed but the instant kept
    public Task SetComputedAsync(UncomputedReminder reminder, DateTime at, CancellationToken cancellationToken)
    {
        var version = Guid.NewGuid();
        return db.Errands
            .Where(e => e.GroupId == reminder.GroupId
                && e.Id == reminder.ErrandId
                && e.ReminderAt == null
                && e.Status == ErrandStatus.Open
                && e.Date == reminder.Date
                && e.StartTime == reminder.StartTime
                && e.Reminder == reminder.Reminder
                && db.Groups.Any(g => g.Id == e.GroupId && g.TimeZone == reminder.TimeZone))
            .ExecuteUpdateAsync(
                s => s.SetProperty(e => e.ReminderAt, at)
                    .SetProperty(e => EF.Property<Guid>(e, RowVersion.PropertyName), version),
                cancellationToken);
    }
}

using Microsoft.EntityFrameworkCore;
using Peary.Application.Common;
using Peary.Application.Events;
using Peary.Application.Tasks;
using Peary.Domain.Devices;
using Peary.Domain.Events;
using Peary.Domain.Groups;
using Peary.Domain.Invitations;
using Peary.Domain.Shifts;
using Peary.Domain.Tasks;
using Peary.Domain.Users;

namespace Peary.Infrastructure.Persistence.Repositories;

internal sealed class UserRepository(PearyDbContext db) : IUserRepository
{
    public Task<User?> GetAsync(Guid userId, CancellationToken cancellationToken) =>
        db.Users.FirstOrDefaultAsync(u => u.Id == userId, cancellationToken);

    public async Task<IReadOnlyList<User>> GetManyAsync(
        IReadOnlyCollection<Guid> userIds, CancellationToken cancellationToken) =>
        userIds.Count == 0
            ? []
            : await db.Users.AsNoTracking().Where(u => userIds.Contains(u.Id)).ToListAsync(cancellationToken);

    public async Task<IReadOnlyDictionary<Guid, string?>> GetNamesAsync(
        IReadOnlyCollection<Guid> userIds, CancellationToken cancellationToken) =>
        userIds.Count == 0
            ? new Dictionary<Guid, string?>()
            : await db.Users.Where(u => userIds.Contains(u.Id))
                .Select(u => new { u.Id, u.Name })
                .ToDictionaryAsync(u => u.Id, u => u.Name, cancellationToken);

    public void Add(User user) => db.Users.Add(user);
}

internal sealed class AccountRepository(PearyDbContext db) : IAccountRepository
{
    // The foreign keys to the user stay Restrict (SQL Server rejects SET NULL with several cascade paths through the
    // group), so every reference is nulled here before the user row goes (ADR 0007). Straight UPDATEs: they don't
    // change UpdatedAt or the version, as nobody edited the content
    public async Task AnonymiseAuthorshipAsync(Guid userId, CancellationToken cancellationToken)
    {
        await db.Tasks.Where(t => t.CreatedById == userId)
            .ExecuteUpdateAsync(s => s.SetProperty(t => t.CreatedById, (Guid?)null), cancellationToken);
        await db.Tasks.Where(t => t.CompletedById == userId)
            .ExecuteUpdateAsync(s => s.SetProperty(t => t.CompletedById, (Guid?)null), cancellationToken);
        await db.Tasks.Where(t => t.AssigneeId == userId)
            .ExecuteUpdateAsync(s => s.SetProperty(t => t.AssigneeId, (Guid?)null), cancellationToken);
        await db.Events.Where(e => e.CreatedById == userId)
            .ExecuteUpdateAsync(s => s.SetProperty(e => e.CreatedById, (Guid?)null), cancellationToken);
        await db.TaskAttachments.Where(a => a.UploadedById == userId)
            .ExecuteUpdateAsync(s => s.SetProperty(a => a.UploadedById, (Guid?)null), cancellationToken);
        await db.Invitations.Where(i => i.InvitedById == userId)
            .ExecuteUpdateAsync(s => s.SetProperty(i => i.InvitedById, (Guid?)null), cancellationToken);
    }

    public async Task DeletePersonalDataAsync(Guid userId, CancellationToken cancellationToken)
    {
        await db.EventParticipants.Where(p => p.UserId == userId).ExecuteDeleteAsync(cancellationToken);
        await db.Shifts.Where(s => s.UserId == userId).ExecuteDeleteAsync(cancellationToken);
        await db.ShiftTypes.Where(t => t.UserId == userId).ExecuteDeleteAsync(cancellationToken);
        await db.Devices.Where(d => d.UserId == userId).ExecuteDeleteAsync(cancellationToken);
        await db.Users.Where(u => u.Id == userId).ExecuteDeleteAsync(cancellationToken);
    }

    public Task<PendingIdentityDeletion?> FindPendingIdentityDeletionAsync(
        Guid userId, CancellationToken cancellationToken) =>
        db.PendingIdentityDeletions.FirstOrDefaultAsync(p => p.UserId == userId, cancellationToken);

    public void AddPendingIdentityDeletion(PendingIdentityDeletion deletion) =>
        db.PendingIdentityDeletions.Add(deletion);

    public async Task<IReadOnlyList<PendingIdentityDeletion>> ListPendingIdentityDeletionsAsync(
        int max, CancellationToken cancellationToken) =>
        await db.PendingIdentityDeletions
            .Where(p => p.IdentityDeletedAt == null)
            .OrderBy(p => p.RequestedAt).ThenBy(p => p.UserId)
            .Take(max)
            .ToListAsync(cancellationToken);

    public Task<bool> IsDeletedAccountAsync(Guid userId, CancellationToken cancellationToken) =>
        db.PendingIdentityDeletions.AnyAsync(p => p.UserId == userId, cancellationToken);

    public Task RemoveIdentityDeletionsConfirmedBeforeAsync(DateTime cutoff, CancellationToken cancellationToken) =>
        db.PendingIdentityDeletions.Where(p => p.IdentityDeletedAt <= cutoff).ExecuteDeleteAsync(cancellationToken);
}

internal sealed class GroupRepository(PearyDbContext db) : IGroupRepository
{
    // Members come with every group (AutoInclude): a family is a handful of rows
    public Task<Group?> GetAsync(Guid groupId, CancellationToken cancellationToken) =>
        db.Groups.FirstOrDefaultAsync(g => g.Id == groupId, cancellationToken);

    public Task<Group?> ReadAsync(Guid groupId, CancellationToken cancellationToken) =>
        db.Groups.AsNoTracking().FirstOrDefaultAsync(g => g.Id == groupId, cancellationToken);

    // A projection: no members are loaded or tracked just to read a name
    public async Task<IReadOnlyDictionary<Guid, string>> GetNamesAsync(
        IReadOnlyCollection<Guid> groupIds, CancellationToken cancellationToken) =>
        groupIds.Count == 0
            ? new Dictionary<Guid, string>()
            : await db.Groups.Where(g => groupIds.Contains(g.Id))
                .Select(g => new { g.Id, g.Name })
                .ToDictionaryAsync(g => g.Id, g => g.Name, cancellationToken);

    public async Task<IReadOnlyList<Group>> ListForUserAsync(Guid userId, CancellationToken cancellationToken) =>
        await db.Groups.AsNoTracking()
            .Where(g => g.Members.Any(m => m.UserId == userId))
            .ToListAsync(cancellationToken);

    public Task<GroupMember?> FindMembershipAsync(Guid groupId, Guid userId, CancellationToken cancellationToken) =>
        db.GroupMembers.AsNoTracking()
            .FirstOrDefaultAsync(m => m.GroupId == groupId && m.UserId == userId, cancellationToken);

    public void Add(Group group) => db.Groups.Add(group);

    public void Remove(Group group) => db.Groups.Remove(group);
}

internal sealed class InvitationRepository(PearyDbContext db) : IInvitationRepository
{
    public Task<Invitation?> GetAsync(Guid invitationId, CancellationToken cancellationToken) =>
        db.Invitations.FirstOrDefaultAsync(i => i.Id == invitationId, cancellationToken);

    public Task<Invitation?> GetAsync(Guid groupId, Guid invitationId, CancellationToken cancellationToken) =>
        db.Invitations.FirstOrDefaultAsync(i => i.GroupId == groupId && i.Id == invitationId, cancellationToken);

    public Task<Invitation?> FindByEmailAsync(Guid groupId, string email, CancellationToken cancellationToken) =>
        db.Invitations.FirstOrDefaultAsync(i => i.GroupId == groupId && i.Email == email, cancellationToken);

    public async Task<IReadOnlyList<Invitation>> ListOpenAsync(
        Guid groupId, DateTime now, CancellationToken cancellationToken) =>
        await db.Invitations.AsNoTracking()
            .Where(i => i.GroupId == groupId && i.ExpiresAt > now)
            .OrderByDescending(i => i.CreatedAt).ThenByDescending(i => i.Id)
            .ToListAsync(cancellationToken);

    public async Task<IReadOnlyList<Invitation>> ListOpenForEmailAsync(
        string email, DateTime now, CancellationToken cancellationToken) =>
        await db.Invitations.AsNoTracking()
            .Where(i => i.Email == email && i.ExpiresAt > now)
            .OrderByDescending(i => i.CreatedAt).ThenByDescending(i => i.Id)
            .ToListAsync(cancellationToken);

    public void Add(Invitation invitation) => db.Invitations.Add(invitation);

    public void Remove(Invitation invitation) => db.Invitations.Remove(invitation);

    public Task<int> DeleteExpiredBeforeAsync(DateTime cutoff, CancellationToken cancellationToken) =>
        db.Invitations.Where(i => i.ExpiresAt < cutoff).ExecuteDeleteAsync(cancellationToken);
}

internal sealed class DeviceRepository(PearyDbContext db) : IDeviceRepository
{
    public Task<Device?> GetAsync(Guid installationId, CancellationToken cancellationToken) =>
        db.Devices.FirstOrDefaultAsync(d => d.InstallationId == installationId, cancellationToken);

    public async Task<IReadOnlyList<Device>> ListForUserAsync(Guid userId, CancellationToken cancellationToken) =>
        await db.Devices.AsNoTracking().Where(d => d.UserId == userId).ToListAsync(cancellationToken);

    // One DELETE with both conditions: no read in between for a new token to slip into, and no save to conflict
    public Task RemoveIfTokenIsAsync(Guid installationId, string pushToken, CancellationToken cancellationToken) =>
        db.Devices
            .Where(d => d.InstallationId == installationId && d.PushToken == pushToken)
            .ExecuteDeleteAsync(cancellationToken);

    public void Add(Device device) => db.Devices.Add(device);

    public void Remove(Device device) => db.Devices.Remove(device);
}

internal sealed class TaskRepository(PearyDbContext db) : ITaskRepository
{
    public Task<TaskItem?> GetAsync(Guid groupId, Guid taskId, CancellationToken cancellationToken) =>
        db.Tasks.FirstOrDefaultAsync(t => t.GroupId == groupId && t.Id == taskId, cancellationToken);

    public Task<TaskItem?> ReadAsync(Guid groupId, Guid taskId, CancellationToken cancellationToken) =>
        db.Tasks.AsNoTracking().FirstOrDefaultAsync(t => t.GroupId == groupId && t.Id == taskId, cancellationToken);

    public async Task<IReadOnlyList<TaskItem>> ListAsync(TaskListQuery query, CancellationToken cancellationToken)
    {
        var tasks = db.Tasks.AsNoTracking().Where(t => t.GroupId == query.GroupId);
        if (query.Status is { } status)
        {
            tasks = tasks.Where(t => t.Status == status);
        }

        // A task with no date is never in a range: the comparison with NULL is false
        if (query.From is { } from)
        {
            tasks = tasks.Where(t => t.DueDate >= from);
        }

        if (query.To is { } to)
        {
            tasks = tasks.Where(t => t.DueDate <= to);
        }

        tasks = query.Assignee switch
        {
            TaskAssigneeFilter.Unassigned => tasks.Where(t => t.AssigneeId == null),
            TaskAssigneeFilter.User => tasks.Where(t => t.AssigneeId == query.AssigneeId),
            _ => tasks,
        };

        var ordered = query.ByCompletion ? DoneAfter(tasks, query.After) : OpenAfter(tasks, query.After);
        return await ordered.Take(query.Take).ToListAsync(cancellationToken);
    }

    public async Task<IReadOnlyList<TaskItem>> ListAssignedToAsync(
        Guid groupId, Guid userId, CancellationToken cancellationToken) =>
        await db.Tasks.Where(t => t.GroupId == groupId && t.AssigneeId == userId).ToListAsync(cancellationToken);

    public async Task<IReadOnlyList<TaskItem>> ListOpenWithReminderAsync(
        Guid groupId, DateOnly from, CancellationToken cancellationToken) =>
        await db.Tasks
            .Where(t => t.GroupId == groupId
                && t.Status == TaskItemStatus.Open
                && t.DueDate >= from
                && t.ReminderMinutesBefore != null)
            .ToListAsync(cancellationToken);

    public void Add(TaskItem task) => db.Tasks.Add(task);

    public void Remove(TaskItem task) => db.Tasks.Remove(task);

    // By due date (none last), whole day before timed, time, creation, ID. Keyset pagination: rows after the cursor
    private static IQueryable<TaskItem> OpenAfter(IQueryable<TaskItem> tasks, TaskListPosition? after)
    {
        if (after is { DueDate: null } undated)
        {
            var (at, id) = (undated.At, undated.Id);
            tasks = tasks.Where(t => t.DueDate == null
                && (t.CreatedAt > at || (t.CreatedAt == at && t.Id.CompareTo(id) > 0)));
        }
        else if (after is { DueTime: null } wholeDay)
        {
            var (date, at, id) = (wholeDay.DueDate, wholeDay.At, wholeDay.Id);
            tasks = tasks.Where(t => t.DueDate == null
                || t.DueDate > date
                || (t.DueDate == date
                    && (t.DueTime != null
                        || t.CreatedAt > at
                        || (t.CreatedAt == at && t.Id.CompareTo(id) > 0))));
        }
        else if (after is not null)
        {
            var (date, time, at, id) = (after.DueDate, after.DueTime, after.At, after.Id);
            tasks = tasks.Where(t => t.DueDate == null
                || t.DueDate > date
                || (t.DueDate == date
                    && t.DueTime != null
                    && (t.DueTime > time
                        || (t.DueTime == time
                            && (t.CreatedAt > at || (t.CreatedAt == at && t.Id.CompareTo(id) > 0))))));
        }

        return tasks
            .OrderBy(t => t.DueDate == null)
            .ThenBy(t => t.DueDate)
            .ThenBy(t => t.DueTime != null)
            .ThenBy(t => t.DueTime)
            .ThenBy(t => t.CreatedAt)
            .ThenBy(t => t.Id);
    }

    // Newest completion first
    private static IQueryable<TaskItem> DoneAfter(IQueryable<TaskItem> tasks, TaskListPosition? after)
    {
        if (after is not null)
        {
            var (at, id) = (after.At, after.Id);
            tasks = tasks.Where(t => t.CompletedAt < at || (t.CompletedAt == at && t.Id.CompareTo(id) < 0));
        }

        return tasks.OrderByDescending(t => t.CompletedAt).ThenByDescending(t => t.Id);
    }
}

internal sealed class ShiftTypeRepository(PearyDbContext db) : IShiftTypeRepository
{
    public Task<ShiftType?> GetAsync(Guid userId, Guid shiftTypeId, CancellationToken cancellationToken) =>
        db.ShiftTypes.FirstOrDefaultAsync(t => t.UserId == userId && t.Id == shiftTypeId, cancellationToken);

    public async Task<IReadOnlyList<ShiftType>> ListAsync(Guid userId, CancellationToken cancellationToken) =>
        await db.ShiftTypes.AsNoTracking()
            .Where(t => t.UserId == userId)
            .OrderBy(t => t.Name).ThenBy(t => t.Id)
            .ToListAsync(cancellationToken);

    public void Add(ShiftType shiftType) => db.ShiftTypes.Add(shiftType);

    // Its shifts go with it: cascade delete in the database
    public void Remove(ShiftType shiftType) => db.ShiftTypes.Remove(shiftType);
}

internal sealed class ShiftRepository(PearyDbContext db) : IShiftRepository
{
    public async Task<IReadOnlyList<Shift>> ListAsync(
        Guid userId, DateOnly from, DateOnly to, CancellationToken cancellationToken) =>
        await db.Shifts.AsNoTracking()
            .Where(s => s.UserId == userId && s.Date >= from && s.Date <= to)
            .OrderBy(s => s.Date)
            .ToListAsync(cancellationToken);

    public async Task<IReadOnlyList<Shift>> GetOnDatesAsync(
        Guid userId, IReadOnlyCollection<DateOnly> dates, CancellationToken cancellationToken)
    {
        if (dates.Count == 0)
        {
            return [];
        }

        // One range query on the key instead of a list of up to 366 dates, then the exact days
        var (from, to) = (dates.Min(), dates.Max());
        var inRange = await db.Shifts
            .Where(s => s.UserId == userId && s.Date >= from && s.Date <= to)
            .ToListAsync(cancellationToken);
        return [.. inRange.Where(s => dates.Contains(s.Date))];
    }

    public async Task<IReadOnlyList<(Shift Shift, ShiftType Type)>> ListSharedWithGroupAsync(
        Guid groupId, DateOnly from, DateOnly to, CancellationToken cancellationToken)
    {
        // From the group's memberships that share (ADR 0004): a user's shifts are only reached through one of them
        var rows = await (
                from member in db.GroupMembers
                where member.GroupId == groupId && member.SharesShifts
                join shift in db.Shifts on member.UserId equals shift.UserId
                where shift.Date >= @from && shift.Date <= to
                join type in db.ShiftTypes on new { shift.UserId, Id = shift.ShiftTypeId }
                    equals new { type.UserId, type.Id }
                select new { Shift = shift, Type = type })
            .AsNoTracking()
            .ToListAsync(cancellationToken);
        return [.. rows.Select(r => (r.Shift, r.Type))];
    }

    public void Add(Shift shift) => db.Shifts.Add(shift);

    public void Remove(Shift shift) => db.Shifts.Remove(shift);
}

internal sealed class EventRepository(PearyDbContext db) : IEventRepository
{
    public Task<CalendarEvent?> GetAsync(Guid groupId, Guid eventId, CancellationToken cancellationToken) =>
        db.Events.FirstOrDefaultAsync(e => e.GroupId == groupId && e.Id == eventId, cancellationToken);

    public Task<CalendarEvent?> ReadAsync(Guid groupId, Guid eventId, CancellationToken cancellationToken) =>
        db.Events.AsNoTracking().FirstOrDefaultAsync(e => e.GroupId == groupId && e.Id == eventId, cancellationToken);

    public async Task<IReadOnlyList<CalendarEvent>> ListAsync(
        Guid groupId, DateOnly from, DateOnly to, CancellationToken cancellationToken)
    {
        // Every event that overlaps the range: it starts before the range ends and ends after it starts
        var found = await db.Events.AsNoTracking()
            .Where(e => e.GroupId == groupId && e.StartDate <= to && e.EndDate >= from)
            .AsSplitQuery()
            .ToListAsync(cancellationToken);
        return [.. EventOrder.Apply(found)];
    }

    public async Task<IReadOnlyList<CalendarEvent>> ListWithParticipantAsync(
        Guid groupId, Guid userId, CancellationToken cancellationToken) =>
        await db.Events
            .Where(e => e.GroupId == groupId && e.Participants.Any(p => p.UserId == userId))
            .ToListAsync(cancellationToken);

    public async Task<IReadOnlyList<CalendarEvent>> ListWithReminderAsync(
        Guid groupId, DateOnly from, CancellationToken cancellationToken) =>
        await db.Events
            .Where(e => e.GroupId == groupId && e.StartDate >= from && e.ReminderMinutesBefore != null)
            .ToListAsync(cancellationToken);

    public void Add(CalendarEvent calendarEvent) => db.Events.Add(calendarEvent);

    public void Remove(CalendarEvent calendarEvent) => db.Events.Remove(calendarEvent);
}

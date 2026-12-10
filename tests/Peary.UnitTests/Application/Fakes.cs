using Peary.Application.Abstractions;
using Peary.Application.Attachments;
using Peary.Application.Common;
using Peary.Application.Events;
using Peary.Application.Tasks;
using Peary.Domain.Devices;
using Peary.Domain.Events;
using Peary.Domain.Groups;
using Peary.Domain.Invitations;
using Peary.Domain.Tasks;
using Peary.Domain.Users;

namespace Peary.UnitTests.Application;

/// <summary>In-memory stand-ins for the repositories: the handlers' rules, without a database.</summary>
internal sealed class FakeStore
    : IUserRepository, IGroupRepository, IInvitationRepository, IDeviceRepository, ITaskRepository, IEventRepository,
        IAttachmentRepository, IAccountRepository, IUnitOfWork
{
    public List<User> Users { get; } = [];
    public List<Group> Groups { get; } = [];
    public List<Invitation> Invitations { get; } = [];
    public List<Device> Devices { get; } = [];
    public List<TaskItem> Tasks { get; } = [];
    public List<CalendarEvent> Events { get; } = [];
    public List<TaskAttachment> Attachments { get; } = [];
    public int Saves { get; private set; }

    Task<User?> IUserRepository.GetAsync(Guid userId, CancellationToken cancellationToken) =>
        Task.FromResult(Users.Find(u => u.Id == userId));

    public Task<IReadOnlyList<User>> GetManyAsync(IReadOnlyCollection<Guid> userIds, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyList<User>>([.. Users.Where(u => userIds.Contains(u.Id))]);

    Task<IReadOnlyDictionary<Guid, string?>> IUserRepository.GetNamesAsync(
        IReadOnlyCollection<Guid> userIds, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyDictionary<Guid, string?>>(
            Users.Where(u => userIds.Contains(u.Id)).ToDictionary(u => u.Id, u => u.Name));

    public void Add(User user) => Users.Add(user);

    Task<Group?> IGroupRepository.GetAsync(Guid groupId, CancellationToken cancellationToken) =>
        Task.FromResult(Groups.Find(g => g.Id == groupId));

    public Task<Group?> ReadAsync(Guid groupId, CancellationToken cancellationToken) =>
        Task.FromResult(Groups.Find(g => g.Id == groupId));

    Task<IReadOnlyDictionary<Guid, string>> IGroupRepository.GetNamesAsync(
        IReadOnlyCollection<Guid> groupIds, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyDictionary<Guid, string>>(
            Groups.Where(g => groupIds.Contains(g.Id)).ToDictionary(g => g.Id, g => g.Name));

    public Task<IReadOnlyList<Group>> ListForUserAsync(Guid userId, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyList<Group>>([.. Groups.Where(g => g.IsMember(userId))]);

    public Task<GroupMember?> FindMembershipAsync(Guid groupId, Guid userId, CancellationToken cancellationToken) =>
        Task.FromResult(Groups.Find(g => g.Id == groupId)?.FindMember(userId));

    public void Add(Group group) => Groups.Add(group);

    public void Remove(Group group)
    {
        Groups.Remove(group);
        // The database cascades the delete to the group's invitations and tasks
        Invitations.RemoveAll(i => i.GroupId == group.Id);
        Tasks.RemoveAll(t => t.GroupId == group.Id);
        Events.RemoveAll(e => e.GroupId == group.Id);
    }

    Task<Invitation?> IInvitationRepository.GetAsync(Guid invitationId, CancellationToken cancellationToken) =>
        Task.FromResult(Invitations.Find(i => i.Id == invitationId));

    public Task<Invitation?> GetAsync(Guid groupId, Guid invitationId, CancellationToken cancellationToken) =>
        Task.FromResult(Invitations.Find(i => i.GroupId == groupId && i.Id == invitationId));

    public Task<Invitation?> FindByEmailAsync(Guid groupId, string email, CancellationToken cancellationToken) =>
        Task.FromResult(Invitations.Find(i => i.GroupId == groupId && i.Email == email));

    public Task<IReadOnlyList<Invitation>> ListOpenAsync(Guid groupId, DateTime now, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyList<Invitation>>(
            [.. Invitations.Where(i => i.GroupId == groupId && !i.IsExpired(now)).OrderByDescending(i => i.CreatedAt)]);

    public Task<IReadOnlyList<Invitation>> ListOpenForEmailAsync(
        string email, DateTime now, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyList<Invitation>>(
            [.. Invitations.Where(i => i.Email == email && !i.IsExpired(now)).OrderByDescending(i => i.CreatedAt)]);

    public void Add(Invitation invitation) => Invitations.Add(invitation);

    public void Remove(Invitation invitation) => Invitations.Remove(invitation);

    public Task<int> DeleteExpiredBeforeAsync(DateTime cutoff, CancellationToken cancellationToken) =>
        Task.FromResult(Invitations.RemoveAll(i => i.ExpiresAt < cutoff));

    Task<Device?> IDeviceRepository.GetAsync(Guid installationId, CancellationToken cancellationToken) =>
        Task.FromResult(Devices.Find(d => d.InstallationId == installationId));

    Task<IReadOnlyList<Device>> IDeviceRepository.ListForUserAsync(Guid userId, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyList<Device>>([.. Devices.Where(d => d.UserId == userId)]);

    public Exception? FailRemovingDevices { get; set; }

    public Task RemoveIfTokenIsAsync(Guid installationId, string pushToken, CancellationToken cancellationToken)
    {
        if (FailRemovingDevices is not null)
        {
            throw FailRemovingDevices;
        }

        Devices.RemoveAll(d => d.InstallationId == installationId && d.PushToken == pushToken);
        return Task.CompletedTask;
    }

    public void Add(Device device) => Devices.Add(device);

    public void Remove(Device device) => Devices.Remove(device);

    Task<TaskItem?> ITaskRepository.GetAsync(Guid groupId, Guid taskId, CancellationToken cancellationToken) =>
        Task.FromResult(Tasks.Find(t => t.GroupId == groupId && t.Id == taskId));

    Task<TaskItem?> ITaskRepository.ReadAsync(Guid groupId, Guid taskId, CancellationToken cancellationToken) =>
        Task.FromResult(Tasks.Find(t => t.GroupId == groupId && t.Id == taskId));

    /// <summary>Filters only: the order and the pages are the database's, covered by the API tests.</summary>
    public Task<IReadOnlyList<TaskItem>> ListAsync(TaskListQuery query, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyList<TaskItem>>(
        [
            .. Tasks.Where(t => t.GroupId == query.GroupId
                && (query.Status is null || t.Status == query.Status)
                && (query.From is null || t.DueDate >= query.From)
                && (query.To is null || t.DueDate <= query.To)
                && query.Assignee switch
                {
                    TaskAssigneeFilter.Unassigned => t.AssigneeId == null,
                    TaskAssigneeFilter.User => t.AssigneeId == query.AssigneeId,
                    _ => true,
                })
                .Take(query.Take),
        ]);

    public Task<IReadOnlyList<TaskItem>> ListAssignedToAsync(
        Guid groupId, Guid userId, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyList<TaskItem>>([.. Tasks.Where(t => t.GroupId == groupId && t.AssigneeId == userId)]);

    public Task<IReadOnlyList<TaskItem>> ListOpenWithReminderAsync(
        Guid groupId, DateOnly from, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyList<TaskItem>>(
        [
            .. Tasks.Where(t => t.GroupId == groupId && !t.IsDone && t.ReminderMinutesBefore != null && t.DueDate >= from),
        ]);

    public void Add(TaskItem task) => Tasks.Add(task);

    public void Remove(TaskItem task) => Tasks.Remove(task);

    Task<CalendarEvent?> IEventRepository.GetAsync(Guid groupId, Guid eventId, CancellationToken cancellationToken) =>
        Task.FromResult(Events.Find(e => e.GroupId == groupId && e.Id == eventId));

    Task<CalendarEvent?> IEventRepository.ReadAsync(Guid groupId, Guid eventId, CancellationToken cancellationToken) =>
        Task.FromResult(Events.Find(e => e.GroupId == groupId && e.Id == eventId));

    Task<IReadOnlyList<CalendarEvent>> IEventRepository.ListAsync(
        Guid groupId, DateOnly from, DateOnly to, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyList<CalendarEvent>>(
            [.. EventOrder.Apply(Events.Where(e => e.GroupId == groupId && e.Overlaps(from, to)))]);

    public Task<IReadOnlyList<CalendarEvent>> ListWithParticipantAsync(
        Guid groupId, Guid userId, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyList<CalendarEvent>>(
            [.. Events.Where(e => e.GroupId == groupId && e.Participants.Any(p => p.UserId == userId))]);

    public Task<IReadOnlyList<CalendarEvent>> ListWithReminderAsync(
        Guid groupId, DateOnly from, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyList<CalendarEvent>>(
            [.. Events.Where(e => e.GroupId == groupId && e.ReminderMinutesBefore != null && e.StartDate >= from)]);

    public void Add(CalendarEvent calendarEvent) => Events.Add(calendarEvent);

    public void Remove(CalendarEvent calendarEvent) => Events.Remove(calendarEvent);

    Task<IReadOnlyList<TaskAttachment>> IAttachmentRepository.ListForTaskAsync(
        Guid groupId, Guid taskId, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyList<TaskAttachment>>(
            [.. Attachments.Where(a => a.GroupId == groupId && a.TaskId == taskId)]);

    Task<TaskAttachment?> IAttachmentRepository.FindAsync(
        Guid groupId, Guid taskId, Guid attachmentId, CancellationToken cancellationToken) =>
        Task.FromResult(Attachments.Find(a => a.GroupId == groupId && a.TaskId == taskId && a.Id == attachmentId));

    Task<int> IAttachmentRepository.CountForTaskAsync(
        Guid groupId, Guid taskId, CancellationToken cancellationToken) =>
        Task.FromResult(Attachments.Count(a => a.GroupId == groupId && a.TaskId == taskId));

    Task<IReadOnlyDictionary<Guid, int>> IAttachmentRepository.CountByTaskIdsAsync(
        Guid groupId, IReadOnlyCollection<Guid> taskIds, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyDictionary<Guid, int>>(Attachments
            .Where(a => a.GroupId == groupId && taskIds.Contains(a.TaskId))
            .GroupBy(a => a.TaskId)
            .ToDictionary(g => g.Key, g => g.Count()));

    Task<IReadOnlySet<Guid>> IAttachmentRepository.FindExistingIdsAsync(
        IReadOnlyCollection<Guid> attachmentIds, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlySet<Guid>>(
            Attachments.Select(a => a.Id).Where(attachmentIds.Contains).ToHashSet());

    public void Add(TaskAttachment attachment) => Attachments.Add(attachment);

    public void Remove(TaskAttachment attachment) => Attachments.Remove(attachment);

    public List<PendingIdentityDeletion> PendingIdentityDeletions { get; } = [];

    /// <summary>The account statements run so far, in order, with the save count when each ran.</summary>
    public List<string> AccountCalls { get; } = [];

    public Task AnonymiseAuthorshipAsync(Guid userId, CancellationToken cancellationToken)
    {
        AccountCalls.Add($"anonymise {userId} after {Saves} saves");
        return Task.CompletedTask;
    }

    public Task DeletePersonalDataAsync(Guid userId, CancellationToken cancellationToken)
    {
        AccountCalls.Add($"delete {userId} after {Saves} saves");
        Users.RemoveAll(u => u.Id == userId);
        Devices.RemoveAll(d => d.UserId == userId);
        return Task.CompletedTask;
    }

    public Task<PendingIdentityDeletion?> FindPendingIdentityDeletionAsync(
        Guid userId, CancellationToken cancellationToken) =>
        Task.FromResult(PendingIdentityDeletions.Find(p => p.UserId == userId));

    public void AddPendingIdentityDeletion(PendingIdentityDeletion deletion) => PendingIdentityDeletions.Add(deletion);

    public Task<IReadOnlyList<PendingIdentityDeletion>> ListPendingIdentityDeletionsAsync(
        int max, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyList<PendingIdentityDeletion>>(
            [.. PendingIdentityDeletions.Where(p => p.IdentityDeletedAt is null).OrderBy(p => p.RequestedAt).Take(max)]);

    public Task<bool> IsDeletedAccountAsync(Guid userId, CancellationToken cancellationToken) =>
        Task.FromResult(PendingIdentityDeletions.Exists(p => p.UserId == userId));

    public Task RemoveIdentityDeletionsConfirmedBeforeAsync(DateTime cutoff, CancellationToken cancellationToken)
    {
        PendingIdentityDeletions.RemoveAll(p => p.IdentityDeletedAt <= cutoff);
        return Task.CompletedTask;
    }

    /// <summary>How many of the next saves lose a race with another request.</summary>
    public int ConflictsToThrow { get; set; }

    public int Discards { get; private set; }

    public Task SaveChangesAsync(CancellationToken cancellationToken)
    {
        if (ConflictsToThrow > 0)
        {
            ConflictsToThrow--;
            throw new SaveConflictException("Lost a race.", new InvalidOperationException());
        }

        Saves++;
        return Task.CompletedTask;
    }

    public void DiscardChanges() => Discards++;

    /// <summary>How many times work ran inside <see cref="ExecuteInTransactionAsync"/>.</summary>
    public int Transactions { get; private set; }

    public async Task ExecuteInTransactionAsync(Func<CancellationToken, Task> work, CancellationToken cancellationToken)
    {
        Transactions++;
        await work(cancellationToken);
    }
}

internal sealed class FakeCurrentUser : ICurrentUser
{
    public Guid ObjectId { get; set; } = Guid.NewGuid();
    public string? Name { get; set; } = "Ana";
    public string? Email { get; set; } = "ana@example.com";
}

internal sealed class FixedTime(DateTime utcNow) : TimeProvider
{
    public DateTime UtcNow { get; set; } = utcNow;

    public override DateTimeOffset GetUtcNow() => new(UtcNow, TimeSpan.Zero);
}

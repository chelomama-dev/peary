using Peary.Application.Abstractions;
using Peary.Application.Attachments;
using Peary.Application.Common;
using Peary.Application.Errands;
using Peary.Application.Locations;
using Peary.Domain.Devices;
using Peary.Domain.Groups;
using Peary.Domain.Invitations;
using Peary.Domain.Errands;
using Peary.Domain.Locations;
using Peary.Domain.Users;

namespace Peary.UnitTests.Application;

/// <summary>In-memory stand-ins for the repositories: the handlers' rules, without a database.</summary>
internal sealed class FakeStore
    : IUserRepository, IGroupRepository, IInvitationRepository, IDeviceRepository, IErrandRepository,
        IAttachmentRepository, IAccountRepository, ILocationRepository, IUnitOfWork
{
    public List<User> Users { get; } = [];
    public List<Group> Groups { get; } = [];
    public List<Invitation> Invitations { get; } = [];
    public List<Device> Devices { get; } = [];
    public List<Errand> Errands { get; } = [];
    public List<ErrandAttachment> Attachments { get; } = [];
    public List<UserLocation> Locations { get; } = [];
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

    public Task<bool> BelongsToAnyGroupAsync(Guid userId, CancellationToken cancellationToken) =>
        Task.FromResult(Groups.Exists(g => g.IsMember(userId)));

    public Task<GroupMember?> FindMembershipAsync(Guid groupId, Guid userId, CancellationToken cancellationToken) =>
        Task.FromResult(Groups.Find(g => g.Id == groupId)?.FindMember(userId));

    public void Add(Group group) => Groups.Add(group);

    public void Remove(Group group)
    {
        Groups.Remove(group);
        // The database cascades the delete to the group's invitations and errands
        Invitations.RemoveAll(i => i.GroupId == group.Id);
        Errands.RemoveAll(t => t.GroupId == group.Id);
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

    Task<Errand?> IErrandRepository.GetAsync(Guid groupId, Guid errandId, CancellationToken cancellationToken) =>
        Task.FromResult(Errands.Find(t => t.GroupId == groupId && t.Id == errandId));

    Task<Errand?> IErrandRepository.ReadAsync(Guid groupId, Guid errandId, CancellationToken cancellationToken) =>
        Task.FromResult(Errands.Find(t => t.GroupId == groupId && t.Id == errandId));

    /// <summary>Filters only: the order and the pages are the database's, covered by the API tests.</summary>
    public Task<IReadOnlyList<Errand>> ListAsync(ErrandListQuery query, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyList<Errand>>(
        [
            .. Errands.Where(t => t.GroupId == query.GroupId
                && (query.Status is null || t.Status == query.Status)
                && (query.From is null || t.Date >= query.From)
                && (query.To is null || t.Date <= query.To)
                && (query.Category is null || t.Category == query.Category)
                && query.Assignee switch
                {
                    ErrandAssigneeFilter.Everyone => t.AssigneeId == null,
                    ErrandAssigneeFilter.User => t.AssigneeId == query.AssigneeId,
                    ErrandAssigneeFilter.UserOrEveryone => t.AssigneeId == query.AssigneeId || t.AssigneeId == null,
                    _ => true,
                })
                .Take(query.Take),
        ]);

    public Task<IReadOnlyList<Errand>> ListAssignedToAsync(
        Guid groupId, Guid userId, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyList<Errand>>([.. Errands.Where(t => t.GroupId == groupId && t.AssigneeId == userId)]);

    public Task<IReadOnlyList<Errand>> ListOpenWithReminderAsync(
        Guid groupId, DateOnly from, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyList<Errand>>(
        [
            .. Errands.Where(t => t.GroupId == groupId && !t.IsDone && t.Reminder != ErrandReminder.None && t.Date >= from),
        ]);

    public void Add(Errand errand) => Errands.Add(errand);

    public void Remove(Errand errand) => Errands.Remove(errand);

    Task<IReadOnlyList<ErrandAttachment>> IAttachmentRepository.ListForErrandAsync(
        Guid groupId, Guid errandId, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyList<ErrandAttachment>>(
            [.. Attachments.Where(a => a.GroupId == groupId && a.ErrandId == errandId)]);

    Task<ErrandAttachment?> IAttachmentRepository.FindAsync(
        Guid groupId, Guid errandId, Guid attachmentId, CancellationToken cancellationToken) =>
        Task.FromResult(Attachments.Find(a => a.GroupId == groupId && a.ErrandId == errandId && a.Id == attachmentId));

    Task<int> IAttachmentRepository.CountForErrandAsync(
        Guid groupId, Guid errandId, CancellationToken cancellationToken) =>
        Task.FromResult(Attachments.Count(a => a.GroupId == groupId && a.ErrandId == errandId));

    Task<IReadOnlyDictionary<Guid, int>> IAttachmentRepository.CountByErrandIdsAsync(
        Guid groupId, IReadOnlyCollection<Guid> errandIds, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyDictionary<Guid, int>>(Attachments
            .Where(a => a.GroupId == groupId && errandIds.Contains(a.ErrandId))
            .GroupBy(a => a.ErrandId)
            .ToDictionary(g => g.Key, g => g.Count()));

    Task<IReadOnlySet<Guid>> IAttachmentRepository.FindExistingIdsAsync(
        IReadOnlyCollection<Guid> attachmentIds, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlySet<Guid>>(
            Attachments.Select(a => a.Id).Where(attachmentIds.Contains).ToHashSet());

    public void Add(ErrandAttachment attachment) => Attachments.Add(attachment);

    public void Remove(ErrandAttachment attachment) => Attachments.Remove(attachment);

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
        Locations.RemoveAll(l => l.UserId == userId);
        return Task.CompletedTask;
    }

    Task<UserLocation?> ILocationRepository.GetAsync(Guid userId, CancellationToken cancellationToken) =>
        Task.FromResult(Locations.Find(l => l.UserId == userId));

    public void Add(UserLocation location) => Locations.Add(location);

    public Task<bool> SharesWithAnyGroupAsync(Guid userId, CancellationToken cancellationToken) =>
        Task.FromResult(Groups.Exists(g => g.FindMember(userId)?.SharesLocation == true));

    public async Task<bool> DeleteIfSharedWithNoGroupAsync(Guid userId, CancellationToken cancellationToken) =>
        !await SharesWithAnyGroupAsync(userId, cancellationToken) && Locations.RemoveAll(l => l.UserId == userId) > 0;

    Task ILocationRepository.DeleteAsync(Guid userId, CancellationToken cancellationToken)
    {
        Locations.RemoveAll(l => l.UserId == userId);
        return Task.CompletedTask;
    }

    public Task<IReadOnlyList<UserLocation>> ListSharedWithGroupAsync(
        Guid groupId, DateTime capturedSince, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyList<UserLocation>>(
        [
            .. Locations.Where(l => l.CapturedAt >= capturedSince
                && Groups.Find(g => g.Id == groupId)?.FindMember(l.UserId)?.SharesLocation == true),
        ]);

    public Task<int> DeleteCapturedBeforeAsync(DateTime cutoff, CancellationToken cancellationToken) =>
        Task.FromResult(Locations.RemoveAll(l => l.CapturedAt < cutoff));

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

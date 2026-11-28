using Peary.Domain.Devices;
using Peary.Domain.Groups;
using Peary.Domain.Invitations;
using Peary.Application.Tasks;
using Peary.Domain.Tasks;
using Peary.Domain.Users;

namespace Peary.Application.Common;

public interface IUserRepository
{
    Task<User?> GetAsync(Guid userId, CancellationToken cancellationToken);

    /// <summary>These users, read-only (changes to them aren't saved); missing IDs are skipped.</summary>
    Task<IReadOnlyList<User>> GetManyAsync(IReadOnlyCollection<Guid> userIds, CancellationToken cancellationToken);

    /// <summary>The name of each of these users (null if their token had none); missing IDs are skipped.</summary>
    Task<IReadOnlyDictionary<Guid, string?>> GetNamesAsync(
        IReadOnlyCollection<Guid> userIds, CancellationToken cancellationToken);

    void Add(User user);
}

public interface IGroupRepository
{
    /// <summary>The group with all its members, to change it.</summary>
    Task<Group?> GetAsync(Guid groupId, CancellationToken cancellationToken);

    /// <summary>The group with all its members, read-only (changes to it aren't saved).</summary>
    Task<Group?> ReadAsync(Guid groupId, CancellationToken cancellationToken);

    /// <summary>The name of each of these groups; missing IDs are skipped.</summary>
    Task<IReadOnlyDictionary<Guid, string>> GetNamesAsync(
        IReadOnlyCollection<Guid> groupIds, CancellationToken cancellationToken);

    /// <summary>Every group the user is a member of, with their members, read-only.</summary>
    Task<IReadOnlyList<Group>> ListForUserAsync(Guid userId, CancellationToken cancellationToken);

    /// <summary>The user's membership in the group, or null if they aren't a member or the group doesn't exist.</summary>
    Task<GroupMember?> FindMembershipAsync(Guid groupId, Guid userId, CancellationToken cancellationToken);

    void Add(Group group);

    /// <summary>Deletes the group and, in the same save, everything that belongs to it.</summary>
    void Remove(Group group);
}

public interface IInvitationRepository
{
    /// <summary>Any group's invitation: for the person it was sent to, who isn't a member yet.</summary>
    Task<Invitation?> GetAsync(Guid invitationId, CancellationToken cancellationToken);

    /// <summary>An invitation of this group only (group-scoped, ADR 0002).</summary>
    Task<Invitation?> GetAsync(Guid groupId, Guid invitationId, CancellationToken cancellationToken);

    /// <summary>The group's invitation for this normalized address, expired or not (there is one at most).</summary>
    Task<Invitation?> FindByEmailAsync(Guid groupId, string email, CancellationToken cancellationToken);

    /// <summary>The group's invitations that haven't expired, newest first.</summary>
    Task<IReadOnlyList<Invitation>> ListOpenAsync(Guid groupId, DateTime now, CancellationToken cancellationToken);

    /// <summary>Invitations sent to this normalized address that haven't expired, newest first.</summary>
    Task<IReadOnlyList<Invitation>> ListOpenForEmailAsync(
        string email, DateTime now, CancellationToken cancellationToken);

    void Add(Invitation invitation);

    void Remove(Invitation invitation);

    /// <summary>
    /// Deletes, right away and across all groups, the invitations that expired before <paramref name="cutoff"/>.
    /// Returns how many.
    /// </summary>
    Task<int> DeleteExpiredBeforeAsync(DateTime cutoff, CancellationToken cancellationToken);
}

public interface IDeviceRepository
{
    Task<Device?> GetAsync(Guid installationId, CancellationToken cancellationToken);

    void Add(Device device);

    void Remove(Device device);
}

/// <summary>Every query takes the group: tasks are group-scoped (ADR 0002).</summary>
public interface ITaskRepository
{
    /// <summary>A task of this group, to change it.</summary>
    Task<TaskItem?> GetAsync(Guid groupId, Guid taskId, CancellationToken cancellationToken);

    /// <summary>A task of this group, read-only (changes to it aren't saved).</summary>
    Task<TaskItem?> ReadAsync(Guid groupId, Guid taskId, CancellationToken cancellationToken);

    /// <summary>One page of the group's tasks, read-only, in the order of <see cref="TaskListQuery"/>.</summary>
    Task<IReadOnlyList<TaskItem>> ListAsync(TaskListQuery query, CancellationToken cancellationToken);

    /// <summary>Every task of the group assigned to this user, open or done, to change them.</summary>
    Task<IReadOnlyList<TaskItem>> ListAssignedToAsync(Guid groupId, Guid userId, CancellationToken cancellationToken);

    void Add(TaskItem task);

    void Remove(TaskItem task);
}

/// <summary>Saves every change the repositories track, in one transaction.</summary>
public interface IUnitOfWork
{
    /// <exception cref="SaveConflictException">Another request changed the same data first.</exception>
    Task SaveChangesAsync(CancellationToken cancellationToken);

    /// <summary>Forgets everything loaded or changed so far, so the next reads come fresh from the database.</summary>
    void DiscardChanges();
}

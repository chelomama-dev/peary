using Peary.Domain.Devices;
using Peary.Domain.Shifts;
using Peary.Domain.Groups;
using Peary.Domain.Invitations;
using Peary.Application.Errands;
using Peary.Domain.Errands;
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

    /// <summary>Whether the user is a member of at least one group.</summary>
    Task<bool> BelongsToAnyGroupAsync(Guid userId, CancellationToken cancellationToken);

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

    /// <summary>Every phone that notifies this user, read-only.</summary>
    Task<IReadOnlyList<Device>> ListForUserAsync(Guid userId, CancellationToken cancellationToken);

    /// <summary>
    /// Deletes the device, right away, only if its token is still this one: a phone that registered a new token in
    /// the meantime is kept.
    /// </summary>
    Task RemoveIfTokenIsAsync(Guid installationId, string pushToken, CancellationToken cancellationToken);

    void Add(Device device);

    void Remove(Device device);
}

/// <summary>Every query takes the group: errands are group-scoped (ADR 0002).</summary>
public interface IErrandRepository
{
    /// <summary>An errand of this group, to change it.</summary>
    Task<Errand?> GetAsync(Guid groupId, Guid errandId, CancellationToken cancellationToken);

    /// <summary>An errand of this group, read-only (changes to it aren't saved).</summary>
    Task<Errand?> ReadAsync(Guid groupId, Guid errandId, CancellationToken cancellationToken);

    /// <summary>One page of the group's errands, read-only, in the order of <see cref="ErrandListQuery"/>.</summary>
    Task<IReadOnlyList<Errand>> ListAsync(ErrandListQuery query, CancellationToken cancellationToken);

    /// <summary>Every errand of the group assigned to this user, open or done, to change them.</summary>
    Task<IReadOnlyList<Errand>> ListAssignedToAsync(Guid groupId, Guid userId, CancellationToken cancellationToken);

    /// <summary>The group's open errands with a reminder, on <paramref name="from"/> or later, to change them.</summary>
    Task<IReadOnlyList<Errand>> ListOpenWithReminderAsync(
        Guid groupId, DateOnly from, CancellationToken cancellationToken);

    void Add(Errand errand);

    void Remove(Errand errand);
}

/// <summary>
/// A user's own shift types. Every query takes the owner: they belong to the user, not to a group (ADR 0004), and are
/// reached only under <c>/api/me</c>.
/// </summary>
public interface IShiftTypeRepository
{
    /// <summary>A type of this user, to change it.</summary>
    Task<ShiftType?> GetAsync(Guid userId, Guid shiftTypeId, CancellationToken cancellationToken);

    /// <summary>Every type of this user, read-only, by name.</summary>
    Task<IReadOnlyList<ShiftType>> ListAsync(Guid userId, CancellationToken cancellationToken);

    void Add(ShiftType shiftType);

    /// <summary>Deletes the type and, in the same save, every shift of that type.</summary>
    void Remove(ShiftType shiftType);
}

/// <summary>Shifts: a user's own, or a group's through the memberships that share them (ADR 0004).</summary>
public interface IShiftRepository
{
    /// <summary>The user's shifts from <paramref name="from"/> to <paramref name="to"/>, read-only, by date.</summary>
    Task<IReadOnlyList<Shift>> ListAsync(Guid userId, DateOnly from, DateOnly to, CancellationToken cancellationToken);

    /// <summary>The user's shifts on these dates, to change them.</summary>
    Task<IReadOnlyList<Shift>> GetOnDatesAsync(
        Guid userId, IReadOnlyCollection<DateOnly> dates, CancellationToken cancellationToken);

    /// <summary>
    /// The shifts in the range, with their types, of the members of this group who share them with it, read-only. Starts
    /// from the group's memberships with <c>SharesShifts</c>: never reads shifts by user alone.
    /// </summary>
    Task<IReadOnlyList<(Shift Shift, ShiftType Type)>> ListSharedWithGroupAsync(
        Guid groupId, DateOnly from, DateOnly to, CancellationToken cancellationToken);

    void Add(Shift shift);

    void Remove(Shift shift);
}

/// <summary>
/// What deleting an account (ADR 0007) does beyond the domain's rules: statements over every group at once, run
/// right away inside the current transaction (<see cref="IUnitOfWork.ExecuteInTransactionAsync"/>), and the pending
/// deletions of the Entra users.
/// </summary>
public interface IAccountRepository
{
    /// <summary>
    /// Nulls the user as author everywhere: errands (<c>CreatedById</c>, <c>CompletedById</c>), attachments
    /// (<c>UploadedById</c>) and invitations (<c>InvitedById</c>). Also any errand still assigned to them, which leaving
    /// their groups should already have made for everyone. A new reference to the user must be added here.
    /// </summary>
    Task AnonymiseAuthorshipAsync(Guid userId, CancellationToken cancellationToken);

    /// <summary>
    /// Deletes what is only theirs: shifts, shift types, their position, devices and the user row. Their memberships must be gone first.
    /// </summary>
    Task DeletePersonalDataAsync(Guid userId, CancellationToken cancellationToken);

    /// <summary>The user's pending deletion, to change it, or null if there is none.</summary>
    Task<PendingIdentityDeletion?> FindPendingIdentityDeletionAsync(Guid userId, CancellationToken cancellationToken);

    void AddPendingIdentityDeletion(PendingIdentityDeletion deletion);

    /// <summary>
    /// Up to <paramref name="max"/> deletions still to be done in Entra, oldest first, to change them.
    /// </summary>
    Task<IReadOnlyList<PendingIdentityDeletion>> ListPendingIdentityDeletionsAsync(
        int max, CancellationToken cancellationToken);

    /// <summary>Whether the user's account was deleted and its <c>oid</c> is still kept.</summary>
    Task<bool> IsDeletedAccountAsync(Guid userId, CancellationToken cancellationToken);

    /// <summary>
    /// Deletes, right away, the deletions Entra confirmed at or before <paramref name="cutoff"/>.
    /// </summary>
    Task RemoveIdentityDeletionsConfirmedBeforeAsync(DateTime cutoff, CancellationToken cancellationToken);
}

/// <summary>Saves every change the repositories track, in one transaction.</summary>
public interface IUnitOfWork
{
    /// <exception cref="SaveConflictException">Another request changed the same data first.</exception>
    Task SaveChangesAsync(CancellationToken cancellationToken);

    /// <summary>
    /// Runs <paramref name="work"/> in one database transaction: its saves and the statements the repositories run
    /// right away all commit together, or none does. If the connection fails for a transient reason, the work runs
    /// again from scratch.
    /// </summary>
    Task ExecuteInTransactionAsync(Func<CancellationToken, Task> work, CancellationToken cancellationToken);

    /// <summary>Forgets everything loaded or changed so far, so the next reads come fresh from the database.</summary>
    void DiscardChanges();
}

using Microsoft.EntityFrameworkCore;
using Peary.Application.Common;
using Peary.Domain.Devices;
using Peary.Domain.Groups;
using Peary.Domain.Invitations;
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

    public void Add(Device device) => db.Devices.Add(device);

    public void Remove(Device device) => db.Devices.Remove(device);
}

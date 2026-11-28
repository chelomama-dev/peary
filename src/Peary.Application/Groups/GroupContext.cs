using Peary.Application.Abstractions;
using Peary.Application.Common;
using Peary.Domain.Groups;

namespace Peary.Application.Groups;

/// <summary>
/// The group of the current request, once the caller's membership has been checked (ADR 0002). Group-scoped
/// handlers read it instead of taking a group ID, so they can't work on a group the caller isn't in.
/// </summary>
public sealed class GroupContext
{
    private (Guid GroupId, Guid UserId, GroupRole Role)? _value;

    public Guid GroupId => Value.GroupId;

    /// <summary>The caller.</summary>
    public Guid UserId => Value.UserId;

    public GroupRole Role => Value.Role;

    public bool IsAdmin => Role == GroupRole.Admin;

    private (Guid GroupId, Guid UserId, GroupRole Role) Value =>
        _value ?? throw new InvalidOperationException("The group membership has not been checked for this request.");

    internal void Set(Guid groupId, Guid userId, GroupRole role) => _value = (groupId, userId, role);
}

/// <summary>Checks that the caller belongs to a group before any group-scoped handler runs.</summary>
public sealed class GroupAccess(ICurrentUser currentUser, IGroupRepository groups, GroupContext context)
{
    /// <exception cref="NotFoundException">The group doesn't exist or the caller isn't a member: the same answer,
    /// so group IDs can't be probed.</exception>
    /// <exception cref="ForbiddenException"><paramref name="adminOnly"/> and the caller is not an admin.</exception>
    public async Task EnterAsync(Guid groupId, bool adminOnly, CancellationToken cancellationToken)
    {
        var membership = await groups.FindMembershipAsync(groupId, currentUser.ObjectId, cancellationToken)
            ?? throw new NotFoundException($"Group {groupId} was not found.");

        if (adminOnly && !membership.IsAdmin)
        {
            throw new ForbiddenException("Only the group's admins can do this.");
        }

        context.Set(groupId, membership.UserId, membership.Role);
    }
}

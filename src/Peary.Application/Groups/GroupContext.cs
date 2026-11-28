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

    internal bool IsSetFor(Guid groupId) => _value?.GroupId == groupId;

    internal void Set(Guid groupId, Guid userId, GroupRole role) => _value = (groupId, userId, role);

    internal void Clear() => _value = null;
}

/// <summary>Checks that the caller belongs to a group before any group-scoped handler runs.</summary>
public sealed class GroupAccess(ICurrentUser currentUser, IGroupRepository groups, GroupContext context)
{
    /// <exception cref="NotFoundException">The group doesn't exist or the caller isn't a member: the same answer,
    /// so group IDs can't be probed.</exception>
    /// <exception cref="ForbiddenException"><paramref name="adminOnly"/> and the caller is not an admin.</exception>
    /// <remarks>
    /// Checked once per request: entering again (an admin-only endpoint inside a members-only route group) only checks
    /// the role.
    /// </remarks>
    public async Task EnterAsync(Guid groupId, bool adminOnly, CancellationToken cancellationToken)
    {
        if (!context.IsSetFor(groupId))
        {
            var membership = await groups.FindMembershipAsync(groupId, currentUser.ObjectId, cancellationToken)
                ?? throw new NotFoundException($"Group {groupId} was not found.");
            context.Set(groupId, membership.UserId, membership.Role);
        }

        if (adminOnly && !context.IsAdmin)
        {
            throw new ForbiddenException("Only the group's admins can do this.");
        }
    }
}

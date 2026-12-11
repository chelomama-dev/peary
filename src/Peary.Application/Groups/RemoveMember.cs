using Peary.Application.Common;
using Peary.Application.Locations;

namespace Peary.Application.Groups;

/// <summary>
/// <c>DELETE /api/groups/{groupId}/members/{userId}</c>: an admin removes anyone, any member removes themselves
/// (leaves). The last admin can't leave while others remain; when the last member leaves, the group and all its data
/// are deleted.
/// </summary>
public sealed class RemoveMemberHandler(
    GroupContext context,
    IGroupRepository groups,
    IErrandRepository errands,
    ILocationRepository locations,
    IUnitOfWork unitOfWork,
    TimeProvider time)
{
    public async Task HandleAsync(Guid userId, CancellationToken cancellationToken)
    {
        if (userId != context.UserId && !context.IsAdmin)
        {
            throw new ForbiddenException("Only the group's admins can remove other members.");
        }

        var group = await groups.GetAsync(context.GroupId, cancellationToken)
            ?? throw new NotFoundException($"Group {context.GroupId} was not found.");
        if (!group.IsMember(userId))
        {
            throw new NotFoundException($"Member {userId} was not found.");
        }

        var nobodyLeft = group.RemoveMember(userId);
        if (nobodyLeft)
        {
            // Its invitations, errands (and later documents...) go with it: cascade delete in the database
            groups.Remove(group);
        }
        else
        {
            // Their name stays on createdBy and completedBy
            await GroupDeparture.LeaveAsync(context.GroupId, userId, errands, time.UtcNow(), cancellationToken);
        }

        await unitOfWork.SaveChangesAsync(cancellationToken);

        // Their location stops being shared with the group with the membership; if it was the last group that had
        // it, the position goes too (ADR 0011)
        await locations.StoppedSharingAsync(userId, cancellationToken);
    }
}

/// <summary>What leaving a group that others stay in does to its content, however one leaves it.</summary>
internal static class GroupDeparture
{
    /// <summary>
    /// The errands assigned to them become for everyone. To save in the same save as the membership's removal: the
    /// group's version is saved too (a membership changed), so this can't race with someone assigning them an errand
    /// meanwhile. Their shifts stop being shared with it on their own: the membership that shared them is gone
    /// (ADR 0004).
    /// </summary>
    public static async Task LeaveAsync(
        Guid groupId, Guid userId, IErrandRepository errands, DateTime now, CancellationToken cancellationToken)
    {
        foreach (var errand in await errands.ListAssignedToAsync(groupId, userId, cancellationToken))
        {
            errand.Unassign(now);
        }
    }
}

using Peary.Application.Common;

namespace Peary.Application.Groups;

/// <summary>
/// <c>DELETE /api/groups/{groupId}/members/{userId}</c>: an admin removes anyone, any member removes themselves
/// (leaves). The last admin can't leave while others remain; when the last member leaves, the group and all its data
/// are deleted.
/// </summary>
public sealed class RemoveMemberHandler(
    GroupContext context,
    IGroupRepository groups,
    ITaskRepository tasks,
    IEventRepository events,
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
            // Its invitations, tasks, events (and later documents...) go with it: cascade delete in the database
            groups.Remove(group);
        }
        else
        {
            // Their name stays on createdBy and completedBy
            await GroupDeparture.LeaveAsync(
                context.GroupId, userId, tasks, events, time.UtcNow(), cancellationToken);
        }

        await unitOfWork.SaveChangesAsync(cancellationToken);
    }
}

/// <summary>What leaving a group that others stay in does to its content, however one leaves it.</summary>
internal static class GroupDeparture
{
    /// <summary>
    /// Unassigns their tasks and takes them out of the participants of events. To save in the same save as the
    /// membership's removal: the group's version is saved too (a membership changed), so this can't race with someone
    /// assigning them a task meanwhile.
    /// </summary>
    public static async Task LeaveAsync(
        Guid groupId,
        Guid userId,
        ITaskRepository tasks,
        IEventRepository events,
        DateTime now,
        CancellationToken cancellationToken)
    {
        foreach (var task in await tasks.ListAssignedToAsync(groupId, userId, cancellationToken))
        {
            task.Unassign(now);
        }

        // Their shifts stop being shared with it on their own: the membership that shared them is gone (ADR 0004)
        foreach (var calendarEvent in await events.ListWithParticipantAsync(groupId, userId, cancellationToken))
        {
            calendarEvent.RemoveParticipant(userId, now);
        }
    }
}

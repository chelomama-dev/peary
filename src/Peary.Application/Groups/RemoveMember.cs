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
            // In the same save. Their name stays on createdBy and completedBy. The group's version is saved too
            // (a membership changed), so this can't race with someone assigning them a task meanwhile
            var now = time.UtcNow();
            foreach (var task in await tasks.ListAssignedToAsync(context.GroupId, userId, cancellationToken))
            {
                task.Unassign(now);
            }

            // They leave the participants of the group's events. Their shifts stop being shared with it on their own:
            // the membership that shared them is gone (ADR 0004)
            foreach (var calendarEvent in await events.ListWithParticipantAsync(context.GroupId, userId, cancellationToken))
            {
                calendarEvent.RemoveParticipant(userId, now);
            }
        }

        await unitOfWork.SaveChangesAsync(cancellationToken);
    }
}

using Peary.Application.Common;

namespace Peary.Application.Groups;

/// <summary>
/// <c>DELETE /api/groups/{groupId}/members/{userId}</c>: an admin removes anyone, any member removes themselves
/// (leaves). The last admin can't leave while others remain; when the last member leaves, the group and all its data
/// are deleted.
/// </summary>
public sealed class RemoveMemberHandler(GroupContext context, IGroupRepository groups, IUnitOfWork unitOfWork)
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
            // Its invitations (and, when they exist, tasks, documents...) go with it: cascade delete in the database
            groups.Remove(group);
        }

        // TODO(tasks): when tasks exist, unassign the tasks of this group assigned to userId here, in the same save
        // (docs/api.md, "Remove a member, or leave"). Their name stays on assignee/createdBy/completedBy.

        await unitOfWork.SaveChangesAsync(cancellationToken);
    }
}

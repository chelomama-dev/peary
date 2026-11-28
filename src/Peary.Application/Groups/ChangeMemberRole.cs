using Peary.Application.Common;

namespace Peary.Application.Groups;

public sealed record ChangeMemberRoleRequest(string? Role);

/// <summary>
/// <c>PATCH /api/groups/{groupId}/members/{userId}</c> (admin). 409 if the group would be left with no admin.
/// </summary>
public sealed class ChangeMemberRoleHandler(
    GroupContext context, IGroupRepository groups, GroupResponseBuilder responses, IUnitOfWork unitOfWork)
{
    public async Task<GroupResponse> HandleAsync(
        Guid userId, ChangeMemberRoleRequest request, CancellationToken cancellationToken)
    {
        var role = GroupRoles.Parse(request.Role);
        new Validation()
            .Check(role is not null, "role", $"The role must be '{GroupRoles.Admin}' or '{GroupRoles.Member}'.")
            .ThrowIfInvalid();

        var group = await groups.GetAsync(context.GroupId, cancellationToken)
            ?? throw new NotFoundException($"Group {context.GroupId} was not found.");
        if (!group.IsMember(userId))
        {
            throw new NotFoundException($"Member {userId} was not found.");
        }

        group.ChangeRole(userId, role!.Value);
        await unitOfWork.SaveChangesAsync(cancellationToken);

        return await responses.BuildAsync(group, context.UserId, cancellationToken);
    }
}

using Peary.Application.Common;

namespace Peary.Application.Groups;

/// <summary><c>GET /api/groups/{groupId}</c>.</summary>
public sealed class GetGroupHandler(GroupContext context, IGroupRepository groups, GroupResponseBuilder responses)
{
    public async Task<GroupResponse> HandleAsync(CancellationToken cancellationToken)
    {
        var group = await groups.ReadAsync(context.GroupId, cancellationToken)
            ?? throw new NotFoundException($"Group {context.GroupId} was not found.");

        return await responses.BuildAsync(group, context.UserId, cancellationToken);
    }
}

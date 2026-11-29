using Peary.Application.Common;

namespace Peary.Application.Groups;

/// <summary>The caller's own settings in the group. <c>sharesShifts</c> isn't nullable: <c>null</c> means "not sent".</summary>
public sealed record ChangeMembershipRequest(bool? SharesShifts);

/// <summary>
/// <c>PATCH /api/groups/{groupId}/membership</c>: any member changes their own settings, nobody anyone else's
/// (ADR 0004).
/// </summary>
public sealed class ChangeMembershipHandler(
    GroupContext context, IGroupRepository groups, GroupResponseBuilder responses, IUnitOfWork unitOfWork)
{
    public async Task<GroupResponse> HandleAsync(ChangeMembershipRequest request, CancellationToken cancellationToken)
    {
        var group = await groups.GetAsync(context.GroupId, cancellationToken)
            ?? throw new NotFoundException($"Group {context.GroupId} was not found.");

        if (request.SharesShifts is { } share)
        {
            group.ShareShifts(context.UserId, share);
            await unitOfWork.SaveChangesAsync(cancellationToken);
        }

        return await responses.BuildAsync(group, context.UserId, cancellationToken);
    }
}

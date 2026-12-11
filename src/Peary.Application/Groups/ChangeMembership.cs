using Peary.Application.Common;
using Peary.Application.Locations;

namespace Peary.Application.Groups;

/// <summary>
/// The caller's own settings in the group. Neither field is nullable: <c>null</c> means "not sent".
/// </summary>
public sealed record ChangeMembershipRequest(bool? SharesShifts, bool? SharesLocation);

/// <summary>
/// <c>PATCH /api/groups/{groupId}/membership</c>: any member changes their own settings, nobody anyone else's
/// (ADR 0004, ADR 0011). Turning off the last share of their location deletes their position.
/// </summary>
public sealed class ChangeMembershipHandler(
    GroupContext context,
    IGroupRepository groups,
    ILocationRepository locations,
    GroupResponseBuilder responses,
    IUnitOfWork unitOfWork)
{
    public async Task<GroupResponse> HandleAsync(ChangeMembershipRequest request, CancellationToken cancellationToken)
    {
        var group = await groups.GetAsync(context.GroupId, cancellationToken)
            ?? throw new NotFoundException($"Group {context.GroupId} was not found.");

        if (request.SharesShifts is { } shareShifts)
        {
            group.ShareShifts(context.UserId, shareShifts);
        }

        if (request.SharesLocation is { } shareLocation)
        {
            group.ShareLocation(context.UserId, shareLocation);
        }

        if (request.SharesShifts is not null || request.SharesLocation is not null)
        {
            await unitOfWork.SaveChangesAsync(cancellationToken);
        }

        if (request.SharesLocation is false)
        {
            await locations.StoppedSharingAsync(context.UserId, cancellationToken);
        }

        return await responses.BuildAsync(group, context.UserId, cancellationToken);
    }
}

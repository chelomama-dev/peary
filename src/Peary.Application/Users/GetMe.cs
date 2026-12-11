using Peary.Application.Common;
using Peary.Application.Groups;
using Peary.Domain.Users;

namespace Peary.Application.Users;

public sealed record MeResponse(
    Guid UserId,
    string? Name,
    string? Email,
    IReadOnlyList<MyGroupResponse> Groups,
    IReadOnlyList<MyInvitationResponse> Invitations);

public sealed record MyGroupResponse(Guid GroupId, string Name, string Role, int MemberCount, bool SharesLocation);

public sealed record MyInvitationResponse(
    Guid InvitationId, InvitationGroupResponse Group, string? InvitedBy, DateTime ExpiresAt);

public sealed record InvitationGroupResponse(Guid GroupId, string Name);

/// <summary><c>GET /api/me</c>: creates the user on their first call and refreshes their name and email.</summary>
public sealed class GetMeHandler(
    CurrentUserProvisioner provisioner,
    IGroupRepository groups,
    IInvitationRepository invitations,
    IUserRepository users,
    IUnitOfWork unitOfWork,
    TimeProvider time)
{
    public async Task<MeResponse> HandleAsync(CancellationToken cancellationToken)
    {
        var me = await provisioner.EnsureAsync(cancellationToken);
        await unitOfWork.SaveChangesAsync(cancellationToken);

        var myGroups = await groups.ListForUserAsync(me.Id, cancellationToken);
        var groupResponses = myGroups
            .OrderBy(g => g.Name, StringComparer.InvariantCultureIgnoreCase)
            .ThenBy(g => g.Id)
            .Select(g =>
            {
                var membership = g.FindMember(me.Id)!;
                return new MyGroupResponse(
                    g.Id, g.Name, GroupRoles.ToContract(membership.Role), g.Members.Count, membership.SharesLocation);
            })
            .ToList();

        var myGroupIds = myGroups.Select(g => g.Id).ToHashSet();
        return new MeResponse(
            me.Id, me.Name, me.Email, groupResponses, await InvitationsFor(me, myGroupIds, cancellationToken));
    }

    private async Task<IReadOnlyList<MyInvitationResponse>> InvitationsFor(
        User me, HashSet<Guid> myGroupIds, CancellationToken cancellationToken)
    {
        if (me.Email is null)
        {
            return [];
        }

        // An invitation to a group the user already joined some other way is of no use to them
        var open = (await invitations.ListOpenForEmailAsync(me.Email, time.UtcNow(), cancellationToken))
            .Where(i => !myGroupIds.Contains(i.GroupId))
            .ToList();
        if (open.Count == 0)
        {
            return [];
        }

        var groupNames = await groups.GetNamesAsync([.. open.Select(i => i.GroupId).Distinct()], cancellationToken);
        var inviterNames = await users.GetNamesAsync(
            [.. open.Select(i => i.InvitedById).OfType<Guid>().Distinct()], cancellationToken);

        return
        [
            .. open
                .Where(i => groupNames.ContainsKey(i.GroupId))
                .Select(i => new MyInvitationResponse(
                    i.Id,
                    new InvitationGroupResponse(i.GroupId, groupNames[i.GroupId]),
                    i.InvitedById is { } by ? inviterNames.GetValueOrDefault(by) : null,
                    i.ExpiresAt)),
        ];
    }
}

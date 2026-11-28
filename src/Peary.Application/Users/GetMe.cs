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

public sealed record MyGroupResponse(Guid GroupId, string Name, string Role, int MemberCount);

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

        var myGroups = (await groups.ListForUserAsync(me.Id, cancellationToken))
            .OrderBy(g => g.Name, StringComparer.InvariantCultureIgnoreCase)
            .ThenBy(g => g.Id)
            .Select(g => new MyGroupResponse(
                g.Id, g.Name, GroupRoles.ToContract(g.FindMember(me.Id)!.Role), g.Members.Count))
            .ToList();

        return new MeResponse(me.Id, me.Name, me.Email, myGroups, await InvitationsFor(me, cancellationToken));
    }

    private async Task<IReadOnlyList<MyInvitationResponse>> InvitationsFor(User me, CancellationToken cancellationToken)
    {
        if (me.Email is null)
        {
            return [];
        }

        var open = await invitations.ListOpenForEmailAsync(me.Email, time.UtcNow(), cancellationToken);
        if (open.Count == 0)
        {
            return [];
        }

        var groupsById = (await groups.GetManyAsync([.. open.Select(i => i.GroupId).Distinct()], cancellationToken))
            .ToDictionary(g => g.Id);
        var inviters = (await users.GetManyAsync([.. open.Select(i => i.InvitedById).OfType<Guid>().Distinct()], cancellationToken))
            .ToDictionary(u => u.Id);

        return
        [
            .. open
                // An invitation to a group the user already joined some other way is of no use to them
                .Where(i => groupsById.TryGetValue(i.GroupId, out var g) && !g.IsMember(me.Id))
                .Select(i => new MyInvitationResponse(
                    i.Id,
                    new InvitationGroupResponse(i.GroupId, groupsById[i.GroupId].Name),
                    i.InvitedById is { } by ? inviters.GetValueOrDefault(by)?.Name : null,
                    i.ExpiresAt)),
        ];
    }
}

using Peary.Application.Common;
using Peary.Domain.Groups;

namespace Peary.Application.Groups;

public sealed record GroupResponse(
    Guid GroupId,
    string Name,
    string TimeZone,
    string MyRole,
    IReadOnlyList<MemberResponse> Members,
    DateTime CreatedAt);

public sealed record MemberResponse(
    Guid UserId,
    string? Name,
    string? Email,
    string Role,
    bool SharesShifts,
    bool SharesLocation,
    DateTime JoinedAt);

/// <summary>Builds the group object of the contract, as one of its members sees it.</summary>
public sealed class GroupResponseBuilder(IUserRepository users)
{
    public async Task<GroupResponse> BuildAsync(Group group, Guid viewerId, CancellationToken cancellationToken)
    {
        var people = (await users.GetManyAsync([.. group.Members.Select(m => m.UserId)], cancellationToken))
            .ToDictionary(u => u.Id);

        var members = group.Members
            .OrderBy(m => m.JoinedAt)
            .ThenBy(m => m.UserId)
            .Select(m =>
            {
                var user = people.GetValueOrDefault(m.UserId);
                return new MemberResponse(
                    m.UserId,
                    user?.Name,
                    user?.Email,
                    GroupRoles.ToContract(m.Role),
                    m.SharesShifts,
                    m.SharesLocation,
                    m.JoinedAt);
            })
            .ToList();

        var viewer = group.FindMember(viewerId)
            ?? throw new InvalidOperationException($"User {viewerId} is not a member of group {group.Id}.");

        return new GroupResponse(
            group.Id, group.Name, group.TimeZone, GroupRoles.ToContract(viewer.Role), members, group.CreatedAt);
    }
}

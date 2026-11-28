using Peary.Domain.Groups;

namespace Peary.Application.Groups;

/// <summary>Roles as the contract spells them: <c>admin</c> and <c>member</c>.</summary>
public static class GroupRoles
{
    public const string Admin = "admin";
    public const string Member = "member";

    public static string ToContract(GroupRole role) => role == GroupRole.Admin ? Admin : Member;

    public static GroupRole? Parse(string? role) => role switch
    {
        Admin => GroupRole.Admin,
        Member => GroupRole.Member,
        _ => null,
    };
}

namespace Peary.Domain.Groups;

/// <summary>A user's membership in a group, with their role (ADR 0002).</summary>
public sealed class GroupMember
{
    internal GroupMember(Guid groupId, Guid userId, GroupRole role, DateTime joinedAt)
    {
        GroupId = groupId;
        UserId = userId;
        Role = role;
        JoinedAt = joinedAt;
    }

    public Guid GroupId { get; private set; }

    public Guid UserId { get; private set; }

    public GroupRole Role { get; internal set; }

    public DateTime JoinedAt { get; private set; }

    public bool IsAdmin => Role == GroupRole.Admin;
}

namespace Peary.Domain.Groups;

/// <summary>A user's membership in a group, with their role (ADR 0002) and their settings in it.</summary>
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

    /// <summary>
    /// Whether this member shares their work shifts with this group (ADR 0004). Off by default; only the member
    /// changes it.
    /// </summary>
    public bool SharesShifts { get; internal set; }

    /// <summary>
    /// Whether this member shares their last known position with this group (ADR 0011). Off by default; only the
    /// member changes it.
    /// </summary>
    public bool SharesLocation { get; internal set; }

    public bool IsAdmin => Role == GroupRole.Admin;
}

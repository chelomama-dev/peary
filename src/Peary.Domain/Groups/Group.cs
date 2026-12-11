using Peary.Domain.Common;

namespace Peary.Domain.Groups;

/// <summary>
/// The tenant (ADR 0002): a family, a shared flat... Owns its memberships and keeps the rule that a group with
/// members always has an admin.
/// </summary>
public sealed class Group
{
    public const int NameMaxLength = 60;

    private readonly List<GroupMember> _members = [];

    private Group(Guid id, string name, string timeZone, DateTime createdAt)
    {
        Id = id;
        Name = name;
        TimeZone = timeZone;
        CreatedAt = createdAt;
    }

    public Guid Id { get; private set; }

    public string Name { get; private set; }

    /// <summary>IANA name (<see cref="GroupTimeZone"/>).</summary>
    public string TimeZone { get; private set; }

    public DateTime CreatedAt { get; private set; }

    public IReadOnlyList<GroupMember> Members => _members;

    /// <summary>A new group whose creator is its first admin.</summary>
    public static Group Create(string name, string timeZone, Guid creatorId, DateTime now)
    {
        var group = new Group(Guid.CreateVersion7(), CheckName(name), CheckTimeZone(timeZone), now);
        group._members.Add(new GroupMember(group.Id, creatorId, GroupRole.Admin, now));
        return group;
    }

    public void Rename(string name) => Name = CheckName(name);

    public void ChangeTimeZone(string timeZone) => TimeZone = CheckTimeZone(timeZone);

    public GroupMember? FindMember(Guid userId) => _members.Find(m => m.UserId == userId);

    public bool IsMember(Guid userId) => FindMember(userId) is not null;

    /// <summary>Adds a member (role <see cref="GroupRole.Member"/>). Joining twice changes nothing.</summary>
    public GroupMember AddMember(Guid userId, DateTime now)
    {
        if (FindMember(userId) is { } existing)
        {
            return existing;
        }

        var member = new GroupMember(Id, userId, GroupRole.Member, now);
        _members.Add(member);
        return member;
    }

    /// <exception cref="DomainException">The group would be left with no admin.</exception>
    public void ChangeRole(Guid userId, GroupRole role)
    {
        var member = FindMember(userId) ?? throw new InvalidOperationException($"User {userId} is not a member.");
        if (member.Role == role)
        {
            return;
        }

        if (member.IsAdmin && AdminCount == 1)
        {
            throw new DomainException(
                "El grupo se quedaría sin administradores. Haz administrador a otra persona antes.");
        }

        member.Role = role;
    }

    /// <summary>The member's own choice of sharing their work shifts with this group (ADR 0004).</summary>
    public void ShareShifts(Guid userId, bool share)
    {
        var member = FindMember(userId) ?? throw new InvalidOperationException($"User {userId} is not a member.");
        member.SharesShifts = share;
    }

    /// <summary>The member's own choice of sharing their location with this group (ADR 0011).</summary>
    public void ShareLocation(Guid userId, bool share)
    {
        var member = FindMember(userId) ?? throw new InvalidOperationException($"User {userId} is not a member.");
        member.SharesLocation = share;
    }

    /// <summary>
    /// Takes a member out of the group. Returns true when nobody is left, and then the caller must delete the group
    /// and all its data.
    /// </summary>
    /// <exception cref="DomainException">They are the last admin and other members remain.</exception>
    public bool RemoveMember(Guid userId)
    {
        var member = FindMember(userId) ?? throw new InvalidOperationException($"User {userId} is not a member.");
        if (member.IsAdmin && AdminCount == 1 && _members.Count > 1)
        {
            throw new DomainException(
                "Eres la última persona administradora del grupo. Haz administrador a otra persona antes de salir.");
        }

        return Remove(member);
    }

    /// <summary>
    /// Takes out a member whose account is being deleted (ADR 0007). Unlike <see cref="RemoveMember"/> it never
    /// refuses: if they were the last admin and others remain, the member who joined first becomes admin (on a tie,
    /// the lowest user ID). Returns true when nobody is left, and then the caller must delete the group and all its
    /// data.
    /// </summary>
    public bool RemoveDeletedAccount(Guid userId)
    {
        var member = FindMember(userId) ?? throw new InvalidOperationException($"User {userId} is not a member.");
        if (member.IsAdmin && AdminCount == 1 && _members.Count > 1)
        {
            var successor = _members
                .Where(m => m != member)
                .OrderBy(m => m.JoinedAt)
                .ThenBy(m => m.UserId)
                .First();
            successor.Role = GroupRole.Admin;
        }

        return Remove(member);
    }

    private bool Remove(GroupMember member)
    {
        _members.Remove(member);
        return _members.Count == 0;
    }

    private int AdminCount => _members.Count(m => m.IsAdmin);

    private static string CheckName(string name)
    {
        var trimmed = name?.Trim();
        if (string.IsNullOrEmpty(trimmed) || trimmed.Length > NameMaxLength)
        {
            throw new ArgumentException($"A group name has 1 to {NameMaxLength} characters.", nameof(name));
        }

        return trimmed;
    }

    private static string CheckTimeZone(string timeZone) =>
        GroupTimeZone.IsValid(timeZone)
            ? timeZone
            : throw new ArgumentException($"'{timeZone}' is not an IANA time zone.", nameof(timeZone));
}

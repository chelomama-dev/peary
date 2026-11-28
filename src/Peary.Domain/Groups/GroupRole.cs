namespace Peary.Domain.Groups;

/// <summary>Admins manage the group and its members; everyone does everything else (ADR 0002).</summary>
public enum GroupRole
{
    Member,
    Admin,
}

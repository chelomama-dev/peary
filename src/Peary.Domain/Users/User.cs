namespace Peary.Domain.Users;

/// <summary>
/// Someone who signed in to Peary. The identity is Entra's (ADR 0001): <see cref="Id"/> is the token's <c>oid</c>,
/// and the name and email are a copy of the token's claims, refreshed by <c>GET /api/me</c>.
/// </summary>
public sealed class User
{
    public const int NameMaxLength = 256;
    public const int EmailMaxLength = 320;

    private User(Guid id, string? name, string? email, DateTime createdAt)
    {
        Id = id;
        Name = name;
        Email = email;
        CreatedAt = createdAt;
    }

    /// <summary>The <c>oid</c> claim: the same in every group the user belongs to.</summary>
    public Guid Id { get; private set; }

    public string? Name { get; private set; }

    /// <summary>Trimmed and lowercased, like invitation addresses, so they compare as plain strings.</summary>
    public string? Email { get; private set; }

    public DateTime CreatedAt { get; private set; }

    public static User Create(Guid id, string? name, string? email, DateTime now)
    {
        if (id == Guid.Empty)
        {
            throw new ArgumentException("A user needs an id.", nameof(id));
        }

        return new User(id, NormalizeName(name), EmailAddress.Normalize(email), now);
    }

    /// <summary>Copies the token's name and email. Returns whether anything changed.</summary>
    public bool UpdateProfile(string? name, string? email)
    {
        var newName = NormalizeName(name);
        var newEmail = EmailAddress.Normalize(email);
        if (newName == Name && newEmail == Email)
        {
            return false;
        }

        Name = newName;
        Email = newEmail;
        return true;
    }

    private static string? NormalizeName(string? name)
    {
        var trimmed = name?.Trim();
        if (string.IsNullOrEmpty(trimmed))
        {
            return null;
        }

        return trimmed.Length <= NameMaxLength ? trimmed : trimmed[..NameMaxLength];
    }
}

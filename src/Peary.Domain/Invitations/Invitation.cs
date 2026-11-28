using Peary.Domain.Users;

namespace Peary.Domain.Invitations;

/// <summary>
/// An open invitation to join a group, tied to an email address (ADR 0002). It has no secret: whoever signs in with
/// that verified address can accept or decline it. Accepting, declining or cancelling deletes it, so only open
/// (possibly expired) invitations are stored.
/// </summary>
public sealed class Invitation
{
    public static readonly TimeSpan Lifetime = TimeSpan.FromDays(7);

    private Invitation(Guid id, Guid groupId, string email, Guid? invitedById, DateTime createdAt, DateTime expiresAt)
    {
        Id = id;
        GroupId = groupId;
        Email = email;
        InvitedById = invitedById;
        CreatedAt = createdAt;
        ExpiresAt = expiresAt;
    }

    public Guid Id { get; private set; }

    public Guid GroupId { get; private set; }

    /// <summary>Trimmed and lowercased.</summary>
    public string Email { get; private set; }

    /// <summary>
    /// The admin who sent it, or renewed it last. Null once that user's account is deleted: the invitation stays
    /// valid, it just no longer says who sent it.
    /// </summary>
    public Guid? InvitedById { get; private set; }

    public DateTime CreatedAt { get; private set; }

    public DateTime ExpiresAt { get; private set; }

    public static Invitation Create(Guid groupId, string email, Guid invitedById, DateTime now)
    {
        if (!EmailAddress.IsValid(email))
        {
            throw new ArgumentException($"'{email}' is not a valid email address.", nameof(email));
        }

        return new Invitation(
            Guid.CreateVersion7(), groupId, EmailAddress.Normalize(email)!, invitedById, now, now + Lifetime);
    }

    public bool IsExpired(DateTime now) => now >= ExpiresAt;

    /// <summary>Whether it was sent to this address (compared normalized).</summary>
    public bool IsFor(string? email) => EmailAddress.Normalize(email) == Email;

    /// <summary>
    /// Inviting the same address again while this one is open: 7 more days from now. An expired one isn't renewed
    /// but replaced by a new invitation, with a new ID (docs/api.md).
    /// </summary>
    /// <exception cref="InvalidOperationException">It has expired.</exception>
    public void Renew(Guid invitedById, DateTime now)
    {
        if (IsExpired(now))
        {
            throw new InvalidOperationException($"Invitation {Id} has expired: replace it instead of renewing it.");
        }

        InvitedById = invitedById;
        ExpiresAt = now + Lifetime;
    }
}

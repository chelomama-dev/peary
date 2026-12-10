namespace Peary.Domain.Users;

/// <summary>
/// A deleted account (ADR 0007). Stored in the same transaction as the deletion, so deleting its Entra External ID
/// user can't be lost. Once Entra confirms it stays <see cref="KeptAfterIdentityDeletion"/> more, so that a token
/// issued before can't create the user again. It keeps only the <c>oid</c>.
/// </summary>
public sealed class PendingIdentityDeletion
{
    /// <summary>
    /// Longer than any access token lives: 60 to 90 minutes by default, 1 day at most with a lifetime policy, 28 hours
    /// in a CAE session (Microsoft docs, checked 2026-12-10).
    /// </summary>
    public static readonly TimeSpan KeptAfterIdentityDeletion = TimeSpan.FromDays(2);

    private PendingIdentityDeletion(Guid userId, DateTime requestedAt)
    {
        UserId = userId;
        RequestedAt = requestedAt;
    }

    /// <summary>The <c>oid</c> of the deleted user.</summary>
    public Guid UserId { get; private set; }

    public DateTime RequestedAt { get; private set; }

    /// <summary>How many times deleting it in Entra has failed so far.</summary>
    public int Attempts { get; private set; }

    public DateTime? LastAttemptAt { get; private set; }

    /// <summary>When Entra confirmed the user is gone, or null while it is still to be deleted there.</summary>
    public DateTime? IdentityDeletedAt { get; private set; }

    public static PendingIdentityDeletion Create(Guid userId, DateTime now)
    {
        if (userId == Guid.Empty)
        {
            throw new ArgumentException("A pending identity deletion needs a user id.", nameof(userId));
        }

        return new PendingIdentityDeletion(userId, now);
    }

    public void MarkIdentityDeleted(DateTime now) => IdentityDeletedAt ??= now;

    public void RecordFailedAttempt(DateTime now)
    {
        Attempts++;
        LastAttemptAt = now;
    }
}

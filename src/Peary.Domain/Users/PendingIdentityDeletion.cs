namespace Peary.Domain.Users;

/// <summary>
/// A deleted account whose Entra External ID user is still to be deleted (ADR 0007). Stored in the same transaction
/// as the deletion, so it can't be lost, and removed once Entra confirms. It keeps only the <c>oid</c>.
/// </summary>
public sealed class PendingIdentityDeletion
{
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

    public static PendingIdentityDeletion Create(Guid userId, DateTime now)
    {
        if (userId == Guid.Empty)
        {
            throw new ArgumentException("A pending identity deletion needs a user id.", nameof(userId));
        }

        return new PendingIdentityDeletion(userId, now);
    }

    public void RecordFailedAttempt(DateTime now)
    {
        Attempts++;
        LastAttemptAt = now;
    }
}

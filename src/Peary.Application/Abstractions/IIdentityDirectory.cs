namespace Peary.Application.Abstractions;

public enum IdentityDeletionResult
{
    /// <summary>The user is gone from the directory for good, or was already.</summary>
    Deleted,

    /// <summary>The host has no access to the directory: nothing was tried.</summary>
    NotConfigured,

    /// <summary>It didn't work this time; worth trying again later.</summary>
    Failed,
}

/// <summary>The sign-in directory (Entra External ID, ADR 0001) where the users' accounts live.</summary>
public interface IIdentityDirectory
{
    /// <summary>
    /// Deletes the user and then purges it from the deleted items, so it can't be restored (ADR 0007). A user that
    /// isn't there counts as <see cref="IdentityDeletionResult.Deleted"/>. Never throws for a failure of the directory.
    /// </summary>
    Task<IdentityDeletionResult> DeleteUserAsync(Guid userId, CancellationToken cancellationToken);
}

using Peary.Domain.Locations;

namespace Peary.Application.Locations;

/// <summary>
/// Users' last known positions (ADR 0011). A user's own under <c>/api/me</c>; a group's only through its memberships
/// that share them, never by user alone.
/// </summary>
public interface ILocationRepository
{
    /// <summary>The user's position, to change it, or null if there is none.</summary>
    Task<UserLocation?> GetAsync(Guid userId, CancellationToken cancellationToken);

    void Add(UserLocation location);

    /// <summary>Whether the user shares their location with at least one group.</summary>
    Task<bool> SharesWithAnyGroupAsync(Guid userId, CancellationToken cancellationToken);

    /// <summary>
    /// Deletes the user's position, right away, if they share it with no group any more: in one statement, so it can't
    /// miss a share turned on meanwhile. Returns whether one was deleted.
    /// </summary>
    Task<bool> DeleteIfSharedWithNoGroupAsync(Guid userId, CancellationToken cancellationToken);

    /// <summary>Deletes the user's position, right away, if there is one.</summary>
    Task DeleteAsync(Guid userId, CancellationToken cancellationToken);

    /// <summary>
    /// The positions captured at or after <paramref name="capturedSince"/> of the members of this group who share
    /// their location with it, read-only. Starts from the group's memberships with <c>SharesLocation</c>.
    /// </summary>
    Task<IReadOnlyList<UserLocation>> ListSharedWithGroupAsync(
        Guid groupId, DateTime capturedSince, CancellationToken cancellationToken);

    /// <summary>Deletes, right away, every position captured before <paramref name="cutoff"/>. Returns how many.</summary>
    Task<int> DeleteCapturedBeforeAsync(DateTime cutoff, CancellationToken cancellationToken);
}

/// <summary>
/// Asks these users' phones for a fresh position (the <c>locationRequest</c> push). Best effort: it never throws, and
/// it gives up when <c>cancellationToken</c> or its own time limit runs out.
/// </summary>
public interface ILocationRequester
{
    Task RequestAsync(IReadOnlyCollection<Guid> userIds, CancellationToken cancellationToken);
}

/// <summary>Without push notifications nothing can be asked.</summary>
internal sealed class NoLocationRequests : ILocationRequester
{
    public Task RequestAsync(IReadOnlyCollection<Guid> userIds, CancellationToken cancellationToken) =>
        Task.CompletedTask;
}

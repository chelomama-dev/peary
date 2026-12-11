namespace Peary.Application.Locations;

/// <summary>What stopping sharing does to the position, however it stops (ADR 0011).</summary>
internal static class LocationSharing
{
    /// <summary>
    /// Deletes the user's position if they no longer share it with any group. Run after the save that turned a share
    /// off or took a membership away: once that is committed, a position stored in between is caught here, and one
    /// stored after it is caught by <c>PUT /api/me/location</c>'s own check after its save.
    /// </summary>
    public static Task StoppedSharingAsync(
        this ILocationRepository locations, Guid userId, CancellationToken cancellationToken) =>
        locations.DeleteIfSharedWithNoGroupAsync(userId, cancellationToken);
}

using System.Globalization;
using Peary.Application.Abstractions;
using Peary.Application.Common;
using Peary.Application.Groups;
using Peary.Domain.Locations;

namespace Peary.Application.Locations;

/// <summary>
/// <c>PUT /api/me/location</c>: stores the caller's last position, only while they share it with some group, and never
/// over a newer one (ADR 0011).
/// </summary>
public sealed class PutMyLocationHandler(
    ICurrentUser currentUser, ILocationRepository locations, IUnitOfWork unitOfWork, TimeProvider time)
{
    public async Task<PutLocationResponse> HandleAsync(PutLocationRequest request, CancellationToken cancellationToken)
    {
        var now = time.UtcNow();
        var (position, capturedAt) = Validate(request, now);
        var userId = currentUser.ObjectId;

        if (!await locations.SharesWithAnyGroupAsync(userId, cancellationToken))
        {
            // Nothing is kept for someone who shares with no group; a row left by a race goes now
            await locations.DeleteIfSharedWithNoGroupAsync(userId, cancellationToken);
            return new PutLocationResponse(Sharing: false);
        }

        var location = await locations.GetAsync(userId, cancellationToken);
        if (location is null)
        {
            locations.Add(UserLocation.Create(userId, position, capturedAt, now));
        }
        else
        {
            // An older fix (a late background run) is ignored, and still answers 200
            location.Update(position, capturedAt, now);
        }

        await unitOfWork.SaveChangesAsync(cancellationToken);

        // The last share may have been turned off while this was saving (LocationSharing)
        var deleted = await locations.DeleteIfSharedWithNoGroupAsync(userId, cancellationToken);
        return new PutLocationResponse(Sharing: !deleted);
    }

    private static (Position Position, DateTime CapturedAt) Validate(PutLocationRequest request, DateTime now)
    {
        var validation = new Validation();
        var latitude = Required(validation, request.Latitude, "latitude", -90, 90);
        var longitude = Required(validation, request.Longitude, "longitude", -180, 180);
        var accuracy = Required(validation, request.Accuracy, "accuracy", 0, Position.MaxAccuracy);

        var capturedAt = default(DateTime);
        _ = validation.Passes(request.CapturedAt is not null, "capturedAt", "'capturedAt' is required.")
            && validation.Passes(
                TryParseInstant(request.CapturedAt!, out capturedAt),
                "capturedAt",
                "'capturedAt' must be a UTC timestamp such as '2026-12-11T17:46:00Z'.")
            && validation.Passes(
                UserLocation.IsAcceptableCaptureTime(capturedAt, now),
                "capturedAt",
                $"'capturedAt' can be at most {UserLocation.MaxClockSkew.TotalMinutes:0} minutes in the future.");
        validation.ThrowIfInvalid();

        return (new Position(latitude, longitude, accuracy), capturedAt);
    }

    private static double Required(Validation validation, double? value, string field, double min, double max)
    {
        _ = validation.Passes(value is not null, field, $"'{field}' is required.")
            && validation.Passes(
                value is { } v && v >= min && v <= max,
                field,
                $"'{field}' must be between {min.ToString(CultureInfo.InvariantCulture)} and "
                + $"{max.ToString(CultureInfo.InvariantCulture)}.");
        return value ?? 0;
    }

    // An instant: it must say its offset ("Z" or "+01:00"), as a time without one could be any
    private static bool TryParseInstant(string value, out DateTime utc)
    {
        if (DateTime.TryParse(value, CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out var parsed)
            && parsed.Kind != DateTimeKind.Unspecified)
        {
            utc = parsed.ToUniversalTime();
            return true;
        }

        utc = default;
        return false;
    }
}

/// <summary><c>DELETE /api/me/location</c>: the caller's position goes, if there was one.</summary>
public sealed class DeleteMyLocationHandler(ICurrentUser currentUser, ILocationRepository locations)
{
    public Task HandleAsync(CancellationToken cancellationToken) =>
        locations.DeleteAsync(currentUser.ObjectId, cancellationToken);
}

/// <summary>
/// <c>GET /api/groups/{groupId}/locations</c>: the last position, from the last 24 hours, of the members who share it
/// with the group, in the order of the group object (ADR 0011).
/// </summary>
public sealed class ListGroupLocationsHandler(
    GroupContext context,
    IGroupRepository groups,
    ILocationRepository locations,
    IUserRepository users,
    TimeProvider time)
{
    public async Task<GroupLocationsResponse> HandleAsync(CancellationToken cancellationToken)
    {
        var group = await groups.ReadAsync(context.GroupId, cancellationToken)
            ?? throw new NotFoundException($"Group {context.GroupId} was not found.");
        var sharing = group.Members
            .Where(m => m.SharesLocation)
            .OrderBy(m => m.JoinedAt)
            .ThenBy(m => m.UserId)
            .ToList();
        if (sharing.Count == 0)
        {
            return new GroupLocationsResponse([]);
        }

        var positions = (await locations.ListSharedWithGroupAsync(
                context.GroupId, time.UtcNow() - UserLocation.Lifetime, cancellationToken))
            .ToDictionary(l => l.UserId);
        var names = await users.GetNamesAsync([.. sharing.Select(m => m.UserId)], cancellationToken);

        return new GroupLocationsResponse(
        [
            // Only through the memberships that share (the query starts from them too); a member with no recent
            // position isn't listed
            .. sharing
                .Where(m => positions.ContainsKey(m.UserId))
                .Select(m =>
                {
                    var p = positions[m.UserId];
                    return new MemberLocationResponse(
                        m.UserId, names.GetValueOrDefault(m.UserId), p.Latitude, p.Longitude, p.Accuracy,
                        p.CapturedAt);
                }),
        ]);
    }
}

/// <summary>
/// <c>POST /api/groups/{groupId}/locations/refresh</c>: asks the phones of the other members who share their location
/// with the group, and whose position is missing or older than <see cref="FreshFor"/>, for a new one. At most one ask
/// per member every <see cref="LocationRequestThrottle.Interval"/>, whoever asks.
/// </summary>
public sealed class RequestFreshLocationsHandler(
    GroupContext context,
    IGroupRepository groups,
    ILocationRepository locations,
    LocationRequestThrottle throttle,
    ILocationRequester requester,
    TimeProvider time)
{
    public static readonly TimeSpan FreshFor = TimeSpan.FromMinutes(5);

    public async Task HandleAsync(CancellationToken cancellationToken)
    {
        var group = await groups.ReadAsync(context.GroupId, cancellationToken)
            ?? throw new NotFoundException($"Group {context.GroupId} was not found.");
        var others = group.Members
            .Where(m => m.SharesLocation && m.UserId != context.UserId)
            .Select(m => m.UserId)
            .ToList();
        if (others.Count == 0)
        {
            return;
        }

        var now = time.UtcNow();
        var fresh = (await locations.ListSharedWithGroupAsync(context.GroupId, now - FreshFor, cancellationToken))
            .Select(l => l.UserId)
            .ToHashSet();
        var toAsk = others.Where(u => !fresh.Contains(u) && throttle.TryAcquire(u, now)).ToList();
        if (toAsk.Count > 0)
        {
            await requester.RequestAsync(toAsk, cancellationToken);
        }
    }
}

/// <summary>
/// Deletes the positions not updated for <see cref="UserLocation.Lifetime"/> (ADR 0011). Run in the background, not by a
/// request; the reads leave them out anyway.
/// </summary>
public sealed class PurgeStaleLocationsHandler(ILocationRepository locations)
{
    /// <returns>How many were deleted.</returns>
    public Task<int> HandleAsync(DateTime now, CancellationToken cancellationToken) =>
        locations.DeleteCapturedBeforeAsync(now - UserLocation.Lifetime, cancellationToken);
}

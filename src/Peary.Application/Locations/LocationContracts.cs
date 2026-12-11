namespace Peary.Application.Locations;

/// <summary>
/// The body of <c>PUT /api/me/location</c>. Nullable so a missing field is a 400 on that field, not a zero;
/// <c>capturedAt</c> is text so a malformed one is one too.
/// </summary>
public sealed record PutLocationRequest(double? Latitude, double? Longitude, double? Accuracy, string? CapturedAt);

/// <param name="Sharing">False: the user shares with no group, nothing was stored and the app stops sending.</param>
public sealed record PutLocationResponse(bool Sharing);

public sealed record GroupLocationsResponse(IReadOnlyList<MemberLocationResponse> Members);

public sealed record MemberLocationResponse(
    Guid UserId, string? Name, double Latitude, double Longitude, double Accuracy, DateTime CapturedAt);

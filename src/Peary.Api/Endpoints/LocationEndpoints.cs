using Peary.Application.Locations;

namespace Peary.Api.Endpoints;

/// <summary>
/// docs/api.md, "My location", "The group's locations" and "Ask for fresh locations". The position belongs to the user
/// and lives under <c>/api/me</c>; a group reads it only through the memberships that share it (ADR 0011).
/// </summary>
internal static class LocationEndpoints
{
    /// <param name="api">The <c>/api</c> route group.</param>
    /// <param name="group">The <c>/api/groups/{groupId}</c> route group, which already checks membership.</param>
    public static IEndpointRouteBuilder MapLocationEndpoints(this IEndpointRouteBuilder api, RouteGroupBuilder group)
    {
        var mine = api.MapGroup("/me/location").WithTags("Location");

        mine.MapPut("", (PutLocationRequest request, PutMyLocationHandler handler, CancellationToken ct) =>
            handler.HandleAsync(request, ct));

        mine.MapDelete("", async (DeleteMyLocationHandler handler, CancellationToken ct) =>
        {
            await handler.HandleAsync(ct);
            return TypedResults.NoContent();
        });

        var ofGroup = group.MapGroup("/locations").WithTags("Location");

        ofGroup.MapGet("", (ListGroupLocationsHandler handler, CancellationToken ct) => handler.HandleAsync(ct));

        ofGroup.MapPost("/refresh", async (RequestFreshLocationsHandler handler, CancellationToken ct) =>
        {
            await handler.HandleAsync(ct);
            return TypedResults.Accepted((string?)null);
        });

        return api;
    }
}

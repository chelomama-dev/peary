using Peary.Api.Common;
using Peary.Application.Maps;

namespace Peary.Api.Endpoints;

/// <summary>
/// docs/api.md, "Maps": the base map from Azure Maps through the API (ADR 0012), for members of a group only, rate
/// limited per user.
/// </summary>
internal static class MapEndpoints
{
    /// <summary>The app may keep a tile for a week.</summary>
    public const string TileCacheControl = "private, max-age=604800";

    public static IEndpointRouteBuilder MapMapEndpoints(this IEndpointRouteBuilder api)
    {
        var maps = api.MapGroup("/maps").WithTags("Maps").RequireRateLimiting(MapsRateLimit.PolicyName);

        maps.MapGet("/tiles/{z:int}/{x:int}/{y:int}", async (
            int z, int x, int y, GetMapTileHandler handler, HttpContext http, CancellationToken ct) =>
        {
            var tile = await handler.HandleAsync(z, x, y, ct);
            http.Response.Headers.CacheControl = TileCacheControl;
            return TypedResults.File(tile.Content, tile.ContentType);
        });

        maps.MapGet("/attribution", (
                string? zoom, string? bounds, GetMapAttributionHandler handler, CancellationToken ct) =>
            handler.HandleAsync(zoom, bounds, ct));

        return api;
    }
}

using System.Globalization;
using Peary.Application.Abstractions;
using Peary.Application.Common;

namespace Peary.Application.Maps;

/// <summary>A map tile's image, as the map provider sent it.</summary>
public sealed record MapTile(byte[] Content, string ContentType);

/// <summary>An area in WGS84 degrees: west, south, east, north.</summary>
public readonly record struct MapBounds(double West, double South, double East, double North)
{
    /// <summary>As map APIs take it: <c>west,south,east,north</c>.</summary>
    public override string ToString() => string.Join(
        ',', new[] { West, South, East, North }.Select(v => v.ToString("R", CultureInfo.InvariantCulture)));
}

public sealed record MapAttributionResponse(IReadOnlyList<string> Copyrights);

/// <summary>The base map (ADR 0012): Azure Maps, through the API, so no map credential reaches the app.</summary>
public interface IMapTiles
{
    /// <exception cref="MapsUnavailableException">Not configured, or the provider didn't answer as expected.</exception>
    Task<MapTile> GetTileAsync(int zoom, int x, int y, CancellationToken cancellationToken);

    /// <summary>The copyright lines the map must show for this area, as plain text.</summary>
    /// <exception cref="MapsUnavailableException">Not configured, or the provider didn't answer as expected.</exception>
    Task<IReadOnlyList<string>> GetAttributionAsync(int zoom, MapBounds bounds, CancellationToken cancellationToken);
}

/// <summary>The map provider isn't configured or didn't answer as expected. The API answers 503.</summary>
public sealed class MapsUnavailableException(string message, Exception? innerException = null)
    : Exception(message, innerException);

/// <summary>
/// Who may use the maps (ADR 0012): only users who belong to a group, to keep the free tier for the families.
/// </summary>
public sealed class MapAccess(ICurrentUser currentUser, IGroupRepository groups)
{
    public const int MaxZoom = 20;

    /// <exception cref="ForbiddenException">The caller belongs to no group.</exception>
    public async Task EnsureAsync(CancellationToken cancellationToken)
    {
        if (!await groups.BelongsToAnyGroupAsync(currentUser.ObjectId, cancellationToken))
        {
            throw new ForbiddenException("The map is only for members of a group.");
        }
    }
}

/// <summary><c>GET /api/maps/tiles/{z}/{x}/{y}</c>: a 256 px tile, XYZ scheme, <c>z</c> from 0 to 20.</summary>
public sealed class GetMapTileHandler(MapAccess access, IMapTiles tiles)
{
    public async Task<MapTile> HandleAsync(int z, int x, int y, CancellationToken cancellationToken)
    {
        var validation = new Validation();
        if (validation.Passes(z is >= 0 and <= MapAccess.MaxZoom, "z", $"'z' is 0 to {MapAccess.MaxZoom}."))
        {
            var max = (1 << z) - 1;
            validation.Check(x >= 0 && x <= max, "x", $"'x' is 0 to {max} at zoom {z}.");
            validation.Check(y >= 0 && y <= max, "y", $"'y' is 0 to {max} at zoom {z}.");
        }

        validation.ThrowIfInvalid();

        await access.EnsureAsync(cancellationToken);
        return await tiles.GetTileAsync(z, x, y, cancellationToken);
    }
}

/// <summary>
/// <c>GET /api/maps/attribution?zoom=12&amp;bounds=west,south,east,north</c>: the copyright text the map must show.
/// </summary>
public sealed class GetMapAttributionHandler(MapAccess access, IMapTiles tiles)
{
    public async Task<MapAttributionResponse> HandleAsync(
        string? zoom, string? bounds, CancellationToken cancellationToken)
    {
        var validation = new Validation();
        var level = 0;
        _ = validation.Passes(zoom is not null, "zoom", "'zoom' is required.")
            && validation.Passes(
                int.TryParse(zoom, NumberStyles.None, CultureInfo.InvariantCulture, out level)
                && level <= MapAccess.MaxZoom,
                "zoom",
                $"'zoom' is 0 to {MapAccess.MaxZoom}.");

        MapBounds area = default;
        _ = validation.Passes(bounds is not null, "bounds", "'bounds' is required.")
            && validation.Passes(
                TryParseBounds(bounds!, out area),
                "bounds",
                "'bounds' is west,south,east,north in degrees, south not above north.");
        validation.ThrowIfInvalid();

        await access.EnsureAsync(cancellationToken);
        return new MapAttributionResponse(await tiles.GetAttributionAsync(level, area, cancellationToken));
    }

    private static bool TryParseBounds(string value, out MapBounds bounds)
    {
        bounds = default;
        var parts = value.Split(',');
        if (parts.Length != 4)
        {
            return false;
        }

        var numbers = new double[4];
        for (var i = 0; i < 4; i++)
        {
            if (!double.TryParse(
                    parts[i].Trim(), NumberStyles.Float, CultureInfo.InvariantCulture, out numbers[i])
                || !double.IsFinite(numbers[i]))
            {
                return false;
            }
        }

        var (west, south, east, north) = (numbers[0], numbers[1], numbers[2], numbers[3]);
        // West may be east of east: an area across the antimeridian
        if (west is < -180 or > 180 || east is < -180 or > 180
            || south is < -90 or > 90 || north is < -90 or > 90
            || south > north)
        {
            return false;
        }

        bounds = new MapBounds(west, south, east, north);
        return true;
    }
}

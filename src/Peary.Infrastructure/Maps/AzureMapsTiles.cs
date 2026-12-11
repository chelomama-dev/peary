using System.Globalization;
using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.RegularExpressions;
using Azure.Core;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using Peary.Application.Maps;

namespace Peary.Infrastructure.Maps;

/// <summary>
/// Azure Maps Render v2 (ADR 0012): raster tiles of <c>microsoft.base.road</c>, 256 px, and their attribution, with an
/// Entra token and the account's client ID. Keeps tiles in a bounded in-memory cache: the same streets are asked for
/// again and again, and each one Azure serves counts against the free tier.
/// </summary>
/// <remarks>
/// Checked on 2026-12-11 (learn.microsoft.com, Render REST API 2024-04-01): Get Map Tile is
/// <c>GET /map/tile?api-version=2024-04-01&amp;tilesetId=&amp;zoom=&amp;x=&amp;y=&amp;tileSize=256</c>, Get Map
/// Attribution is <c>GET /map/attribution?api-version=2024-04-01&amp;tilesetId=&amp;zoom=&amp;bounds=w,s,e,n</c> and
/// answers <c>{ "copyrights": [...] }</c> with HTML in each line; Entra auth is a bearer token for
/// <c>https://atlas.microsoft.com/.default</c> plus <c>x-ms-client-id</c>.
/// </remarks>
internal sealed partial class AzureMapsTiles(
    IHttpClientFactory httpClients,
    [FromKeyedServices(AzureMapsSetup.CredentialKey)] TokenCredential credential,
    AzureMapsOptions options,
    TimeProvider time,
    ILogger<AzureMapsTiles> logger) : IMapTiles, IDisposable
{
    public const string ApiVersion = "2024-04-01";
    public const string TilesetId = "microsoft.base.road";
    public const string Scope = "https://atlas.microsoft.com/.default";

    /// <summary>What the cache may hold, in bytes: about 2,000 road tiles.</summary>
    public const long CacheSizeLimit = 64 * 1024 * 1024;

    /// <summary>As long as the app is told it may keep a tile.</summary>
    public static readonly TimeSpan TileLifetime = TimeSpan.FromDays(7);

    private static readonly TimeSpan AttributionLifetime = TimeSpan.FromDays(1);

    // A token is renewed this long before it expires
    private static readonly TimeSpan TokenMargin = TimeSpan.FromMinutes(5);

    private readonly MemoryCache _cache = new(new MemoryCacheOptions { SizeLimit = CacheSizeLimit });
    private readonly SemaphoreSlim _tokenLock = new(1, 1);
    // A reference, so a read outside the lock never sees half of a token being written (AccessToken is a struct)
    private CachedToken? _token;

    public async Task<MapTile> GetTileAsync(int zoom, int x, int y, CancellationToken cancellationToken)
    {
        var key = $"tile/{zoom}/{x}/{y}";
        if (_cache.TryGetValue(key, out MapTile? cached))
        {
            return cached!;
        }

        var path = string.Create(
            CultureInfo.InvariantCulture,
            $"map/tile?api-version={ApiVersion}&tilesetId={TilesetId}&zoom={zoom}&x={x}&y={y}&tileSize=256&language=es-ES");
        using var response = await SendAsync(path, cancellationToken);
        var tile = new MapTile(
            await response.Content.ReadAsByteArrayAsync(cancellationToken),
            response.Content.Headers.ContentType?.MediaType ?? "image/png");

        _cache.Set(key, tile, new MemoryCacheEntryOptions
        {
            Size = tile.Content.Length,
            AbsoluteExpirationRelativeToNow = TileLifetime,
        });
        return tile;
    }

    public async Task<IReadOnlyList<string>> GetAttributionAsync(
        int zoom, MapBounds bounds, CancellationToken cancellationToken)
    {
        // A map that pans sends new bounds every time: widened to the next hundredth of a degree, nearby views share
        // the answer (the attribution of a slightly larger area)
        var area = Widen(bounds);
        var key = $"attribution/{zoom}/{area}";
        if (_cache.TryGetValue(key, out IReadOnlyList<string>? cached))
        {
            return cached!;
        }

        var path = string.Create(
            CultureInfo.InvariantCulture,
            $"map/attribution?api-version={ApiVersion}&tilesetId={TilesetId}&zoom={zoom}&bounds={area}");
        using var response = await SendAsync(path, cancellationToken);
        AttributionBody? body;
        try
        {
            body = await response.Content.ReadFromJsonAsync<AttributionBody>(cancellationToken);
        }
        catch (Exception exception) when (exception is System.Text.Json.JsonException or NotSupportedException)
        {
            throw new MapsUnavailableException("Azure Maps answered the attribution with something else.", exception);
        }

        IReadOnlyList<string> copyrights = [.. (body?.Copyrights ?? []).Select(ToText).Where(t => t.Length > 0).Distinct()];
        _cache.Set(key, copyrights, new MemoryCacheEntryOptions
        {
            Size = 64 + copyrights.Sum(c => c.Length * 2),
            AbsoluteExpirationRelativeToNow = AttributionLifetime,
        });
        return copyrights;
    }

    public void Dispose()
    {
        _cache.Dispose();
        _tokenLock.Dispose();
    }

    /// <exception cref="MapsUnavailableException">No token, no answer, or an error status.</exception>
    private async Task<HttpResponseMessage> SendAsync(string path, CancellationToken cancellationToken)
    {
        var token = await GetTokenAsync(cancellationToken);
        using var request = new HttpRequestMessage(HttpMethod.Get, path);
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token);
        request.Headers.Add("x-ms-client-id", options.ClientId);

        HttpResponseMessage response;
        try
        {
            response = await httpClients.CreateClient(AzureMapsSetup.HttpClientName)
                .SendAsync(request, HttpCompletionOption.ResponseContentRead, cancellationToken);
        }
        catch (Exception exception) when (!cancellationToken.IsCancellationRequested
            && exception is HttpRequestException or OperationCanceledException)
        {
            LogNoAnswer(exception.GetType().Name);
            throw new MapsUnavailableException("Azure Maps didn't answer.", exception);
        }

        if (!response.IsSuccessStatusCode)
        {
            var status = response.StatusCode;
            response.Dispose();
            LogRefused((int)status);
            if (status is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)
            {
                // A token Azure Maps refuses now may be fine again after a fresh one (a role just granted)
                _token = null;
            }

            throw new MapsUnavailableException($"Azure Maps answered {(int)status}.");
        }

        return response;
    }

    private async Task<string> GetTokenAsync(CancellationToken cancellationToken)
    {
        // DefaultAzureCredential doesn't cache every kind of credential (az login runs the CLI each time)
        if (Valid(_token) is { } token)
        {
            return token;
        }

        await _tokenLock.WaitAsync(cancellationToken);
        try
        {
            if (Valid(_token) is { } again)
            {
                return again;
            }

            var fresh = await credential.GetTokenAsync(new TokenRequestContext([Scope]), cancellationToken);
            _token = new CachedToken(fresh);
            return fresh.Token;
        }
        catch (Exception exception) when (!cancellationToken.IsCancellationRequested)
        {
            // Only the type: an identity error can describe the environment, and the token must never be logged
            LogNoToken(exception.GetType().Name);
            throw new MapsUnavailableException("No Entra token for Azure Maps.", exception);
        }
        finally
        {
            _tokenLock.Release();
        }
    }

    private string? Valid(CachedToken? token) =>
        token?.Value is { } t && t.ExpiresOn - TokenMargin > time.GetUtcNow() ? t.Token : null;

    private sealed record CachedToken(AccessToken Value);

    private static MapBounds Widen(MapBounds bounds) => new(
        Math.Max(-180, Math.Floor(bounds.West * 100) / 100),
        Math.Max(-90, Math.Floor(bounds.South * 100) / 100),
        Math.Min(180, Math.Ceiling(bounds.East * 100) / 100),
        Math.Min(90, Math.Ceiling(bounds.North * 100) / 100));

    // "<a data-azure-maps-attribution-tileset=...>&copy;2026 TomTom</a>" -> "©2026 TomTom": the app shows text
    private static string ToText(string html) => WebUtility.HtmlDecode(Tags().Replace(html, "")).Trim();

    [GeneratedRegex("<[^>]*>")]
    private static partial Regex Tags();

    [LoggerMessage(LogLevel.Warning, "Azure Maps didn't answer: {ErrorType}.")]
    private partial void LogNoAnswer(string errorType);

    [LoggerMessage(LogLevel.Warning, "Azure Maps answered {Status}.")]
    private partial void LogRefused(int status);

    [LoggerMessage(LogLevel.Error, "Getting an Entra token for Azure Maps failed: {ErrorType}.")]
    private partial void LogNoToken(string errorType);

    private sealed record AttributionBody(IReadOnlyList<string>? Copyrights);
}

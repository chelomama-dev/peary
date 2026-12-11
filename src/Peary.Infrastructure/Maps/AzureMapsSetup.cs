using Azure.Core;
using Azure.Identity;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Peary.Application.Maps;

namespace Peary.Infrastructure.Maps;

/// <summary>
/// Turns the map tiles on (ADR 0012) when <c>AzureMaps:ClientId</c> holds the Azure Maps account's client ID (its
/// <c>uniqueId</c>, not a secret; user secrets locally, an app setting in Azure). The API then calls Azure Maps with an
/// Entra token of its own identity (<see cref="DefaultAzureCredential"/>: the managed identity in Azure, the
/// developer's <c>az login</c> locally), never with a key. Without it the map endpoints answer 503.
/// </summary>
public static class AzureMapsSetup
{
    public const string ClientIdKey = "AzureMaps:ClientId";

    /// <summary>The named <see cref="HttpClient"/> that talks to Azure Maps.</summary>
    public const string HttpClientName = "AzureMaps";

    /// <summary>The key of the <see cref="TokenCredential"/> the API gets Azure Maps tokens with.</summary>
    public const string CredentialKey = "AzureMaps";

    public static readonly Uri Endpoint = new("https://atlas.microsoft.com/");

    public static void AddAzureMaps(this IHostApplicationBuilder builder)
    {
        var clientId = builder.Configuration[ClientIdKey];
        if (string.IsNullOrWhiteSpace(clientId))
        {
            builder.Services.AddSingleton<IMapTiles, NotConfiguredMapTiles>();
            builder.Services.AddHostedService<MapsOffNotice>();
            return;
        }

        builder.Services.AddHttpClient(HttpClientName, client =>
        {
            client.BaseAddress = Endpoint;
            client.Timeout = TimeSpan.FromSeconds(15);
        });
        // A factory, so nothing is built (or asked of the environment) until the first tile
        builder.Services.TryAddKeyedSingleton<TokenCredential>(CredentialKey, (_, _) => new DefaultAzureCredential());
        builder.Services.AddSingleton(new AzureMapsOptions(clientId.Trim()));
        builder.Services.AddSingleton<IMapTiles, AzureMapsTiles>();
    }

    /// <summary>One line at startup, so a missing setting doesn't pass for Azure Maps being down.</summary>
    private sealed class MapsOffNotice(ILogger<MapsOffNotice> logger) : IHostedService
    {
        public Task StartAsync(CancellationToken cancellationToken)
        {
            logger.LogInformation("The map tiles are off: {Setting} is not set.", ClientIdKey);
            return Task.CompletedTask;
        }

        public Task StopAsync(CancellationToken cancellationToken) => Task.CompletedTask;
    }
}

/// <param name="ClientId">The Azure Maps account's client ID, sent as <c>x-ms-client-id</c>.</param>
public sealed record AzureMapsOptions(string ClientId);

internal sealed class NotConfiguredMapTiles : IMapTiles
{
    private static MapsUnavailableException NotConfigured() =>
        new($"Azure Maps isn't configured ({AzureMapsSetup.ClientIdKey}).");

    public Task<MapTile> GetTileAsync(int zoom, int x, int y, CancellationToken cancellationToken) =>
        Task.FromException<MapTile>(NotConfigured());

    public Task<IReadOnlyList<string>> GetAttributionAsync(
        int zoom, MapBounds bounds, CancellationToken cancellationToken) =>
        Task.FromException<IReadOnlyList<string>>(NotConfigured());
}

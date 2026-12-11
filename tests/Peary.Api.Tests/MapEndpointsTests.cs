using System.Net;
using System.Net.Http.Json;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Peary.Api.Tests.Infrastructure;
using Peary.Application.Maps;
using Peary.Infrastructure.Maps;

namespace Peary.Api.Tests;

/// <summary>ADR 0012 and docs/api.md, "Maps": Azure Maps through the API, with a fake Azure Maps behind it.</summary>
[Collection(ApiCollection.Name)]
public class MapEndpointsTests(PearyApiFactory factory)
{
    [Fact]
    public async Task Tile_ComesFromAzureMaps_WithTheTokenAndClientId_AndMayBeCachedAWeek()
    {
        var ana = await MemberAsync();
        var (z, x, y) = UnusedTile();

        var response = await ana.Client.GetAsync($"/api/maps/tiles/{z}/{x}/{y}");

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.Equal("image/png", response.Content.Headers.ContentType?.MediaType);
        Assert.Equal(FakeAzureMaps.Png, await response.Content.ReadAsByteArrayAsync());
        var cacheControl = response.Headers.CacheControl!;
        Assert.True(cacheControl.Private);
        Assert.Equal(TimeSpan.FromDays(7), cacheControl.MaxAge);

        var asked = Assert.Single(TileRequests(z, x, y));
        Assert.Equal(
            $"/map/tile?api-version=2024-04-01&tilesetId=microsoft.base.road&zoom={z}&x={x}&y={y}&tileSize=256&language=es-ES",
            asked.PathAndQuery);
        Assert.Equal($"Bearer {FakeAzureMaps.Token}", asked.Authorization);
        Assert.Equal(FakeAzureMaps.ClientId, asked.ClientId);
    }

    [Fact]
    public async Task Tile_TheSecondTime_ComesFromTheCache()
    {
        var ana = await MemberAsync();
        var luis = await MemberAsync("Luis");
        var (z, x, y) = UnusedTile();

        (await ana.Client.GetAsync($"/api/maps/tiles/{z}/{x}/{y}")).EnsureSuccessStatusCode();
        var again = await luis.Client.GetAsync($"/api/maps/tiles/{z}/{x}/{y}");

        Assert.Equal(HttpStatusCode.OK, again.StatusCode);
        Assert.Equal(FakeAzureMaps.Png, await again.Content.ReadAsByteArrayAsync());
        Assert.Single(TileRequests(z, x, y));
    }

    [Theory]
    [InlineData("21/0/0", "z")]
    [InlineData("-1/0/0", "z")]
    [InlineData("2/4/0", "x")]
    [InlineData("2/0/4", "y")]
    [InlineData("0/-1/0", "x")]
    public async Task Tile_OutOfRange_Returns400(string path, string field)
    {
        var ana = await MemberAsync();
        var before = factory.Maps.Requests.Count;

        var response = await ana.Client.GetAsync($"/api/maps/tiles/{path}");

        await response.AssertValidationErrorAsync(field);
        Assert.Equal(before, factory.Maps.Requests.Count);
    }

    [Fact]
    public async Task AUserInNoGroup_Gets403()
    {
        var loner = factory.CreateUser("Sola");
        await loner.GetMeAsync();
        var (z, x, y) = UnusedTile();

        await (await loner.Client.GetAsync($"/api/maps/tiles/{z}/{x}/{y}")).AssertProblemAsync(HttpStatusCode.Forbidden);
        await (await loner.Client.GetAsync("/api/maps/attribution?zoom=12&bounds=-3.8,40.35,-3.6,40.5"))
            .AssertProblemAsync(HttpStatusCode.Forbidden);
        Assert.Empty(TileRequests(z, x, y));
    }

    [Fact]
    public async Task WhenAzureMapsRefuses_Returns503_AndCachesNothing()
    {
        var ana = await MemberAsync();
        var (z, x, y) = UnusedTile();
        // A 403 isn't retried by the HTTP client's resilience, so the test stays fast
        factory.Maps.Refusals[$"x={x}&y={y}&"] = HttpStatusCode.Forbidden;

        var refused = await ana.Client.GetAsync($"/api/maps/tiles/{z}/{x}/{y}");
        factory.Maps.Refusals.TryRemove($"x={x}&y={y}&", out _);
        var later = await ana.Client.GetAsync($"/api/maps/tiles/{z}/{x}/{y}");

        await refused.AssertProblemAsync(HttpStatusCode.ServiceUnavailable);
        Assert.Equal(HttpStatusCode.OK, later.StatusCode);
        Assert.Equal(2, TileRequests(z, x, y).Count);
    }

    [Fact]
    public async Task Attribution_IsPlainText_FromAzureMaps()
    {
        var ana = await MemberAsync();

        var response = await ana.Client.GetAsync("/api/maps/attribution?zoom=12&bounds=-3.801,40.35,-3.6,40.5");

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = (await response.Content.ReadFromJsonAsync<MapAttributionResponse>())!;
        Assert.Equal(["©2026 Ejemplo Cartográfico", "©2026 Otra Fuente"], body.Copyrights);
        var asked = factory.Maps.Requests.Last(r => r.PathAndQuery.StartsWith("/map/attribution", StringComparison.Ordinal));
        // Widened to the next hundredth of a degree, so nearby views share the cached answer
        Assert.Equal(
            "/map/attribution?api-version=2024-04-01&tilesetId=microsoft.base.road&zoom=12&bounds=-3.81,40.35,-3.6,40.5",
            asked.PathAndQuery);
        Assert.Equal(FakeAzureMaps.ClientId, asked.ClientId);
    }

    [Theory]
    [InlineData("bounds=-3.8,40.35,-3.6,40.5", "zoom")]
    [InlineData("zoom=21&bounds=-3.8,40.35,-3.6,40.5", "zoom")]
    [InlineData("zoom=doce&bounds=-3.8,40.35,-3.6,40.5", "zoom")]
    [InlineData("zoom=12", "bounds")]
    [InlineData("zoom=12&bounds=-3.8,40.35,-3.6", "bounds")]
    [InlineData("zoom=12&bounds=-3.8,40.5,-3.6,40.35", "bounds")]
    [InlineData("zoom=12&bounds=-181,40.35,-3.6,40.5", "bounds")]
    public async Task Attribution_WithBadParameters_Returns400(string query, string field)
    {
        var ana = await MemberAsync();

        var response = await ana.Client.GetAsync($"/api/maps/attribution?{query}");

        await response.AssertValidationErrorAsync(field);
    }

    [Fact]
    public async Task WithoutAzureMapsConfigured_Returns503()
    {
        await using var unconfigured = factory.WithWebHostBuilder(
            builder => builder.UseSetting(AzureMapsSetup.ClientIdKey, ""));
        var ana = factory.CreateUser("Ana");
        await ana.CreateGroupAsync();
        using var client = unconfigured.CreateClient();
        client.DefaultRequestHeaders.Authorization = ana.Client.DefaultRequestHeaders.Authorization;
        var before = factory.Maps.Requests.Count;

        var tile = await client.GetAsync("/api/maps/tiles/0/0/0");
        var attribution = await client.GetAsync("/api/maps/attribution?zoom=1&bounds=-3.8,40.35,-3.6,40.5");

        await tile.AssertProblemAsync(HttpStatusCode.ServiceUnavailable);
        await attribution.AssertProblemAsync(HttpStatusCode.ServiceUnavailable);
        Assert.Equal(before, factory.Maps.Requests.Count);
    }

    [Fact]
    public async Task OverTheRateLimit_Returns429WithRetryAfter_PerUser()
    {
        await using var limited = factory.WithWebHostBuilder(builder =>
        {
            builder.UseSetting("Maps:RateLimit:Burst", "3");
            builder.UseSetting("Maps:RateLimit:PerMinute", "6");
        });
        var ana = await MemberAsync();
        var luis = await MemberAsync("Luis");
        using var anas = ClientFor(limited, ana);
        using var luiss = ClientFor(limited, luis);

        for (var i = 0; i < 3; i++)
        {
            Assert.Equal(HttpStatusCode.OK, (await anas.GetAsync("/api/maps/tiles/0/0/0")).StatusCode);
        }

        var refused = await anas.GetAsync("/api/maps/tiles/0/0/0");

        await refused.AssertProblemAsync(HttpStatusCode.TooManyRequests);
        Assert.True(int.TryParse(refused.Headers.GetValues("Retry-After").Single(), out var seconds) && seconds > 0);
        // Someone else still gets theirs
        Assert.Equal(HttpStatusCode.OK, (await luiss.GetAsync("/api/maps/tiles/0/0/0")).StatusCode);
    }

    // Helpers -----------------------------------------------------------------------------------------------------

    private async Task<TestUser> MemberAsync(string name = "Ana")
    {
        var user = factory.CreateUser(name);
        await user.CreateGroupAsync();
        return user;
    }

    private static HttpClient ClientFor(WebApplicationFactory<Program> host, TestUser user)
    {
        var client = host.CreateClient();
        client.DefaultRequestHeaders.Authorization = user.Client.DefaultRequestHeaders.Authorization;
        return client;
    }

    /// <summary>A tile at zoom 18 no other test is likely to ask for: the cache is shared.</summary>
    private static (int Z, int X, int Y) UnusedTile() =>
        (18, Random.Shared.Next(0, 1 << 18), Random.Shared.Next(0, 1 << 18));

    private List<FakeAzureMaps.Request> TileRequests(int z, int x, int y) =>
    [
        .. factory.Maps.Requests.Where(r =>
            r.PathAndQuery.StartsWith("/map/tile", StringComparison.Ordinal)
            && r.PathAndQuery.Contains($"&zoom={z}&x={x}&y={y}&", StringComparison.Ordinal)),
    ];
}

using System.Collections.Concurrent;
using System.Net;
using System.Text;
using Azure.Core;

namespace Peary.Api.Tests.Infrastructure;

/// <summary>
/// Stands in for Azure Maps (Render v2) behind the API's HTTP client: answers tiles and attribution, and records what
/// was asked. Shared by every test, like the factory, so each one asks for its own tiles.
/// </summary>
public sealed class FakeAzureMaps
{
    /// <summary>A made-up account client ID: what the tests configure as <c>AzureMaps:ClientId</c>.</summary>
    public const string ClientId = "00000000-0000-4000-8000-00000000a7a5";

    public const string Token = "fake-azure-maps-token";

    /// <summary>The start of every PNG file, enough to tell a tile.</summary>
    public static readonly byte[] Png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3];

    private readonly ConcurrentQueue<Request> _requests = new();

    public sealed record Request(string PathAndQuery, string? Authorization, string? ClientId);

    /// <summary>
    /// Answers a request whose query contains the key with this status instead (e.g. <c>"x=3&amp;y=5"</c>).
    /// </summary>
    public ConcurrentDictionary<string, HttpStatusCode> Refusals { get; } = new();

    /// <summary>What the API asked for, in order.</summary>
    public IReadOnlyList<Request> Requests => [.. _requests];

    /// <summary>A handler for the API's named client. A new one each time: the client factory disposes them.</summary>
    public HttpMessageHandler CreateHandler() => new Handler(this);

    public TokenCredential Credential { get; } = new FakeCredential();

    private HttpResponseMessage Answer(HttpRequestMessage request)
    {
        var uri = request.RequestUri!;
        _requests.Enqueue(new Request(
            uri.PathAndQuery,
            request.Headers.Authorization?.ToString(),
            request.Headers.TryGetValues("x-ms-client-id", out var ids) ? ids.Single() : null));

        if (Refusals.FirstOrDefault(r => uri.Query.Contains(r.Key, StringComparison.Ordinal)) is { Key: not null } refusal)
        {
            return new HttpResponseMessage(refusal.Value);
        }

        if (uri.AbsolutePath == "/map/tile")
        {
            var content = new ByteArrayContent(Png);
            content.Headers.ContentType = new("image/png");
            return new HttpResponseMessage(HttpStatusCode.OK) { Content = content };
        }

        if (uri.AbsolutePath == "/map/attribution")
        {
            const string body = """
                {"copyrights":["<a data-azure-maps-attribution-tileset=\"microsoft.base\">&copy;2026 Ejemplo Cartográfico</a>","<a>&copy;2026 Otra Fuente</a>"]}
                """;
            return new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent(body, Encoding.UTF8, "application/json"),
            };
        }

        return new HttpResponseMessage(HttpStatusCode.NotFound);
    }

    private sealed class Handler(FakeAzureMaps maps) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(
            HttpRequestMessage request, CancellationToken cancellationToken) =>
            Task.FromResult(maps.Answer(request));
    }

    private sealed class FakeCredential : TokenCredential
    {
        public override AccessToken GetToken(TokenRequestContext requestContext, CancellationToken cancellationToken) =>
            requestContext.Scopes.SequenceEqual(["https://atlas.microsoft.com/.default"])
                ? new AccessToken(Token, DateTimeOffset.UtcNow.AddHours(1))
                : throw new InvalidOperationException("Wrong scope for Azure Maps.");

        public override ValueTask<AccessToken> GetTokenAsync(
            TokenRequestContext requestContext, CancellationToken cancellationToken) =>
            ValueTask.FromResult(GetToken(requestContext, cancellationToken));
    }
}

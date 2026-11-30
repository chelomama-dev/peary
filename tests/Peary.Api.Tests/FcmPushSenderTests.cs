using System.Collections.Concurrent;
using System.Net;
using System.Text;
using System.Text.Json;
using FirebaseAdmin;
using FirebaseAdmin.Messaging;
using Google.Apis.Auth.OAuth2;
using Google.Apis.Http;
using Microsoft.Extensions.Logging;
using Peary.Application.Notifications;
using Peary.Infrastructure.Notifications;

namespace Peary.Api.Tests;

/// <summary>
/// The real Firebase SDK talking to a made-up FCM in memory: what goes on the wire and how its errors are read. No
/// network and no credential. Needs no database.
/// </summary>
public sealed class FcmPushSenderTests : IDisposable
{
    private static readonly PushMessage Message = new(
        "Casa",
        "Lucía te ha asignado: Recoger la secadora",
        new Dictionary<string, string> { ["type"] = "taskAssigned", ["groupId"] = "g", ["taskId"] = "t" });

    private readonly FakeFcm _fcm = new();
    private readonly FirebaseApp _app;
    private readonly List<(LogLevel Level, string Text)> _logs = [];
    private readonly FcmPushSender _sender;

    public FcmPushSenderTests()
    {
        _app = FirebaseApp.Create(
            new AppOptions
            {
                Credential = GoogleCredential.FromAccessToken("not-a-token"),
                ProjectId = "peary-tests",
                HttpClientFactory = new FakeHttpClientFactory(_fcm),
            },
            $"fcm-tests-{Guid.NewGuid():N}");
        _sender = new FcmPushSender(FirebaseMessaging.GetMessaging(_app), new ListLogger(_logs));
    }

    public void Dispose() => _app.Delete();

    [Fact]
    public async Task SendsANotificationWithData_HighPriority_OnTheAppsAndroidChannel()
    {
        var dead = await _sender.SendAsync(["one", "two"], Message, default);

        Assert.Empty(dead);
        Assert.Equal(["one", "two"], _fcm.Messages.Select(m => m.GetProperty("fid").GetString()).Order());
        var sent = _fcm.Messages.First();
        // The deprecated registration token is not used
        Assert.False(sent.TryGetProperty("token", out _));
        Assert.Equal("Casa", sent.GetProperty("notification").GetProperty("title").GetString());
        Assert.Equal(Message.Body, sent.GetProperty("notification").GetProperty("body").GetString());
        Assert.Equal(
            Message.Data,
            sent.GetProperty("data").EnumerateObject().ToDictionary(p => p.Name, p => p.Value.GetString()!));
        var android = sent.GetProperty("android");
        Assert.Equal("high", android.GetProperty("priority").GetString());
        Assert.Equal("peary_default", android.GetProperty("notification").GetProperty("channel_id").GetString());
        Assert.Empty(_logs);
    }

    [Fact]
    public async Task OnlyUnregisteredIsDead()
    {
        _fcm.Errors["gone"] = (HttpStatusCode.NotFound, "NOT_FOUND", "UNREGISTERED");
        // What every phone would get if our own credential were another project's
        _fcm.Errors["foreign"] = (HttpStatusCode.Forbidden, "PERMISSION_DENIED", "SENDER_ID_MISMATCH");
        // Also what a bad payload gets: says nothing about the token
        _fcm.Errors["invalid"] = (HttpStatusCode.BadRequest, "INVALID_ARGUMENT", "INVALID_ARGUMENT");
        // A 404 that isn't about the token, such as a wrong project
        _fcm.Errors["lost"] = (HttpStatusCode.NotFound, "NOT_FOUND", null);

        var dead = await _sender.SendAsync(["gone", "fine", "foreign", "invalid", "lost"], Message, default);

        Assert.Equal(["gone"], dead);
        var (level, text) = Assert.Single(_logs);
        Assert.Equal(LogLevel.Warning, level);
        Assert.Contains("InvalidArgument", text);
        Assert.Contains("SenderIdMismatch", text);
        Assert.DoesNotContain("invalid", text, StringComparison.Ordinal);
        Assert.DoesNotContain("lost", text, StringComparison.Ordinal);
        Assert.DoesNotContain("secadora", text);
    }

    [Fact]
    public async Task MoreTokensThanOneCallTakes_AreSentInSeveral()
    {
        var tokens = Enumerable.Range(0, 1001).Select(i => $"token-{i}").ToList();
        _fcm.Errors["token-1000"] = (HttpStatusCode.NotFound, "NOT_FOUND", "UNREGISTERED");

        var dead = await _sender.SendAsync(tokens, Message, default);

        Assert.Equal(1001, _fcm.Messages.Count);
        Assert.Equal(["token-1000"], dead);
    }

    private sealed class FakeFcm : HttpMessageHandler
    {
        private readonly ConcurrentQueue<JsonElement> _messages = new();

        public IReadOnlyCollection<JsonElement> Messages => _messages;

        public Dictionary<string, (HttpStatusCode Code, string Status, string? FcmCode)> Errors { get; } = [];

        protected override async Task<HttpResponseMessage> SendAsync(
            HttpRequestMessage request, CancellationToken cancellationToken)
        {
            using var body = JsonDocument.Parse(await request.Content!.ReadAsStringAsync(cancellationToken));
            var message = body.RootElement.GetProperty("message").Clone();
            _messages.Enqueue(message);

            if (!Errors.TryGetValue(message.GetProperty("fid").GetString()!, out var error))
            {
                return Json(HttpStatusCode.OK, new { name = "projects/peary-tests/messages/1" });
            }

            var details = error.FcmCode is null
                ? []
                : new[]
                {
                    new Dictionary<string, string>
                    {
                        ["@type"] = "type.googleapis.com/google.firebase.fcm.v1.FcmError",
                        ["errorCode"] = error.FcmCode,
                    },
                };
            return Json(
                error.Code,
                new { error = new { code = (int)error.Code, message = "Nope.", status = error.Status, details } });
        }

        private static HttpResponseMessage Json(HttpStatusCode status, object body) =>
            new(status) { Content = new StringContent(JsonSerializer.Serialize(body), Encoding.UTF8, "application/json") };
    }

    private sealed class FakeHttpClientFactory(HttpMessageHandler handler) : HttpClientFactory
    {
        protected override HttpMessageHandler CreateHandler(CreateHttpClientArgs args) => handler;
    }

    private sealed class ListLogger(List<(LogLevel, string)> entries) : ILogger<FcmPushSender>
    {
        public IDisposable? BeginScope<TState>(TState state)
            where TState : notnull => null;

        public bool IsEnabled(LogLevel logLevel) => true;

        public void Log<TState>(
            LogLevel logLevel, EventId eventId, TState state, Exception? exception,
            Func<TState, Exception?, string> formatter) =>
            entries.Add((logLevel, formatter(state, exception) + exception));
    }
}

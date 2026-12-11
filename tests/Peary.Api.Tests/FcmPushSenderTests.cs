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
        new Dictionary<string, string> { ["type"] = "errandAssigned", ["groupId"] = "g", ["errandId"] = "t" });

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
        var outcomes = await _sender.SendAsync(["one", "two"], Message, default);

        Assert.Equal([PushOutcome.Accepted, PushOutcome.Accepted], outcomes.Values);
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
    public async Task ADataOnlyMessage_HasNoNotification_StillHighPriority()
    {
        var message = PushMessage.DataOnly(new Dictionary<string, string> { ["type"] = "locationRequest" });

        var outcomes = await _sender.SendAsync(["one"], message, default);

        Assert.Equal(PushOutcome.Accepted, outcomes["one"]);
        var sent = Assert.Single(_fcm.Messages);
        // Nothing shown: no title, no body, no channel. The app wakes in the background instead
        Assert.False(sent.TryGetProperty("notification", out _));
        Assert.Equal(
            new Dictionary<string, string> { ["type"] = "locationRequest" },
            sent.GetProperty("data").EnumerateObject().ToDictionary(p => p.Name, p => p.Value.GetString()!));
        var android = sent.GetProperty("android");
        Assert.Equal("high", android.GetProperty("priority").GetString());
        Assert.Equal("300s", android.GetProperty("ttl").GetString());
        Assert.False(android.TryGetProperty("notification", out _));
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

        var outcomes = await _sender.SendAsync(["gone", "fine", "foreign", "invalid", "lost"], Message, default);

        Assert.Equal(
            new Dictionary<string, PushOutcome>
            {
                ["gone"] = PushOutcome.Dead,
                ["fine"] = PushOutcome.Accepted,
                ["foreign"] = PushOutcome.Failed,
                ["invalid"] = PushOutcome.Failed,
                ["lost"] = PushOutcome.Failed,
            },
            outcomes);
        var (level, text) = Assert.Single(_logs);
        Assert.Equal(LogLevel.Warning, level);
        Assert.Contains("InvalidArgument", text);
        Assert.Contains("SenderIdMismatch", text);
        Assert.DoesNotContain("invalid", text, StringComparison.Ordinal);
        Assert.DoesNotContain("lost", text, StringComparison.Ordinal);
        Assert.DoesNotContain("secadora", text);
    }

    [Theory]
    [InlineData(HttpStatusCode.InternalServerError, "INTERNAL", "INTERNAL")]
    [InlineData(HttpStatusCode.TooManyRequests, "RESOURCE_EXHAUSTED", "QUOTA_EXCEEDED")]
    [InlineData(HttpStatusCode.Unauthorized, "UNAUTHENTICATED", "THIRD_PARTY_AUTH_ERROR")]
    [InlineData(HttpStatusCode.Unauthorized, "UNAUTHENTICATED", null)]
    public async Task ARefusal_IsAFailure(HttpStatusCode code, string status, string? fcmCode)
    {
        _fcm.Errors["one"] = (code, status, fcmCode);

        Assert.Equal(PushOutcome.Failed, (await _sender.SendAsync(["one"], Message, default))["one"]);
    }

    // The SDK keeps retrying a 503, for longer than anyone waits
    [Fact]
    public async Task WhenTheTimeRunsOut_EachPhoneIsTold()
    {
        _fcm.Errors["busy"] = (HttpStatusCode.ServiceUnavailable, "UNAVAILABLE", "UNAVAILABLE");
        _fcm.Errors["gone"] = (HttpStatusCode.NotFound, "NOT_FOUND", "UNREGISTERED");
        _fcm.Hangs.Add("slow");
        _fcm.HangsReadingTheAnswer.Add("slower");
        _fcm.Breaks.Add("broken");
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(1));

        var outcomes = await _sender.SendAsync(
            ["busy", "gone", "slow", "slower", "broken", "fine"], Message, timeout.Token)
            .WaitAsync(TimeSpan.FromSeconds(10));

        Assert.Equal(
            new Dictionary<string, PushOutcome>
            {
                ["busy"] = PushOutcome.Failed,
                ["gone"] = PushOutcome.Dead,
                ["slow"] = PushOutcome.Unanswered,
                ["slower"] = PushOutcome.Unanswered,
                ["broken"] = PushOutcome.Failed,
                ["fine"] = PushOutcome.Accepted,
            },
            outcomes);
        Assert.Contains("FCM did not accept 4 of 6 messages", Assert.Single(_logs).Text);
    }

    [Fact]
    public async Task WithNoTimeLeft_NothingIsSent_AndItSaysSo()
    {
        var outcomes = await _sender.SendAsync(["one"], Message, new CancellationToken(canceled: true));

        Assert.Equal(PushOutcome.Failed, outcomes["one"]);
        Assert.Empty(_fcm.Messages);
    }

    private sealed class FakeFcm : HttpMessageHandler
    {
        private readonly ConcurrentQueue<JsonElement> _messages = new();

        public IReadOnlyCollection<JsonElement> Messages => _messages;

        public Dictionary<string, (HttpStatusCode Code, string Status, string? FcmCode)> Errors { get; } = [];

        public HashSet<string> Hangs { get; } = [];

        public HashSet<string> HangsReadingTheAnswer { get; } = [];

        public HashSet<string> Breaks { get; } = [];

        protected override async Task<HttpResponseMessage> SendAsync(
            HttpRequestMessage request, CancellationToken cancellationToken)
        {
            using var body = JsonDocument.Parse(await request.Content!.ReadAsStringAsync(cancellationToken));
            var message = body.RootElement.GetProperty("message").Clone();
            _messages.Enqueue(message);
            var fid = message.GetProperty("fid").GetString()!;
            if (Hangs.Contains(fid))
            {
                await Task.Delay(Timeout.Infinite, cancellationToken);
            }

            if (Breaks.Contains(fid))
            {
                throw new HttpRequestException("Connection reset.");
            }

            if (HangsReadingTheAnswer.Contains(fid))
            {
                return new HttpResponseMessage(HttpStatusCode.OK) { Content = new StreamContent(new EndlessStream()) };
            }

            if (!Errors.TryGetValue(fid, out var error))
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

    /// <summary>The body of an answer that never comes.</summary>
    private sealed class EndlessStream : MemoryStream
    {
        public override Task CopyToAsync(Stream destination, int bufferSize, CancellationToken cancellationToken) =>
            Task.Delay(Timeout.Infinite, cancellationToken);
    }

    private sealed class FakeHttpClientFactory(HttpMessageHandler handler) : HttpClientFactory
    {
        protected override HttpMessageHandler CreateHandler(CreateHttpClientArgs args) =>
            new FcmAttemptHandler(handler);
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

using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Logging.Abstractions;
using Peary.Application.Common;
using Peary.Application.Notifications;
using Peary.Application.Errands;
using Peary.Domain.Devices;
using Peary.Domain.Groups;
using Peary.Domain.Errands;
using Peary.Domain.Users;

namespace Peary.UnitTests.Application;

public class ErrandPushNotifierTests
{
    private static readonly DateTime Now = new(2026, 11, 30, 10, 0, 0, DateTimeKind.Utc);

    private readonly FakeStore _store = new();
    private readonly FakePushSender _sender = new();
    private readonly RecordingLogger<ErrandPushNotifier> _logger = new();
    private readonly Guid _lucia = Guid.NewGuid();
    private readonly Guid _pablo = Guid.NewGuid();
    private readonly Group _group;

    public ErrandPushNotifierTests()
    {
        _group = Group.Create("Casa", "Europe/Madrid", _lucia, Now);
        _group.AddMember(_pablo, Now);
        _store.Groups.Add(_group);
        _store.Users.Add(User.Create(_lucia, "Lucía", "lucia@example.com", Now));
        _store.Users.Add(User.Create(_pablo, "Pablo", "pablo@example.com", Now));
    }

    [Fact]
    public async Task SendsTheContractsTextAndData_ToEveryDeviceOfTheAssigneeOnly()
    {
        AddDevice(_pablo, "pablo-phone");
        AddDevice(_pablo, "pablo-tablet");
        AddDevice(_lucia, "lucia-phone");
        var task = TaskFor(_pablo);

        await NotifyAsync(task);

        var sent = Assert.Single(_sender.Sent);
        Assert.Equal(["pablo-phone", "pablo-tablet"], sent.Tokens.Order());
        Assert.Equal("Casa", sent.Message.Title);
        Assert.Equal("Lucía te ha asignado: Recoger la secadora", sent.Message.Body);
        Assert.Equal(
            new Dictionary<string, string>
            {
                ["type"] = "errandAssigned",
                ["groupId"] = _group.Id.ToString(),
                ["errandId"] = task.Id.ToString(),
            },
            sent.Message.Data);
    }

    [Fact]
    public async Task TwoInstallationsWithOneToken_GetOnePush()
    {
        AddDevice(_pablo, "shared");
        AddDevice(_pablo, "shared");

        await NotifyAsync(TaskFor(_pablo));

        Assert.Equal(["shared"], Assert.Single(_sender.Sent).Tokens);
    }

    [Fact]
    public void ThePushDelaysTheAnswerFiveSecondsAtMost() =>
        Assert.Equal(TimeSpan.FromSeconds(5), NewNotifier().Timeout);

    [Fact]
    public async Task WhoeverHasNoName_IsAlguien()
    {
        _store.Users.RemoveAll(u => u.Id == _lucia);
        _store.Users.Add(User.Create(_lucia, null, "lucia@example.com", Now));
        AddDevice(_pablo, "pablo-phone");

        await NotifyAsync(TaskFor(_pablo));

        Assert.Equal("Alguien te ha asignado: Recoger la secadora", Assert.Single(_sender.Sent).Message.Body);
    }

    [Fact]
    public async Task NothingIsSent_ForAnErrandNobodyElseGotAssigned()
    {
        AddDevice(_lucia, "lucia-phone");

        await NotifyAsync(TaskFor(_lucia));
        await NotifyAsync(TaskFor(assignee: null));

        Assert.Empty(_sender.Sent);
    }

    [Fact]
    public async Task NothingIsSent_ToSomeoneWhoIsNoLongerInTheGroup()
    {
        AddDevice(_pablo, "pablo-phone");
        var task = TaskFor(_pablo);
        _group.RemoveMember(_pablo);

        await NotifyAsync(task);

        Assert.Empty(_sender.Sent);
    }

    [Fact]
    public async Task NothingIsSent_WhenTheAssigneeHasNoDevice()
    {
        await NotifyAsync(TaskFor(_pablo));

        Assert.Empty(_sender.Sent);
    }

    [Fact]
    public async Task TheDevicesOfDeadTokensAreForgotten_AndTheOthersKept()
    {
        AddDevice(_pablo, "dead");
        var alive = AddDevice(_pablo, "alive");
        _sender.DeadTokens.Add("dead");

        await NotifyAsync(TaskFor(_pablo));

        Assert.Equal([alive], _store.Devices);
    }

    [Fact]
    public async Task APhoneThatRegisteredANewTokenWhileSending_IsKept()
    {
        var device = AddDevice(_pablo, "old");
        _sender.DeadTokens.Add("old");
        _sender.WhileSending = () => device.Update(_pablo, DevicePlatform.Android, "rotated", Now);

        await NotifyAsync(TaskFor(_pablo));

        Assert.Equal("rotated", Assert.Single(_store.Devices).PushToken);
    }

    // A SaveConflictException would make ConflictRetry run the request again, creating the task twice
    [Theory]
    [InlineData(typeof(HttpRequestException))]
    [InlineData(typeof(SaveConflictException))]
    [InlineData(typeof(OperationCanceledException))]
    public async Task AFailureToSend_IsLogged_WithoutTokensTitlesOrNames_AndNotThrown(Type exception)
    {
        AddDevice(_pablo, "secret-token");
        _sender.Failure = exception == typeof(SaveConflictException)
            ? new SaveConflictException("secret-token Lucía Recoger la secadora", new InvalidOperationException())
            : (Exception)Activator.CreateInstance(exception, "secret-token Lucía Recoger la secadora")!;

        await NotifyAsync(TaskFor(_pablo));

        var (level, message, logged) = Assert.Single(_logger.Entries);
        Assert.Equal(LogLevel.Warning, level);
        Assert.Contains(exception.Name, message);
        Assert.Null(logged);
        Assert.DoesNotContain("secret-token", message);
        Assert.DoesNotContain("Lucía", message);
        Assert.DoesNotContain("secadora", message);
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public async Task ASenderThatHangs_IsAbandonedAfterTheTimeout(bool observesCancellation)
    {
        AddDevice(_pablo, "pablo-phone");
        _sender.Hang = true;
        _sender.IgnoreCancellation = !observesCancellation;

        await NotifyAsync(TaskFor(_pablo), TimeSpan.FromMilliseconds(100)).WaitAsync(TimeSpan.FromSeconds(10));

        Assert.Equal(LogLevel.Warning, Assert.Single(_logger.Entries).Level);
    }

    // The task is saved by then: whether the caller is still waiting doesn't change that the assignee must know
    [Fact]
    public async Task TheCallerGivingUp_DoesNotStopThePush()
    {
        AddDevice(_pablo, "pablo-phone");

        await NewNotifier().ErrandAssignedAsync(TaskFor(_pablo), _lucia, new CancellationToken(canceled: true));

        Assert.Single(_sender.Sent);
        Assert.False(_sender.ReceivedToken.IsCancellationRequested);
    }

    private Device AddDevice(Guid userId, string token)
    {
        var device = Device.Register(Guid.NewGuid(), userId, DevicePlatform.Android, token, Now);
        _store.Devices.Add(device);
        return device;
    }

    private Errand TaskFor(Guid? assignee) => Errand.Create(
        _group.Id,
        new ErrandDetails(
            "Recoger la secadora", ErrandCategory.Home, null, assignee, new DateOnly(2026, 12, 1), null, null, null,
            ErrandRecurrence.None, ErrandReminder.None),
        _lucia,
        Now);

    private ErrandPushNotifier NewNotifier(TimeSpan? timeout = null)
    {
        var push = new UserPush(_store, _sender, NullLogger<UserPush>.Instance);
        return timeout is { } value
            ? new ErrandPushNotifier(_store, _store, push, _logger) { Timeout = value }
            : new ErrandPushNotifier(_store, _store, push, _logger);
    }

    /// <summary>Lucía assigns it.</summary>
    private Task NotifyAsync(Errand task, TimeSpan? timeout = null) =>
        NewNotifier(timeout).ErrandAssignedAsync(task, _lucia, CancellationToken.None);
}

internal sealed class FakePushSender : IPushSender
{
    public List<(IReadOnlyList<string> Tokens, PushMessage Message)> Sent { get; } = [];
    public HashSet<string> DeadTokens { get; } = [];
    public Dictionary<string, PushOutcome> Outcomes { get; } = [];
    public Exception? Failure { get; set; }
    public Func<IReadOnlyList<string>, Exception?> FailFor { get; set; } = _ => null;
    public Func<IReadOnlyList<string>, bool> HangFor { get; set; } = _ => false;
    public Action? WhileSending { get; set; }
    public bool Hang { get; set; }
    public bool IgnoreCancellation { get; set; }
    public CancellationToken ReceivedToken { get; private set; }

    public async Task<IReadOnlyDictionary<string, PushOutcome>> SendAsync(
        IReadOnlyList<string> pushTokens, PushMessage message, CancellationToken cancellationToken)
    {
        ReceivedToken = cancellationToken;
        if ((Failure ?? FailFor(pushTokens)) is { } failure)
        {
            throw failure;
        }

        if (Hang || HangFor(pushTokens))
        {
            await Task.Delay(
                System.Threading.Timeout.Infinite, IgnoreCancellation ? CancellationToken.None : cancellationToken);
        }

        Sent.Add((pushTokens, message));
        WhileSending?.Invoke();
        return pushTokens.ToDictionary(
            t => t, t => DeadTokens.Contains(t) ? PushOutcome.Dead : Outcomes.GetValueOrDefault(t));
    }
}

internal sealed class RecordingLogger<T> : ILogger<T>
{
    public List<(LogLevel Level, string Message, Exception? Exception)> Entries { get; } = [];

    public IDisposable? BeginScope<TState>(TState state)
        where TState : notnull => null;

    public bool IsEnabled(LogLevel logLevel) => true;

    public void Log<TState>(
        LogLevel logLevel, EventId eventId, TState state, Exception? exception,
        Func<TState, Exception?, string> formatter) =>
        Entries.Add((logLevel, formatter(state, exception), exception));
}

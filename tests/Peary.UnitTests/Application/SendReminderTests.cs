using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Logging.Abstractions;
using Peary.Application.Common;
using Peary.Application.Notifications;
using Peary.Application.Reminders;
using Peary.Application.Users;
using Peary.Domain.Devices;
using Peary.Domain.Groups;
using Peary.Domain.Errands;

namespace Peary.UnitTests.Application;

/// <summary>What happens when a reminder's message arrives (ADR 0005).</summary>
public class SendReminderTests
{
    private const string Madrid = "Europe/Madrid";
    private static readonly DateTime Saved = new(2026, 11, 20, 10, 0, 0, DateTimeKind.Utc);
    private static readonly DateOnly Friday = new(2026, 11, 27);
    private static readonly TimeOnly HalfPastFive = new(17, 30);

    /// <summary>An hour before 17:30 in Madrid.</summary>
    private static readonly DateTime DueAt = new(2026, 11, 27, 15, 30, 0, DateTimeKind.Utc);

    private readonly FakeStore _store = new();
    private readonly FakeReminders _reminders;
    private readonly FakePushSender _sender = new();
    private readonly RecordingLogger<SendReminderHandler> _logger = new();
    private readonly FixedTime _time = new(DueAt.AddSeconds(40));
    private readonly Guid _ana = Guid.NewGuid();
    private readonly Guid _luis = Guid.NewGuid();
    private readonly Guid _eva = Guid.NewGuid();
    private readonly Group _group;

    public SendReminderTests()
    {
        _reminders = new FakeReminders(_store);
        _group = Group.Create("Casa", Madrid, _ana, Saved);
        _group.AddMember(_luis, Saved);
        _group.AddMember(_eva, Saved);
        _store.Groups.Add(_group);
        AddPhone(_ana, "ana");
        AddPhone(_luis, "luis");
        AddPhone(_eva, "eva");
    }

    [Fact]
    public async Task AnErrandsReminder_GoesToItsAssignee_WithTheContractsTextAndData_AndIsMarked()
    {
        var errand = AddErrand(_luis);

        Assert.Equal(ReminderOutcome.Sent, await SendAsync(errand));

        var sent = Assert.Single(_sender.Sent);
        Assert.Equal(["luis"], sent.Tokens);
        Assert.Equal(("Casa", "Dentista de Pablo, hoy a las 17:30"), (sent.Message.Title, sent.Message.Body));
        Assert.Equal(
            new Dictionary<string, string>
            {
                ["type"] = "errandReminder",
                ["groupId"] = _group.Id.ToString(),
                ["errandId"] = errand.Id.ToString(),
            },
            sent.Message.Data);
        Assert.Equal(DueAt, errand.ReminderSentFor);
    }

    [Fact]
    public async Task AnErrandForEveryone_RemindsEveryMember()
    {
        await SendAsync(AddErrand(assignee: null));

        Assert.Equal(["ana", "eva", "luis"], Tokens());
    }

    [Fact]
    public async Task AWholeDayErrandsReminder_SaysTheDay_WithoutATime()
    {
        var errand = Errand.Create(
            _group.Id,
            new ErrandDetails(
                "Cumpleaños de la abuela", ErrandCategory.Event, null, null, Friday, null, null, null,
                ErrandRecurrence.Yearly, ErrandReminder.DayBefore),
            _ana,
            Saved,
            Madrid);
        _store.Errands.Add(errand);
        // 20:00 the day before, in Madrid
        _time.UtcNow = new DateTime(2026, 11, 26, 19, 0, 30, DateTimeKind.Utc);

        Assert.Equal(ReminderOutcome.Sent, await SendAsync(errand));

        Assert.Equal("Cumpleaños de la abuela, mañana", _sender.Sent[0].Message.Body);
        Assert.Equal(["ana", "eva", "luis"], Tokens());
    }

    [Theory]
    [InlineData("2026-11-27", "17:30", "2026-11-27T15:30:00Z", Madrid, "hoy a las 17:30")]
    [InlineData("2026-11-28", "09:05", "2026-11-27T15:30:00Z", Madrid, "mañana a las 09:05")]
    [InlineData("2026-11-29", "09:00", "2026-11-27T15:30:00Z", Madrid, "el 29/11 a las 09:00")]
    [InlineData("2027-01-03", "09:00", "2026-12-30T15:30:00Z", Madrid, "el 03/01 a las 09:00")]
    // Already the 28th in Madrid, still the 27th in New York
    [InlineData("2026-11-28", "09:00", "2026-11-27T23:30:00Z", Madrid, "hoy a las 09:00")]
    [InlineData("2026-11-28", "09:00", "2026-11-27T23:30:00Z", "America/New_York", "mañana a las 09:00")]
    // It came after midnight
    [InlineData("2026-11-27", "23:59", "2026-11-27T23:00:30Z", Madrid, "el 27/11 a las 23:59")]
    // The whole day: only the day
    [InlineData("2026-11-28", null, "2026-11-27T19:00:00Z", Madrid, "mañana")]
    [InlineData("2026-11-28", null, "2026-11-27T23:30:00Z", Madrid, "hoy")]
    [InlineData("2026-11-29", null, "2026-11-27T19:00:00Z", Madrid, "el 29/11")]
    public void TheText_SaysWhen_InTheGroupsZone(string date, string? time, string now, string zone, string when)
    {
        Assert.Equal(
            $"Dentista, {when}",
            ReminderText.Body(
                "Dentista", DateOnly.Parse(date), time is null ? null : TimeOnly.Parse(time), zone,
                DateTimeOffset.Parse(now).UtcDateTime));
    }

    [Fact]
    public async Task AMovedReminder_DropsTheOldMessage()
    {
        var errand = AddErrand(_luis);
        var old = MessageOf(errand);
        errand.Change(errand.Details with { StartTime = new TimeOnly(18, 0) }, Saved, Madrid);
        var removed = AddErrand(_luis);
        var oldRemoved = MessageOf(removed);
        removed.Change(removed.Details with { Reminder = ErrandReminder.None }, Saved, Madrid);

        Assert.Equal(ReminderOutcome.Stale, await SendAsync(old));
        Assert.Equal(ReminderOutcome.Stale, await SendAsync(oldRemoved));
        Assert.Empty(_sender.Sent);
        Assert.Null(errand.ReminderSentFor);
    }

    [Fact]
    public async Task ADoneErrand_SendsNone()
    {
        var errand = AddErrand(_luis);
        var message = MessageOf(errand);
        errand.Complete(_luis, Saved, Friday);

        Assert.Equal(ReminderOutcome.Stale, await SendAsync(message));
        Assert.Empty(_sender.Sent);
    }

    [Fact]
    public async Task ADeletedItem_OrGroup_SendsNone()
    {
        var errand = AddErrand(_luis);
        var errandMessage = MessageOf(errand);
        _store.Errands.Clear();

        Assert.Equal(ReminderOutcome.Gone, await SendAsync(errandMessage));

        var orphan = MessageOf(AddErrand(_luis));
        _store.Groups.Clear();
        Assert.Equal(ReminderOutcome.Gone, await SendAsync(orphan));
        Assert.Empty(_sender.Sent);
    }

    // ADR 0002: a message with another group's id finds nothing
    [Fact]
    public async Task AnotherGroupsId_SendsNone()
    {
        var other = Group.Create("Otra", Madrid, _eva, Saved);
        _store.Groups.Add(other);

        Assert.Equal(ReminderOutcome.Gone, await SendAsync(MessageOf(AddErrand(_luis)) with { GroupId = other.Id }));
        Assert.Empty(_sender.Sent);
    }

    [Fact]
    public async Task SomeoneWhoLeft_GetsNone_AndTheirTurnIsNotEveryonesTurn()
    {
        var errand = AddErrand(_luis);
        _group.RemoveMember(_luis);

        await SendAsync(errand);
        Assert.Empty(_sender.Sent);
    }

    [Fact]
    public async Task UpToAnHourLate_IsSent_AndLaterIsNot()
    {
        var errand = AddErrand(_luis);

        _time.UtcNow = DueAt.AddHours(1).AddSeconds(1);
        Assert.Equal(ReminderOutcome.Late, await SendAsync(errand));
        Assert.Empty(_sender.Sent);

        _time.UtcNow = DueAt.AddHours(1);
        Assert.Equal(ReminderOutcome.Sent, await SendAsync(errand));
    }

    [Fact]
    public async Task ARedelivery_AfterItWasSent_SendsNoMore()
    {
        var errand = AddErrand(_luis);

        await SendAsync(errand);
        Assert.Equal(ReminderOutcome.AlreadySent, await SendAsync(errand));

        Assert.Single(_sender.Sent);
    }

    [Fact]
    public async Task MovedToALaterTime_AfterItWasSent_IsSentAgain()
    {
        var errand = AddErrand(_luis);
        await SendAsync(errand);

        errand.Change(errand.Details with { StartTime = new TimeOnly(19, 0) }, Saved, Madrid);
        _time.UtcNow = errand.ReminderAt!.Value;
        Assert.Equal(ReminderOutcome.Sent, await SendAsync(errand));

        Assert.Equal(2, _sender.Sent.Count);
    }

    [Fact]
    public async Task ARecipientThatFails_DoesNotStopTheOthers_AndItCountsAsSent()
    {
        _sender.FailFor = tokens => tokens.Contains("ana") ? new HttpRequestException("ana Dentista") : null;
        var errand = AddErrand(assignee: null);

        Assert.Equal(ReminderOutcome.Sent, await SendAsync(errand));

        Assert.Equal(["eva", "luis"], Tokens());
        Assert.Equal(DueAt, errand.ReminderSentFor);
        var (level, message, exception) = Assert.Single(_logger.Entries);
        Assert.Equal(LogLevel.Warning, level);
        Assert.Contains(nameof(HttpRequestException), message);
        Assert.DoesNotContain("Dentista", message);
        Assert.Null(exception);
    }

    // Someone with no phone got nothing either, so it's worth trying again
    [Fact]
    public async Task WhenNobodyGotIt_AndSomeoneFailed_ItThrowsToBeRetried_Unmarked()
    {
        _store.Devices.RemoveAll(d => d.UserId == _eva);
        _sender.Failure = new HttpRequestException("ana Dentista");
        var errand = AddErrand(assignee: null);

        var error = await Assert.ThrowsAsync<ReminderNotSentException>(() => SendAsync(errand));

        Assert.DoesNotContain("Dentista", error.ToString());
        Assert.Null(errand.ReminderSentFor);

        _sender.Failure = null;
        Assert.Equal(ReminderOutcome.Sent, await SendAsync(errand));
    }

    [Fact]
    public async Task NobodyWithAPhone_IsNothingToRetry()
    {
        _store.Devices.Clear();
        var errand = AddErrand(_luis);

        Assert.Equal(ReminderOutcome.NoRecipients, await SendAsync(errand));
        Assert.Null(errand.ReminderSentFor);
    }

    [Fact]
    public async Task ASenderThatHangs_IsAbandoned_AndTheOthersGetIt()
    {
        _sender.HangFor = tokens => tokens.Contains("ana");

        Assert.Equal(
            ReminderOutcome.Sent,
            await SendAsync(AddErrand(assignee: null), TimeSpan.FromMilliseconds(100)).WaitAsync(TimeSpan.FromSeconds(10)));

        Assert.Equal(["eva", "luis"], Tokens());
    }

    [Fact]
    public async Task AStalledSingleRecipient_MayHaveGotIt_SoItIsNotSentAgain()
    {
        _sender.HangFor = tokens => tokens.Contains("luis");
        var errand = AddErrand(_luis);

        Assert.Equal(
            ReminderOutcome.Sent,
            await SendAsync(errand, TimeSpan.FromMilliseconds(100)).WaitAsync(TimeSpan.FromSeconds(10)));
        Assert.Equal(DueAt, errand.ReminderSentFor);
    }

    // Delivering it again would send it again, up to ten times
    [Fact]
    public async Task AMarkThatFails_DoesNotSendItAgain()
    {
        _reminders.FailMarkSent = new InvalidOperationException("Dentista");

        Assert.Equal(ReminderOutcome.Sent, await SendAsync(AddErrand(_luis)));

        Assert.Contains(_logger.Entries, e => e.Level == LogLevel.Warning);
        Assert.All(_logger.Entries, e => Assert.DoesNotContain("Dentista", e.Message));
    }

    // Trying again would send it again to the phone that has it
    [Fact]
    public async Task OnePhoneOfARecipientThatGotIt_IsEnough()
    {
        AddPhone(_luis, "tablet");
        _sender.Outcomes["tablet"] = PushOutcome.Failed;
        var errand = AddErrand(_luis);

        Assert.Equal(ReminderOutcome.Sent, await SendAsync(errand));
        Assert.Equal(DueAt, errand.ReminderSentFor);
    }

    [Fact]
    public async Task WhenEveryPhoneIsRefused_NobodyGotIt()
    {
        _sender.Outcomes["luis"] = PushOutcome.Failed;
        var errand = AddErrand(_luis);

        await Assert.ThrowsAsync<ReminderNotSentException>(() => SendAsync(errand));
        Assert.Null(errand.ReminderSentFor);
    }

    [Fact]
    public async Task APhoneThatMayHaveGotIt_IsNotSentItAgain()
    {
        _sender.Outcomes["luis"] = PushOutcome.Unanswered;
        var errand = AddErrand(_luis);

        Assert.Equal(ReminderOutcome.Sent, await SendAsync(errand));
        Assert.Equal(DueAt, errand.ReminderSentFor);
    }

    [Fact]
    public async Task ARecipientWithOnlyDeadPhones_IsNothingToRetry_AndTheyAreForgotten()
    {
        _sender.DeadTokens.Add("luis");
        var errand = AddErrand(_luis);

        Assert.Equal(ReminderOutcome.NoRecipients, await SendAsync(errand));
        Assert.Null(errand.ReminderSentFor);
        Assert.DoesNotContain(_store.Devices, d => d.UserId == _luis);
    }

    // It's sent: a failure here would send it again to the other phone
    [Fact]
    public async Task ADeadPhoneThatCannotBeForgotten_DoesNotUndoTheOthers()
    {
        AddPhone(_luis, "dead");
        _sender.DeadTokens.Add("dead");
        _store.FailRemovingDevices = new InvalidOperationException();

        Assert.Equal(ReminderOutcome.Sent, await SendAsync(AddErrand(_luis)));
    }

    // Delivering it again would send it again to the ones who have it
    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public async Task AHostThatStops_OrTheTimeOut_InTheMiddle_MarksWhatWasSent_AndSendsNoMore(bool stops)
    {
        using var stopping = new CancellationTokenSource();
        var errand = AddErrand(assignee: null);
        var handler = NewHandler(messageTimeout: stops ? null : TimeSpan.FromMilliseconds(200));
        _sender.WhileSending = () =>
        {
            if (stops)
            {
                stopping.Cancel();
            }
            else
            {
                Thread.Sleep(400);
            }
        };

        Assert.Equal(
            ReminderOutcome.Sent,
            await handler.HandleAsync(MessageOf(errand), stopping.Token).WaitAsync(TimeSpan.FromSeconds(10)));

        Assert.Single(_sender.Sent);
        Assert.Equal(DueAt, errand.ReminderSentFor);
        Assert.False(_reminders.MarkSentToken.IsCancellationRequested);
        Assert.True(_reminders.MarkSentToken.CanBeCanceled);
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public async Task AHostThatStops_OrTheTimeOut_BeforeAnyoneGotIt_IsRetried(bool stops)
    {
        using var stopping = new CancellationTokenSource();
        var errand = AddErrand(assignee: null);
        var handler = NewHandler(messageTimeout: stops ? null : TimeSpan.FromMilliseconds(200));
        // The first one has no phone anymore; the others aren't tried
        _sender.DeadTokens.Add("ana");
        _sender.WhileSending = () =>
        {
            if (stops)
            {
                stopping.Cancel();
            }
            else
            {
                Thread.Sleep(400);
            }
        };

        await Assert.ThrowsAsync<ReminderNotSentException>(() => handler.HandleAsync(MessageOf(errand), stopping.Token));

        Assert.Single(_sender.Sent);
        Assert.Null(errand.ReminderSentFor);
    }

    [Fact]
    public async Task AMarkThatHangs_IsAbandoned()
    {
        _reminders.HangMarkSent = true;
        var handler = new SendReminderHandler(
            _store, _store, _reminders, _time, _logger,
            new UserPush(_store, _sender, NullLogger<UserPush>.Instance))
        {
            MarkTimeout = TimeSpan.FromMilliseconds(100),
        };

        Assert.Equal(
            ReminderOutcome.Sent,
            await handler.HandleAsync(MessageOf(AddErrand(_luis)), default).WaitAsync(TimeSpan.FromSeconds(10)));
    }

    [Fact]
    public void TheLimits_AreFifteenSecondsEach_ThreeMinutesInAll_AndTenSecondsToMark()
    {
        var handler = NewHandler();
        Assert.Equal(
            (TimeSpan.FromSeconds(15), TimeSpan.FromMinutes(3), TimeSpan.FromSeconds(10)),
            (handler.RecipientTimeout, handler.MessageTimeout, handler.MarkTimeout));
    }

    [Fact]
    public async Task WithoutAPushService_NothingIsSentNorMarked()
    {
        var errand = AddErrand(_luis);

        var outcome = await new SendReminderHandler(_store, _store, _reminders, _time, _logger)
            .HandleAsync(MessageOf(errand), CancellationToken.None);

        Assert.Equal(ReminderOutcome.PushIsOff, outcome);
        Assert.Null(errand.ReminderSentFor);
    }

    // Review of ADR 0007: reminders already in the queue when someone deleted their account
    [Fact]
    public async Task RemindersScheduledBeforeAnAccountWasDeleted_GoToWhoIsLeft_WithoutErrors()
    {
        var errand = AddErrand(_luis);
        var luis = new FakeCurrentUser { ObjectId = _luis };
        await new DeleteAccountHandler(luis, _store, _store, _store, _store, _time)
            .HandleAsync(CancellationToken.None);

        // Unassigned, like when leaving: the errand is for everyone left
        Assert.Equal(ReminderOutcome.Sent, await SendAsync(errand));
        Assert.Equal(["ana", "eva"], Tokens());
        Assert.DoesNotContain(_logger.Entries, e => e.Level >= LogLevel.Warning);
    }

    private IEnumerable<string> Tokens() => _sender.Sent.SelectMany(s => s.Tokens).Order();

    private Task<ReminderOutcome> SendAsync(Errand errand, TimeSpan? timeout = null) =>
        SendAsync(MessageOf(errand), timeout);

    private Task<ReminderOutcome> SendAsync(Reminder reminder, TimeSpan? timeout = null) =>
        NewHandler(timeout).HandleAsync(reminder, CancellationToken.None);

    private SendReminderHandler NewHandler(TimeSpan? timeout = null, TimeSpan? messageTimeout = null)
    {
        var push = new UserPush(_store, _sender, NullLogger<UserPush>.Instance);
        var defaults = new SendReminderHandler(_store, _store, _reminders, _time, _logger, push);
        return new SendReminderHandler(_store, _store, _reminders, _time, _logger, push)
        {
            RecipientTimeout = timeout ?? defaults.RecipientTimeout,
            MessageTimeout = messageTimeout ?? defaults.MessageTimeout,
        };
    }

    private static Reminder MessageOf(Errand errand) => new(errand.GroupId, errand.Id, errand.ReminderAt!.Value);

    private void AddPhone(Guid userId, string token) =>
        _store.Devices.Add(Device.Register(Guid.NewGuid(), userId, DevicePlatform.Android, token, Saved));

    private Errand AddErrand(Guid? assignee)
    {
        var errand = Errand.Create(
            _group.Id,
            new ErrandDetails(
                "Dentista de Pablo", ErrandCategory.Health, null, assignee, Friday, HalfPastFive, null, null,
                ErrandRecurrence.None, ErrandReminder.Hour1),
            _ana,
            Saved,
            Madrid);
        _store.Errands.Add(errand);
        return errand;
    }
}

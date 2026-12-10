using Microsoft.Extensions.Logging;
using Peary.Application.Reminders;
using Peary.Domain.Errands;

namespace Peary.UnitTests.Application;

public class RepairRemindersTests
{
    private static readonly DateTime Now = new(2026, 11, 27, 10, 0, 0, DateTimeKind.Utc);
    private static readonly DateOnly Today = new(2026, 11, 27);
    private static readonly Guid GroupId = Guid.NewGuid();

    private readonly FakeStore _store = new();
    private readonly FakeReminderQueue _queue = new();
    private readonly FakeReminders _reminders;
    private readonly RecordingLogger<RepairRemindersHandler> _logger = new();

    public RepairRemindersTests() => _reminders = new FakeReminders(_store);

    [Fact]
    public async Task SchedulesWhatIsNotScheduled_Once()
    {
        // More than a batch
        var errands = Enumerable.Range(0, RepairRemindersHandler.BatchSize + 5).Select(_ => AddErrand()).ToList();

        var first = await RepairAsync();
        var second = await RepairAsync();

        Assert.Equal((new RepairResult(errands.Count, true), new RepairResult(0, true)), (first, second));
        Assert.Equal(errands.Select(t => t.Id).Order(), _queue.Scheduled.Select(r => r.ErrandId).Order());
        Assert.All(errands, t => Assert.Equal(t.ReminderAt, t.ReminderScheduledFor));
    }

    [Fact]
    public async Task LeavesPastReminders()
    {
        AddErrand(Today.AddDays(-1));

        Assert.Equal(new RepairResult(0, true), await RepairAsync());
    }

    [Fact]
    public async Task OneThatFails_DoesNotStopTheOthers_AndIsTriedAgainNextTime()
    {
        var failing = AddErrand();
        var other = AddErrand(Today.AddDays(2));
        _queue.FailFor = r => r.ErrandId == failing.Id ? new InvalidOperationException("Dentista") : null;

        Assert.Equal(new RepairResult(1, false), await RepairAsync());
        Assert.Null(failing.ReminderScheduledFor);
        Assert.Equal(other.ReminderAt, other.ReminderScheduledFor);
        Assert.All(_logger.Entries, e => Assert.DoesNotContain("Dentista", e.Message));
        Assert.All(_logger.Entries, e => Assert.Null(e.Exception));

        _queue.FailFor = _ => null;
        Assert.Equal(new RepairResult(1, true), await RepairAsync());
    }

    [Fact]
    public async Task AQueueThatIsDown_EndsTheRun_InsteadOfTryingThemAll()
    {
        for (var i = 0; i < 20; i++)
        {
            AddErrand();
        }

        _queue.FailFor = _ => new TimeoutException();

        Assert.Equal(new RepairResult(0, false), await RepairAsync());
        Assert.Equal(RepairRemindersHandler.MaxFailuresInARow, _queue.Attempts);
    }

    [Fact]
    public async Task ComputesTheInstantOfConvertedRows_InTheirGroupsZone_FromYesterdayOn()
    {
        var madrid = Uncomputed(Today.AddDays(1), "Europe/Madrid");
        var canary = Uncomputed(Today.AddDays(1), "Atlantic/Canary");
        Uncomputed(Today.AddDays(-2), "Europe/Madrid");
        // Still to come in Pago Pago: 17:30 is 04:30 of today there, an hour before
        var yesterday = Uncomputed(Today.AddDays(-1), "Pacific/Pago_Pago");
        // 20:00 the day before, for the whole day
        var wholeDay = Uncomputed(Today.AddDays(2), "Europe/Madrid", startTime: null, ErrandReminder.DayBefore);

        await RepairAsync();

        Assert.Equal(
            [
                (yesterday, new DateTime(2026, 11, 27, 3, 30, 0, DateTimeKind.Utc)),
                (madrid, new DateTime(2026, 11, 28, 15, 30, 0, DateTimeKind.Utc)),
                (canary, new DateTime(2026, 11, 28, 16, 30, 0, DateTimeKind.Utc)),
                (wholeDay, new DateTime(2026, 11, 28, 19, 0, 0, DateTimeKind.Utc)),
            ],
            _reminders.Computed.OrderBy(c => c.Reminder.Date).ThenBy(c => c.At));
    }

    [Fact]
    public async Task ComputesMoreThanABatch_EachOnce()
    {
        var rows = Enumerable.Range(0, (2 * RepairRemindersHandler.BatchSize) + 5)
            .Select(_ => Uncomputed(Today.AddDays(1), "Europe/Madrid")).ToList();

        await RepairAsync();

        Assert.Equal(rows.Select(r => r.ErrandId).Order(), _reminders.Computed.Select(c => c.Reminder.ErrandId).Order());
    }

    [Fact]
    public async Task FailuresThatAreNotInARow_DoNotEndTheRun()
    {
        var errands = Enumerable.Range(1, 10).Select(i => AddErrand(Today.AddDays(i))).ToList();
        _queue.FailFor = r => errands.FindIndex(t => t.Id == r.ErrandId) % 2 == 0 ? new TimeoutException() : null;

        Assert.Equal(new RepairResult(5, false), await RepairAsync());
    }

    [Fact]
    public async Task AQueueThatHangs_IsAFailure()
    {
        AddErrand();
        _queue.Hang = true;
        var handler = new RepairRemindersHandler(_reminders, _queue, _logger)
        {
            QueueTimeout = TimeSpan.FromMilliseconds(100),
        };

        Assert.Equal(
            new RepairResult(0, false),
            await handler.HandleAsync(Now, CancellationToken.None).WaitAsync(TimeSpan.FromSeconds(10)));
        Assert.Equal(TimeSpan.FromSeconds(15), new RepairRemindersHandler(_reminders, _queue, _logger).QueueTimeout);
    }

    [Fact]
    public async Task AZoneThisMachineDoesNotKnow_IsSkipped()
    {
        Uncomputed(Today.AddDays(1), "Mars/Olympus");
        var fine = Uncomputed(Today.AddDays(1), "Europe/Madrid");

        await RepairAsync();

        Assert.Equal([fine], _reminders.Computed.Select(c => c.Reminder));
        Assert.Contains(_logger.Entries, e => e.Level == LogLevel.Warning);
    }

    private Task<RepairResult> RepairAsync() =>
        new RepairRemindersHandler(_reminders, _queue, _logger).HandleAsync(Now, CancellationToken.None);

    private UncomputedReminder Uncomputed(
        DateOnly date,
        string timeZone,
        TimeOnly? startTime = default,
        ErrandReminder reminder = ErrandReminder.Hour1)
    {
        var row = new UncomputedReminder(
            GroupId, Guid.NewGuid(), date, reminder == ErrandReminder.DayBefore ? startTime : new TimeOnly(17, 30),
            reminder, timeZone);
        _reminders.Uncomputed.Add(row);
        return row;
    }

    private Errand AddErrand(DateOnly? date = null)
    {
        var errand = Errand.Create(
            GroupId,
            new ErrandDetails(
                "Dentista", ErrandCategory.Health, null, null, date ?? Today.AddDays(1), new TimeOnly(17, 30), null, null,
                ErrandRecurrence.None, ErrandReminder.Hour1),
            Guid.NewGuid(),
            Now,
            "Europe/Madrid");
        _store.Errands.Add(errand);
        return errand;
    }
}

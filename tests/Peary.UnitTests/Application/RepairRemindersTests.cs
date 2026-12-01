using Microsoft.Extensions.Logging;
using Peary.Application.Reminders;
using Peary.Domain.Events;
using Peary.Domain.Tasks;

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
    public async Task SchedulesWhatIsNotScheduled_OfTasksAndEvents_Once()
    {
        // More than a batch
        var tasks = Enumerable.Range(0, RepairRemindersHandler.BatchSize + 5).Select(_ => AddTask()).ToList();
        var calendarEvent = AddEvent();

        var first = await RepairAsync();
        var second = await RepairAsync();

        Assert.Equal((new RepairResult(tasks.Count + 1, true), new RepairResult(0, true)), (first, second));
        Assert.Equal(
            tasks.Select(t => t.Id).Append(calendarEvent.Id).Order(), _queue.Scheduled.Select(r => r.ItemId).Order());
        Assert.All(tasks, t => Assert.Equal(t.ReminderAt, t.ReminderScheduledFor));
    }

    [Fact]
    public async Task LeavesPastReminders()
    {
        AddTask(Today.AddDays(-1));

        Assert.Equal(new RepairResult(0, true), await RepairAsync());
    }

    [Fact]
    public async Task OneThatFails_DoesNotStopTheOthers_AndIsTriedAgainNextTime()
    {
        var failing = AddTask();
        var other = AddTask(Today.AddDays(2));
        _queue.FailFor = r => r.ItemId == failing.Id ? new InvalidOperationException("Dentista") : null;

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
            AddTask();
        }

        _queue.FailFor = _ => new TimeoutException();

        AddEvent();

        Assert.Equal(new RepairResult(0, false), await RepairAsync());
        Assert.Equal(RepairRemindersHandler.MaxFailuresInARow, _queue.Attempts);
    }

    [Fact]
    public async Task ComputesTheInstantOfOldRows_InTheirGroupsZone_FromYesterdayOn()
    {
        var madrid = Uncomputed(ReminderKind.Task, Today.AddDays(1), "Europe/Madrid");
        var canary = Uncomputed(ReminderKind.Event, Today.AddDays(1), "Atlantic/Canary");
        Uncomputed(ReminderKind.Task, Today.AddDays(-10), "Europe/Madrid");

        await RepairAsync();

        Assert.Equal(
            [
                (madrid, new DateTime(2026, 11, 28, 15, 30, 0, DateTimeKind.Utc)),
                (canary, new DateTime(2026, 11, 28, 16, 30, 0, DateTimeKind.Utc)),
            ],
            _reminders.Computed);
    }

    [Fact]
    public async Task AZoneThisMachineDoesNotKnow_IsSkipped()
    {
        Uncomputed(ReminderKind.Task, Today.AddDays(1), "Mars/Olympus");
        var fine = Uncomputed(ReminderKind.Task, Today.AddDays(1), "Europe/Madrid");

        await RepairAsync();

        Assert.Equal([fine], _reminders.Computed.Select(c => c.Reminder));
        Assert.Contains(_logger.Entries, e => e.Level == LogLevel.Warning);
    }

    private Task<RepairResult> RepairAsync() =>
        new RepairRemindersHandler(_reminders, _queue, _logger).HandleAsync(Now, CancellationToken.None);

    private UncomputedReminder Uncomputed(ReminderKind kind, DateOnly date, string timeZone)
    {
        var row = new UncomputedReminder(kind, GroupId, Guid.NewGuid(), date, new TimeOnly(17, 30), 60, timeZone);
        _reminders.Uncomputed.Add(row);
        return row;
    }

    private TaskItem AddTask(DateOnly? date = null)
    {
        var task = TaskItem.Create(
            GroupId,
            new TaskDetails(
                "Dentista", null, null, date ?? Today.AddDays(1), new TimeOnly(17, 30), TaskRecurrence.None, 60),
            Guid.NewGuid(),
            Now,
            "Europe/Madrid");
        _store.Tasks.Add(task);
        return task;
    }

    private CalendarEvent AddEvent()
    {
        var day = Today.AddDays(1);
        var calendarEvent = CalendarEvent.Create(
            GroupId,
            new CalendarEventDetails("Tutoría", null, null, day, new TimeOnly(17, 0), day, new TimeOnly(18, 0), [], 60),
            Guid.NewGuid(),
            Now,
            "Europe/Madrid");
        _store.Events.Add(calendarEvent);
        return calendarEvent;
    }
}

using Microsoft.Extensions.Logging;
using Peary.Application.Common;
using Peary.Application.Reminders;
using Peary.Domain.Errands;

namespace Peary.UnitTests.Application;

public class ReminderSchedulerTests
{
    private static readonly DateTime Now = new(2026, 11, 27, 10, 0, 0, DateTimeKind.Utc);
    private static readonly Guid GroupId = Guid.NewGuid();

    private readonly FakeStore _store = new();
    private readonly FakeReminderQueue _queue = new();
    private readonly RepairSignal _repair = new();
    private readonly RecordingLogger<ReminderScheduler> _logger = new();

    [Fact]
    public async Task AFutureReminder_IsScheduled_AndMarked()
    {
        var task = AddTask(new TimeOnly(17, 30));

        await NewScheduler().ScheduleAsync([Reminder.ToSchedule(task)]);

        var at = new DateTime(2026, 11, 27, 16, 30, 0, DateTimeKind.Utc);
        Assert.Equal([new Reminder(GroupId, task.Id, at)], _queue.Scheduled);
        Assert.Equal(at, task.ReminderScheduledFor);
        Assert.Null(Reminder.ToSchedule(task));
        Assert.False(RepairIsRequested());
    }

    [Fact]
    public async Task AReminderWhoseTimeHasPassed_IsNotScheduled()
    {
        // 10:59 and 11:00 in Madrid are now or before
        var past = AddTask(new TimeOnly(10, 59));
        var now = AddTask(new TimeOnly(11, 0));

        await NewScheduler().ScheduleAsync([Reminder.ToSchedule(past), Reminder.ToSchedule(now), null]);

        Assert.Empty(_queue.Scheduled);
        Assert.Null(past.ReminderScheduledFor);
    }

    // It runs after the save: a SaveConflictException would make ConflictRetry run the request again
    [Theory]
    [InlineData(typeof(HttpRequestException))]
    [InlineData(typeof(SaveConflictException))]
    [InlineData(typeof(OperationCanceledException))]
    public async Task AFailure_IsLoggedWithoutItsMessage_NotMarked_AndNotThrown(Type type)
    {
        var failing = AddTask(new TimeOnly(17, 30));
        var other = AddTask(new TimeOnly(18, 0));
        _queue.FailFor = r => r.ErrandId != failing.Id
            ? null
            : type == typeof(SaveConflictException)
                ? new SaveConflictException("Dentista", new InvalidOperationException())
                : (Exception)Activator.CreateInstance(type, "Dentista")!;

        await NewScheduler().ScheduleAsync([Reminder.ToSchedule(failing), Reminder.ToSchedule(other)]);

        Assert.Null(failing.ReminderScheduledFor);
        Assert.NotNull(other.ReminderScheduledFor);
        Assert.True(RepairIsRequested());
        var (level, message, exception) = Assert.Single(_logger.Entries);
        Assert.Equal(LogLevel.Warning, level);
        Assert.Contains(type.Name, message);
        Assert.Contains(failing.Id.ToString(), message);
        Assert.DoesNotContain("Dentista", message);
        Assert.Null(exception);
    }

    [Fact]
    public void ItDelaysTheAnswerASecondAndAHalfAtMost() =>
        Assert.Equal(TimeSpan.FromSeconds(1.5), NewScheduler().Timeout);

    [Fact]
    public async Task AQueueThatHangs_IsAbandonedAfterTheTimeout_OnceForAll()
    {
        _queue.Hang = true;
        var reminders = Enumerable.Range(0, 5).Select(_ => Reminder.ToSchedule(AddTask(new TimeOnly(17, 30)))).ToList();

        await NewScheduler(TimeSpan.FromMilliseconds(100)).ScheduleAsync(reminders).WaitAsync(TimeSpan.FromSeconds(10));

        Assert.Equal(1, _queue.Attempts);
        Assert.Single(_logger.Entries);
        Assert.True(RepairIsRequested());
    }

    private bool RepairIsRequested() => _repair.WaitAsync(default).IsCompleted;

    private Errand AddTask(TimeOnly time)
    {
        var task = Errand.Create(
            GroupId,
            new ErrandDetails(
                "Dentista", ErrandCategory.Health, null, null, new DateOnly(2026, 11, 27), time, null, null,
                ErrandRecurrence.None, ErrandReminder.AtStart),
            Guid.NewGuid(),
            Now,
            "Europe/Madrid");
        _store.Errands.Add(task);
        return task;
    }

    private ReminderScheduler NewScheduler(TimeSpan? timeout = null)
    {
        var reminders = new FakeReminders(_store);
        var time = new FixedTime(Now);
        return timeout is { } value
            ? new ReminderScheduler(_queue, reminders, _repair, time, _logger) { Timeout = value }
            : new ReminderScheduler(_queue, reminders, _repair, time, _logger);
    }
}

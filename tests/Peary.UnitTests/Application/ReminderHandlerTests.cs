using Peary.Application.Common;
using Peary.Application.Events;
using Peary.Application.Groups;
using Peary.Application.Reminders;
using Peary.Application.Tasks;
using Peary.Domain.Events;
using Peary.Domain.Groups;
using Peary.Domain.Tasks;
using Peary.Domain.Users;

namespace Peary.UnitTests.Application;

/// <summary>Which reminders each change puts in the queue, once it is saved.</summary>
public class ReminderHandlerTests
{
    private const string Madrid = "Europe/Madrid";
    private static readonly DateTime Now = new(2026, 11, 25, 10, 0, 0, DateTimeKind.Utc);
    private static readonly DateOnly Friday = new(2026, 11, 27);

    private readonly FakeStore _store = new();
    private readonly FakeCurrentUser _caller = new();
    private readonly FixedTime _time = new(Now);
    private readonly GroupContext _context = new();
    private readonly RecordingScheduler _scheduler = new();
    private readonly RecordingNotifier _notifier;

    public ReminderHandlerTests() => _notifier = new RecordingNotifier(_scheduler);

    [Fact]
    public async Task CreatingATask_SchedulesItsReminder()
    {
        await EnterGroupAsync();

        var created = await CreateTask().HandleAsync(
            new CreateTaskRequest("Dentista", null, null, "2026-11-27", "17:30", null, 60), default);

        Assert.Equal(
            [new Reminder(ReminderKind.Task, _context.GroupId, created.TaskId, Utc(27, 15, 30))], _scheduler.Scheduled);
    }

    [Fact]
    public async Task ASlowQueue_DoesNotDelayThePushOfTheAssignment()
    {
        await EnterGroupAsync();
        var luis = Guid.NewGuid();
        _store.Groups[0].AddMember(luis, Now);
        var assignee = luis.ToString();

        var created = await CreateTask().HandleAsync(
            new CreateTaskRequest("Dentista", null, assignee, "2026-11-27", "17:30", null, 60), default);
        Assert.Equal(0, Assert.Single(_notifier.ScheduledBefore));

        _scheduler.Scheduled.Clear();
        await ChangeTask().HandleAsync(
            created.TaskId,
            new ChangeTaskRequest(
                default, default, new Optional<string?>(null), default, new Optional<string?>("18:00"), default, default),
            default);
        _scheduler.Scheduled.Clear();
        await ChangeTask().HandleAsync(
            created.TaskId,
            new ChangeTaskRequest(
                default, default, new Optional<string?>(assignee), default, default, default, default),
            default);
        Assert.Equal([0, 0], _notifier.ScheduledBefore);
        Assert.Single(_scheduler.Scheduled);
    }

    [Fact]
    public async Task ATaskWithoutReminder_SchedulesNothing()
    {
        await EnterGroupAsync();

        await CreateTask().HandleAsync(
            new CreateTaskRequest("Dentista", null, null, "2026-11-27", "17:30", null, null), default);

        Assert.Empty(_scheduler.Scheduled);
    }

    [Fact]
    public async Task NothingIsScheduled_WhenTheSaveFails()
    {
        await EnterGroupAsync();
        _store.ConflictsToThrow = 1;

        await Assert.ThrowsAsync<SaveConflictException>(() => CreateTask().HandleAsync(
            new CreateTaskRequest("Dentista", null, null, "2026-11-27", "17:30", null, 60), default));

        Assert.Empty(_scheduler.Scheduled);
    }

    [Fact]
    public async Task NothingIsScheduled_WhenTheSaveOfAnyOtherChangeFails()
    {
        await EnterGroupAsync();
        var task = AddTask(60);
        var weekly = AddTask(60, TaskRecurrence.Weekly);
        var done = AddTask(60);
        done.Complete(_caller.ObjectId, Now, null);
        var calendarEvent = AddEvent(60);
        var later = new Optional<string?>("18:00");
        Func<Task>[] changes =
        [
            () => ChangeTask().HandleAsync(
                task.Id, new ChangeTaskRequest(default, default, default, default, later, default, default), default),
            () => CompleteTask().HandleAsync(weekly.Id, default),
            () => ReopenTask().HandleAsync(done.Id, default),
            () => CreateEvent().HandleAsync(
                new CreateEventRequest("Tutoría", null, null, "2026-11-27", "17:30", null, "18:00", null, 60), default),
            () => ChangeEvent().HandleAsync(
                calendarEvent.Id,
                new ChangeEventRequest(
                    default, default, default, default, new Optional<string?>("17:00"), default, default, default, default),
                default),
            () => ChangeGroup().HandleAsync(new ChangeGroupRequest(null, "Atlantic/Canary"), default),
        ];

        foreach (var change in changes)
        {
            _store.ConflictsToThrow = 1;
            await Assert.ThrowsAsync<SaveConflictException>(change);
        }

        Assert.Empty(_scheduler.Scheduled);
    }

    // Yesterday's here is still to come somewhere: 24 hours between the farthest zones, and more
    [Fact]
    public async Task ChangingTheGroupsZone_MovesWhatWasYesterdays()
    {
        await EnterGroupAsync();
        var yesterday = DateOnly.FromDateTime(Now).AddDays(-1);
        var task = AddTask(0, on: yesterday);
        var calendarEvent = AddEvent(0, yesterday);
        var old = AddTask(0, on: yesterday.AddDays(-1));

        await ChangeGroup().HandleAsync(new ChangeGroupRequest(null, "Pacific/Pago_Pago"), default);

        Assert.Equal((Utc(25, 4, 30), Utc(25, 4, 30)), (task.ReminderAt, calendarEvent.ReminderAt));
        Assert.Equal(Utc(23, 16, 30), old.ReminderAt);
    }

    [Fact]
    public async Task ChangingATask_SchedulesTheNewInstant_WithAnyFieldOfIt()
    {
        await EnterGroupAsync();
        var task = AddTask(60);

        await ChangeTask().HandleAsync(
            task.Id,
            new ChangeTaskRequest(default, default, default, default, new Optional<string?>("18:00"), default, default),
            default);
        Assert.Equal(Utc(27, 16, 0), Assert.Single(_scheduler.Scheduled).At);

        _scheduler.Scheduled.Clear();
        await ChangeTask().HandleAsync(
            task.Id,
            new ChangeTaskRequest(default, default, default, default, default, default, new Optional<int?>(0)), default);
        Assert.Equal(Utc(27, 17, 0), Assert.Single(_scheduler.Scheduled).At);

        _scheduler.Scheduled.Clear();
        await ChangeTask().HandleAsync(
            task.Id,
            new ChangeTaskRequest(default, default, default, default, default, default, new Optional<int?>(null)),
            default);
        Assert.Empty(_scheduler.Scheduled);
    }

    [Fact]
    public async Task CompletingARepeatingTask_SchedulesTheNextOnes_AndReopeningItsOwn()
    {
        await EnterGroupAsync();
        var task = AddTask(60, TaskRecurrence.Weekly);

        var completed = await CompleteTask().HandleAsync(task.Id, default);

        Assert.Equal(
            [new Reminder(ReminderKind.Task, _context.GroupId, completed.Next!.TaskId, new DateTime(2026, 12, 4, 15, 30, 0, DateTimeKind.Utc))],
            _scheduler.Scheduled);

        _scheduler.Scheduled.Clear();
        await ReopenTask().HandleAsync(task.Id, default);
        Assert.Equal(
            [new Reminder(ReminderKind.Task, _context.GroupId, task.Id, Utc(27, 15, 30))], _scheduler.Scheduled);
    }

    [Fact]
    public async Task CreatingAndChangingAnEvent_SchedulesItsReminder()
    {
        await EnterGroupAsync();

        var created = await CreateEvent().HandleAsync(
            new CreateEventRequest("Tutoría", null, null, "2026-11-27", "17:30", null, "18:00", null, 60), default);
        Assert.Equal(
            [new Reminder(ReminderKind.Event, _context.GroupId, created.EventId, Utc(27, 15, 30))],
            _scheduler.Scheduled);

        _scheduler.Scheduled.Clear();
        await ChangeEvent().HandleAsync(
            created.EventId,
            new ChangeEventRequest(
                default, default, default, default, new Optional<string?>("17:00"), default, default, default, default),
            default);
        Assert.Equal(Utc(27, 15, 0), Assert.Single(_scheduler.Scheduled).At);
    }

    [Fact]
    public async Task ChangingTheGroupsZone_MovesTheRemindersOfItsOpenTasksAndItsEvents_Only()
    {
        await EnterGroupAsync();
        var open = AddTask(60);
        var done = AddTask(60);
        done.Complete(_caller.ObjectId, Now, null);
        var without = AddTask(null);
        var calendarEvent = AddEvent(60);
        var old = AddEvent(60, Friday.AddDays(-30));
        var elsewhere = TaskItem.Create(Guid.NewGuid(), open.Details, _caller.ObjectId, Now, Madrid);
        _store.Tasks.Add(elsewhere);

        await ChangeGroup().HandleAsync(new ChangeGroupRequest(null, "Atlantic/Canary"), default);

        Assert.Equal((Utc(27, 16, 30), Utc(27, 16, 30)), (open.ReminderAt, calendarEvent.ReminderAt));
        Assert.Equal((null, null), (done.ReminderAt, without.ReminderAt));
        Assert.Equal(Utc(27, 15, 30), elsewhere.ReminderAt);
        Assert.Equal(new[] { open.Id, calendarEvent.Id }.Order(), _scheduler.Scheduled.Select(r => r.ItemId).Order());
        // Long gone: nothing can ring
        Assert.Equal(new DateTime(2026, 10, 28, 15, 30, 0, DateTimeKind.Utc), old.ReminderAt);
    }

    [Fact]
    public async Task RenamingTheGroup_OrTheSameZone_SchedulesNothing()
    {
        await EnterGroupAsync();
        AddTask(60);

        await ChangeGroup().HandleAsync(new ChangeGroupRequest("Otra", Madrid), default);

        Assert.Empty(_scheduler.Scheduled);
    }

    private static DateTime Utc(int day, int hour, int minute) =>
        new(2026, 11, day, hour, minute, 0, DateTimeKind.Utc);

    private async Task EnterGroupAsync()
    {
        _store.Users.Add(User.Create(_caller.ObjectId, "Ana", "ana@example.com", Now));
        var group = Group.Create("Casa", Madrid, _caller.ObjectId, Now);
        _store.Groups.Add(group);
        await new GroupAccess(_caller, _store, _context).EnterAsync(group.Id, false, default);
    }

    private TaskItem AddTask(int? reminder, TaskRecurrence recurrence = TaskRecurrence.None, DateOnly? on = null)
    {
        var task = TaskItem.Create(
            _context.GroupId,
            new TaskDetails("Dentista", null, null, on ?? Friday, new TimeOnly(17, 30), recurrence, reminder),
            _caller.ObjectId,
            Now,
            Madrid);
        _store.Tasks.Add(task);
        return task;
    }

    private CalendarEvent AddEvent(int? reminder, DateOnly? on = null)
    {
        var day = on ?? Friday;
        var calendarEvent = CalendarEvent.Create(
            _context.GroupId,
            new CalendarEventDetails(
                "Tutoría", null, null, day, new TimeOnly(17, 30), day, new TimeOnly(18, 0), [], reminder),
            _caller.ObjectId,
            Now,
            Madrid);
        _store.Events.Add(calendarEvent);
        return calendarEvent;
    }

    private CreateTaskHandler CreateTask() =>
        new(_context, _store, _store, new(_store, _store), _notifier, _scheduler, _store, _time);

    private ChangeTaskHandler ChangeTask() =>
        new(_context, _store, _store, new(_store, _store), _notifier, _scheduler, _store, _time);

    private CompleteTaskHandler CompleteTask() =>
        new(_context, _store, _store, new(_store, _store), _scheduler, _store, _time);

    private ReopenTaskHandler ReopenTask() =>
        new(_context, _store, _store, new(_store, _store), _scheduler, _store, _time);

    private CreateEventHandler CreateEvent() =>
        new(_context, _store, _store, new(_store), _scheduler, _store, _time);

    private ChangeEventHandler ChangeEvent() =>
        new(_context, _store, _store, new(_store), _scheduler, _store, _time);

    private ChangeGroupHandler ChangeGroup() =>
        new(_context, _store, _store, _store, new(_store), _scheduler, _store, _time);

    /// <summary>How many reminders were scheduled before each push.</summary>
    private sealed class RecordingNotifier(RecordingScheduler scheduler) : ITaskNotifier
    {
        public List<int> ScheduledBefore { get; } = [];

        public Task TaskAssignedAsync(TaskItem task, Guid assignedById, CancellationToken cancellationToken)
        {
            ScheduledBefore.Add(scheduler.Scheduled.Count);
            return Task.CompletedTask;
        }
    }
}

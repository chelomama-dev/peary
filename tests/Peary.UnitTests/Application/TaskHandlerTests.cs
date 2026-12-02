using Peary.Application.Common;
using Peary.Application.Groups;
using Peary.Application.Tasks;
using Peary.Domain.Common;
using Peary.Domain.Events;
using Peary.Domain.Groups;
using Peary.Domain.Tasks;
using Peary.Domain.Users;

namespace Peary.UnitTests.Application;

public class TaskHandlerTests
{
    // 23:30 UTC on Nov 28 is already Nov 29 in Madrid
    private static readonly DateTime Now = new(2026, 11, 28, 23, 30, 0, DateTimeKind.Utc);

    private readonly FakeStore _store = new();
    private readonly FakeCurrentUser _caller = new();
    private readonly FixedTime _time = new(Now);
    private readonly GroupContext _context = new();
    private readonly RecordingNotifier _notifier = new();
    private readonly Guid _luis = Guid.NewGuid();

    private TaskResponseBuilder Responses => new(_store, _store);

    [Fact]
    public async Task Create_WithOnlyATitle_DefaultsTheRest()
    {
        await EnterGroupAsync();

        var task = await NewCreateHandler().HandleAsync(
            new CreateTaskRequest(" Comprar pan ", null, null, null, null, null, null), CancellationToken.None);

        Assert.Equal("Comprar pan", task.Title);
        Assert.Equal(("none", "open"), (task.Recurrence, task.Status));
        Assert.Null(task.Assignee);
        Assert.Equal(new TaskPersonResponse(_caller.ObjectId, "Ana"), task.CreatedBy);
        Assert.Equal(1, _store.Saves);
    }

    [Fact]
    public async Task Create_ReportsEveryInvalidFieldAtOnce()
    {
        await EnterGroupAsync();

        var error = await Assert.ThrowsAsync<ValidationException>(() => NewCreateHandler().HandleAsync(
            new CreateTaskRequest(null, null, Guid.NewGuid().ToString(), "28/11/2026", "5pm", "yearly", 20000),
            CancellationToken.None));

        Assert.Equal(
            ["assigneeId", "dueDate", "dueTime", "recurrence", "reminderMinutesBefore", "title"],
            error.Errors.Keys.Order());
        Assert.Empty(_store.Tasks);
    }

    [Theory]
    [InlineData(null, "17:30", null, null, "dueTime")]
    [InlineData(null, null, "daily", null, "recurrence")]
    [InlineData("2026-12-01", null, null, 10, "reminderMinutesBefore")]
    public async Task Create_BreakingARuleBetweenFields_IsAValidationError(
        string? dueDate, string? dueTime, string? recurrence, int? reminder, string field)
    {
        await EnterGroupAsync();

        var error = await Assert.ThrowsAsync<ValidationException>(() => NewCreateHandler().HandleAsync(
            new CreateTaskRequest("Tarea", null, null, dueDate, dueTime, recurrence, reminder), CancellationToken.None));

        Assert.Equal([field], error.Errors.Keys);
    }

    [Fact]
    public async Task Create_AssignedToSomeoneElse_NotifiesThem_ButNotWhenAssigningMyself()
    {
        await EnterGroupAsync();

        var forLuis = await NewCreateHandler().HandleAsync(
            new CreateTaskRequest("Tarea", null, _luis.ToString(), null, null, null, null), CancellationToken.None);
        await NewCreateHandler().HandleAsync(
            new CreateTaskRequest("Tarea", null, _caller.ObjectId.ToString(), null, null, null, null),
            CancellationToken.None);

        var notified = Assert.Single(_notifier.Assigned);
        Assert.Equal((forLuis.TaskId, _caller.ObjectId), (notified.Task.Id, notified.By));
    }

    [Fact]
    public async Task Change_OnlyTheFieldsSent_AndNullClearsANullableOne()
    {
        await EnterGroupAsync();
        var task = AddTask(new TaskDetails(
            "Dentista", "Tarjeta", _luis, new DateOnly(2026, 12, 4), new TimeOnly(17, 30), TaskRecurrence.None, 60));

        var changed = await NewChangeHandler().HandleAsync(
            task.Id,
            new ChangeTaskRequest(default, new Optional<string?>(null), default, default, default, default, default),
            CancellationToken.None);

        Assert.Null(changed.Notes);
        Assert.Equal(("Dentista", "2026-12-04", "17:30", 60), (changed.Title, changed.DueDate, changed.DueTime, changed.ReminderMinutesBefore));
        Assert.Equal(_luis, changed.Assignee?.UserId);
        Assert.Empty(_notifier.Assigned);
    }

    [Fact]
    public async Task Change_ClearingTheDateOfATimedTask_IsAValidationErrorOnTheTime()
    {
        await EnterGroupAsync();
        var task = AddTask(new TaskDetails(
            "Dentista", null, null, new DateOnly(2026, 12, 4), new TimeOnly(17, 30), TaskRecurrence.None, null));

        var error = await Assert.ThrowsAsync<ValidationException>(() => NewChangeHandler().HandleAsync(
            task.Id,
            new ChangeTaskRequest(default, default, default, new Optional<string?>(null), default, default, default),
            CancellationToken.None));

        Assert.Equal(["dueTime"], error.Errors.Keys);
    }

    [Fact]
    public async Task Change_TheAssignee_NotifiesTheNewOneOnly()
    {
        await EnterGroupAsync();
        var task = AddTask(new TaskDetails("Tarea", null, null, null, null, TaskRecurrence.None, null));
        var assignLuis = new ChangeTaskRequest(default, default, _luis.ToString(), default, default, default, default);

        await NewChangeHandler().HandleAsync(task.Id, assignLuis, CancellationToken.None);
        await NewChangeHandler().HandleAsync(task.Id, assignLuis, CancellationToken.None);

        Assert.Single(_notifier.Assigned);
    }

    [Fact]
    public async Task Change_ADoneTask_IsAConflict_WhateverWasSent()
    {
        await EnterGroupAsync();
        var task = AddTask(new TaskDetails("Tarea", null, null, null, null, TaskRecurrence.None, null));
        task.Complete(_caller.ObjectId, Now, DateOnly.FromDateTime(Now));

        await Assert.ThrowsAsync<DomainException>(() => NewChangeHandler().HandleAsync(
            task.Id,
            new ChangeTaskRequest(new Optional<string?>(""), default, default, default, default, default, default),
            CancellationToken.None));
    }

    [Fact]
    public async Task Complete_ARepeatingOverdueTask_SchedulesTheNextFromTodayInTheGroupsTimeZone()
    {
        await EnterGroupAsync("Europe/Madrid");
        var task = AddTask(new TaskDetails("Tirar la basura", null, null, new DateOnly(2026, 11, 20), null, TaskRecurrence.Daily, null));

        var result = await NewCompleteHandler().HandleAsync(task.Id, CancellationToken.None);

        Assert.Equal("done", result.Completed.Status);
        Assert.Equal(_caller.ObjectId, result.Completed.CompletedBy?.UserId);
        // Already Nov 29 in Madrid, although it's still Nov 28 in UTC
        Assert.Equal("2026-11-29", result.Next?.DueDate);
        Assert.Equal(2, _store.Tasks.Count);
    }

    [Fact]
    public async Task Complete_InAGroupBehindUtc_UsesItsOwnToday()
    {
        await EnterGroupAsync("America/New_York");
        var task = AddTask(new TaskDetails("Tirar la basura", null, null, new DateOnly(2026, 11, 20), null, TaskRecurrence.Daily, null));

        var result = await NewCompleteHandler().HandleAsync(task.Id, CancellationToken.None);

        Assert.Equal("2026-11-28", result.Next?.DueDate);
    }

    [Fact]
    public async Task Complete_AgainAfterReopening_ReturnsTheSameNext()
    {
        await EnterGroupAsync();
        var task = AddTask(new TaskDetails("Regar", null, null, new DateOnly(2026, 12, 1), null, TaskRecurrence.Weekly, null));

        var first = await NewCompleteHandler().HandleAsync(task.Id, CancellationToken.None);
        await new ReopenTaskHandler(_context, _store, _store, Responses, new RecordingScheduler(), _store, _time).HandleAsync(task.Id, CancellationToken.None);
        var second = await NewCompleteHandler().HandleAsync(task.Id, CancellationToken.None);

        Assert.Equal(first.Next!.TaskId, second.Next!.TaskId);
        Assert.Equal(2, _store.Tasks.Count);
    }

    [Fact]
    public async Task Complete_AgainAfterReopeningAndStoppingTheRepeat_HasNoNext()
    {
        await EnterGroupAsync();
        var task = AddTask(new TaskDetails("Regar", null, null, new DateOnly(2026, 12, 1), null, TaskRecurrence.Weekly, null));
        await NewCompleteHandler().HandleAsync(task.Id, CancellationToken.None);
        await NewReopenHandler().HandleAsync(task.Id, CancellationToken.None);
        await NewChangeHandler().HandleAsync(
            task.Id,
            new ChangeTaskRequest(default, default, default, default, default, "none", default),
            CancellationToken.None);

        var again = await NewCompleteHandler().HandleAsync(task.Id, CancellationToken.None);

        Assert.Null(again.Next);
        Assert.Equal(2, _store.Tasks.Count);
    }

    [Fact]
    public async Task Complete_AgainAfterTheNextWasDeleted_HasNoNext_AndCreatesNone()
    {
        await EnterGroupAsync();
        var task = AddTask(new TaskDetails("Regar", null, null, new DateOnly(2026, 12, 1), null, TaskRecurrence.Weekly, null));
        var first = await NewCompleteHandler().HandleAsync(task.Id, CancellationToken.None);
        await NewReopenHandler().HandleAsync(task.Id, CancellationToken.None);
        await new DeleteTaskHandler(_context, _store, _store).HandleAsync(first.Next!.TaskId, CancellationToken.None);

        var again = await NewCompleteHandler().HandleAsync(task.Id, CancellationToken.None);

        Assert.Null(again.Next);
        Assert.Equal([task.Id], _store.Tasks.Select(t => t.Id));
    }

    [Theory]
    [InlineData("dueDate", "2026-12-08")]
    [InlineData("recurrence", "daily")]
    public async Task Complete_AgainAfterReopeningAndChangingTheSeries_CreatesAFreshNext(string field, string value)
    {
        await EnterGroupAsync();
        var task = AddTask(new TaskDetails("Regar", null, null, new DateOnly(2026, 12, 1), null, TaskRecurrence.Weekly, null));
        var first = await NewCompleteHandler().HandleAsync(task.Id, CancellationToken.None);
        await NewReopenHandler().HandleAsync(task.Id, CancellationToken.None);
        await NewChangeHandler().HandleAsync(
            task.Id,
            field == "dueDate"
                ? new ChangeTaskRequest(default, default, default, value, default, default, default)
                : new ChangeTaskRequest(default, default, default, default, default, value, default),
            CancellationToken.None);

        var again = await NewCompleteHandler().HandleAsync(task.Id, CancellationToken.None);

        Assert.NotNull(again.Next);
        Assert.NotEqual(first.Next!.TaskId, again.Next.TaskId);
        Assert.Equal(field == "dueDate" ? "2026-12-15" : "2026-12-02", again.Next.DueDate);
        Assert.Equal(3, _store.Tasks.Count);
    }

    [Theory]
    [InlineData("1999-12-31")]
    [InlineData("2101-01-01")]
    [InlineData("0001-01-01")]
    [InlineData("9999-12-31")]
    public async Task Create_OrChange_WithADueDateOutOfRange_IsAValidationErrorOnTheDate(string dueDate)
    {
        await EnterGroupAsync();
        var task = AddTask(new TaskDetails("Regar", null, null, new DateOnly(2026, 12, 1), null, TaskRecurrence.Weekly, null));

        var create = await Assert.ThrowsAsync<ValidationException>(() => NewCreateHandler().HandleAsync(
            new CreateTaskRequest("Tarea", null, null, dueDate, "10:00", "daily", 5), CancellationToken.None));
        var change = await Assert.ThrowsAsync<ValidationException>(() => NewChangeHandler().HandleAsync(
            task.Id,
            new ChangeTaskRequest(default, default, default, dueDate, default, default, default),
            CancellationToken.None));

        Assert.Equal(["dueDate"], create.Errors.Keys);
        Assert.Equal(["dueDate"], change.Errors.Keys);
    }

    [Fact]
    public async Task Create_AtTheEdgesOfTheDueDateRange_Works()
    {
        await EnterGroupAsync();

        var first = await NewCreateHandler().HandleAsync(
            new CreateTaskRequest("Tarea", null, null, "2000-01-01", null, null, null), CancellationToken.None);
        var last = await NewCreateHandler().HandleAsync(
            new CreateTaskRequest("Tarea", null, null, "2100-12-31", null, null, null), CancellationToken.None);

        Assert.Equal(("2000-01-01", "2100-12-31"), (first.DueDate, last.DueDate));
    }

    [Fact]
    public async Task Change_AndComplete_WithoutAssigningOrANextTask_DoNotNeedTheGroup()
    {
        await EnterGroupAsync();
        var task = AddTask(new TaskDetails("Tarea", null, _luis, null, null, TaskRecurrence.None, null));
        _store.Groups.Clear();

        var changed = await NewChangeHandler().HandleAsync(
            task.Id,
            new ChangeTaskRequest("Otra", default, new Optional<string?>(null), default, default, default, default),
            CancellationToken.None);
        var completed = await NewCompleteHandler().HandleAsync(task.Id, CancellationToken.None);

        Assert.Equal(("Otra", null), (changed.Title, changed.Assignee));
        Assert.Equal("done", completed.Completed.Status);
    }

    [Fact]
    public async Task List_WithBadParameters_ReportsEachOne()
    {
        await EnterGroupAsync();

        var error = await Assert.ThrowsAsync<ValidationException>(() => new ListTasksHandler(_context, _store, Responses)
            .HandleAsync(new ListTasksRequest("closed", "someone", "not-a-cursor", "0"), CancellationToken.None));

        Assert.Equal(["assignee", "cursor", "limit", "status"], error.Errors.Keys.Order());
    }

    [Fact]
    public async Task List_ACursorOfTheOtherStatus_IsRejected()
    {
        await EnterGroupAsync();
        var task = AddTask(new TaskDetails("Tarea", null, null, null, null, TaskRecurrence.None, null));
        var openCursor = TaskListPosition.Of(task).ToCursor();

        var error = await Assert.ThrowsAsync<ValidationException>(() => new ListTasksHandler(_context, _store, Responses)
            .HandleAsync(new ListTasksRequest("done", null, openCursor, null), CancellationToken.None));

        Assert.Equal(["cursor"], error.Errors.Keys);
    }

    [Fact]
    public async Task List_WithABadStatus_DoesNotAlsoBlameTheCursor()
    {
        await EnterGroupAsync();
        var task = AddTask(new TaskDetails("Tarea", null, null, null, null, TaskRecurrence.None, null));
        var openCursor = TaskListPosition.Of(task).ToCursor();

        var error = await Assert.ThrowsAsync<ValidationException>(() => new ListTasksHandler(_context, _store, Responses)
            .HandleAsync(new ListTasksRequest("closed", null, openCursor, null), CancellationToken.None));

        Assert.Equal(["status"], error.Errors.Keys);
    }

    [Theory]
    [InlineData("2026-12-01", "2026-11-30", "to")]
    [InlineData("2026-01-01", "2027-01-03", "to")]
    [InlineData("01/12/2026", null, "from")]
    [InlineData(null, "2026-13-01", "to")]
    public async Task List_ABadRange_IsRejected(string? from, string? to, string field)
    {
        await EnterGroupAsync();

        var error = await Assert.ThrowsAsync<ValidationException>(() => new ListTasksHandler(_context, _store, Responses)
            .HandleAsync(new ListTasksRequest("all", null, null, null, from, to), CancellationToken.None));

        Assert.Equal([field], error.Errors.Keys);
    }

    [Fact]
    public async Task List_All_InARange_HasOpenAndDoneTasksDueInIt()
    {
        await EnterGroupAsync();
        var open = AddTask(new TaskDetails("Abierta", null, null, new DateOnly(2026, 12, 2), null, TaskRecurrence.None, null));
        var done = AddTask(new TaskDetails("Hecha", null, null, new DateOnly(2026, 12, 3), null, TaskRecurrence.None, null));
        done.Complete(_luis, Now, null);
        AddTask(new TaskDetails("Sin fecha", null, null, null, null, TaskRecurrence.None, null));
        AddTask(new TaskDetails("Enero", null, null, new DateOnly(2027, 1, 1), null, TaskRecurrence.None, null));

        var list = await new ListTasksHandler(_context, _store, Responses)
            .HandleAsync(new ListTasksRequest("all", null, null, null, "2026-12-01", "2026-12-31"), CancellationToken.None);

        Assert.Equal(new[] { open.Id, done.Id }.Order(), list.Items.Select(t => t.TaskId).Order());
    }

    [Fact]
    public void Cursor_OfTheListOfAllTasks_KeepsTheDueDateOfADoneTask()
    {
        var task = TaskItem.Create(
            Guid.NewGuid(),
            new TaskDetails("Hecha", null, null, new DateOnly(2026, 12, 3), null, TaskRecurrence.None, null),
            _luis,
            Now);
        task.Complete(_luis, Now, null);

        var position = TaskListPosition.Of(task, status: null);

        Assert.True(TaskListPosition.TryParse(position.ToCursor(), out var parsed));
        Assert.Equal(position, parsed);
        Assert.Null(parsed.Status);
        Assert.Equal(new DateOnly(2026, 12, 3), parsed.DueDate);
    }

    [Theory]
    [InlineData(" 5")]
    [InlineData("+5")]
    [InlineData("5.0")]
    [InlineData("1,000")]
    public async Task List_ALimitThatIsNotPlainDigits_IsRejected(string limit)
    {
        await EnterGroupAsync();

        var error = await Assert.ThrowsAsync<ValidationException>(() => new ListTasksHandler(_context, _store, Responses)
            .HandleAsync(new ListTasksRequest(null, null, null, limit), CancellationToken.None));

        Assert.Equal(["limit"], error.Errors.Keys);
    }

    [Fact]
    public void Cursor_OfAnOpenTaskWithATimeButNoDate_IsRejected()
    {
        // Tampered: TaskListPosition.Of never makes one, since a due time needs a due date
        var tampered = new TaskListPosition(TaskItemStatus.Open, null, new TimeOnly(17, 30), Now, Guid.NewGuid());
        var done = new TaskListPosition(TaskItemStatus.Done, new DateOnly(2026, 11, 28), null, Now, Guid.NewGuid());

        Assert.False(TaskListPosition.TryParse(tampered.ToCursor(), out _));
        Assert.False(TaskListPosition.TryParse(done.ToCursor(), out _));
    }

    [Fact]
    public void Cursor_RoundTrips()
    {
        var position = new TaskListPosition(
            TaskItemStatus.Open, new DateOnly(2026, 11, 28), new TimeOnly(17, 30), Now.AddTicks(1234567), Guid.NewGuid());

        Assert.True(TaskListPosition.TryParse(position.ToCursor(), out var parsed));
        Assert.Equal(position, parsed);
    }

    [Fact]
    public async Task RemoveMember_UnassignsTheirTasks_InThisGroupOnly()
    {
        var group = await EnterGroupAsync();
        var theirs = AddTask(new TaskDetails("Suya", null, _luis, null, null, TaskRecurrence.None, null));
        var done = AddTask(new TaskDetails("Hecha", null, _luis, null, null, TaskRecurrence.None, null));
        done.Complete(_luis, Now, DateOnly.FromDateTime(Now));
        var mine = AddTask(new TaskDetails("Mía", null, _caller.ObjectId, null, null, TaskRecurrence.None, null));
        var elsewhere = TaskItem.Create(
            Guid.NewGuid(), new TaskDetails("Otra casa", null, _luis, null, null, TaskRecurrence.None, null), _luis, Now);
        _store.Tasks.Add(elsewhere);

        await new RemoveMemberHandler(_context, _store, _store, _store, _store, _time).HandleAsync(_luis, CancellationToken.None);

        Assert.False(group.IsMember(_luis));
        Assert.Null(theirs.AssigneeId);
        Assert.Null(done.AssigneeId);
        Assert.Equal(_luis, done.CompletedById);
        Assert.Equal(_caller.ObjectId, mine.AssigneeId);
        Assert.Equal(_luis, elsewhere.AssigneeId);
        Assert.Equal(1, _store.Saves);
    }

    [Fact]
    public async Task RemoveMember_TakesThemOutOfTheGroupsEvents()
    {
        await EnterGroupAsync();
        var start = new DateOnly(2026, 12, 3);
        var withBoth = CalendarEvent.Create(
            _context.GroupId,
            new CalendarEventDetails("Tutoría", null, null, start, null, start, null, [_luis, _caller.ObjectId], null),
            _caller.ObjectId,
            Now);
        var elsewhere = CalendarEvent.Create(
            Guid.NewGuid(),
            new CalendarEventDetails("Otra casa", null, null, start, null, start, null, [_luis], null),
            _luis,
            Now);
        _store.Events.AddRange([withBoth, elsewhere]);

        await new RemoveMemberHandler(_context, _store, _store, _store, _store, _time).HandleAsync(_luis, CancellationToken.None);

        Assert.Equal([_caller.ObjectId], withBoth.Participants.Select(p => p.UserId));
        Assert.Equal([_luis], elsewhere.Participants.Select(p => p.UserId));
    }

    [Fact]
    public async Task RemoveMember_TheLastOne_DeletesTheGroupsTasks()
    {
        var group = Group.Create("Casa", "Europe/Madrid", _caller.ObjectId, Now);
        _store.Groups.Add(group);
        await new GroupAccess(_caller, _store, _context).EnterAsync(group.Id, false, CancellationToken.None);
        AddTask(new TaskDetails("Tarea", null, _caller.ObjectId, null, null, TaskRecurrence.None, null));

        await new RemoveMemberHandler(_context, _store, _store, _store, _store, _time)
            .HandleAsync(_caller.ObjectId, CancellationToken.None);

        Assert.Empty(_store.Groups);
        Assert.Empty(_store.Tasks);
    }

    // Helpers -----------------------------------------------------------------------------------------------------

    /// <summary>A group with the caller (admin) and Luis (member), entered as the caller.</summary>
    private async Task<Group> EnterGroupAsync(string timeZone = "Europe/Madrid")
    {
        _store.Users.Add(User.Create(_caller.ObjectId, _caller.Name, _caller.Email, Now));
        _store.Users.Add(User.Create(_luis, "Luis", "luis@example.com", Now));
        var group = Group.Create("Casa", timeZone, _caller.ObjectId, Now);
        group.AddMember(_luis, Now);
        _store.Groups.Add(group);

        await new GroupAccess(_caller, _store, _context).EnterAsync(group.Id, false, CancellationToken.None);
        return group;
    }

    private TaskItem AddTask(TaskDetails details)
    {
        var task = TaskItem.Create(
            _context.GroupId, details, _caller.ObjectId, Now, _store.Groups.Single(g => g.Id == _context.GroupId).TimeZone);
        _store.Tasks.Add(task);
        return task;
    }

    private CreateTaskHandler NewCreateHandler() =>
        new(_context, _store, _store, Responses, _notifier, new RecordingScheduler(), _store, _time);

    private ChangeTaskHandler NewChangeHandler() =>
        new(_context, _store, _store, Responses, _notifier, new RecordingScheduler(), _store, _time);

    private CompleteTaskHandler NewCompleteHandler() =>
        new(_context, _store, _store, Responses, new RecordingScheduler(), _store, _time);

    private ReopenTaskHandler NewReopenHandler() =>
        new(_context, _store, _store, Responses, new RecordingScheduler(), _store, _time);

    private sealed class RecordingNotifier : ITaskNotifier
    {
        public List<(TaskItem Task, Guid By)> Assigned { get; } = [];

        public Task TaskAssignedAsync(TaskItem task, Guid assignedById, CancellationToken cancellationToken)
        {
            Assigned.Add((task, assignedById));
            return Task.CompletedTask;
        }
    }
}

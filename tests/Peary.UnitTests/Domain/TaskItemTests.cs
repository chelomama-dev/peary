using Peary.Domain.Common;
using Peary.Domain.Tasks;

namespace Peary.UnitTests.Domain;

public class TaskItemTests
{
    private static readonly DateTime Now = new(2026, 11, 25, 17, 46, 0, DateTimeKind.Utc);
    private static readonly DateOnly Today = new(2026, 11, 25);
    private static readonly Guid GroupId = Guid.NewGuid();
    private static readonly Guid Ana = Guid.NewGuid();
    private static readonly Guid Luis = Guid.NewGuid();

    private static TaskDetails Details(
        string title = "Recoger la secadora",
        DateOnly? dueDate = null,
        TimeOnly? dueTime = null,
        TaskRecurrence recurrence = TaskRecurrence.None,
        int? reminder = null,
        Guid? assigneeId = null,
        string? notes = null) =>
        new(title, notes, assigneeId, dueDate, dueTime, recurrence, reminder);

    [Fact]
    public void Create_TrimsAndStartsOpen()
    {
        var task = TaskItem.Create(GroupId, Details(title: "  Dentista  ", notes: "   "), Ana, Now);

        Assert.Equal("Dentista", task.Title);
        Assert.Null(task.Notes);
        Assert.Equal(TaskItemStatus.Open, task.Status);
        Assert.Equal((Ana, Now, Now), (task.CreatedById, task.CreatedAt, task.UpdatedAt));
    }

    public static TheoryData<TaskDetails> InvalidDetails => new()
    {
        Details(title: ""),
        Details(title: "   "),
        Details(title: new string('a', TaskItem.TitleMaxLength + 1)),
        Details(notes: new string('a', TaskItem.NotesMaxLength + 1)),
        Details(dueTime: new TimeOnly(17, 30)),
        Details(recurrence: TaskRecurrence.Weekly),
        Details(dueDate: Today, reminder: 10),
        Details(dueDate: Today, dueTime: new TimeOnly(17, 30), reminder: -1),
        Details(dueDate: Today, dueTime: new TimeOnly(17, 30), reminder: TaskItem.ReminderMaxMinutes + 1),
        Details(assigneeId: Guid.Empty),
    };

    [Theory]
    [MemberData(nameof(InvalidDetails))]
    public void Create_BreakingARule_Throws(TaskDetails details)
    {
        Assert.Throws<ArgumentException>(() => TaskItem.Create(GroupId, details, Ana, Now));
    }

    [Fact]
    public void Create_AtTheLimits_Works()
    {
        var task = TaskItem.Create(
            GroupId,
            Details(
                title: new string('a', TaskItem.TitleMaxLength),
                notes: new string('n', TaskItem.NotesMaxLength),
                dueDate: Today,
                dueTime: new TimeOnly(0, 0),
                reminder: TaskItem.ReminderMaxMinutes),
            Ana,
            Now,
            "Europe/Madrid");

        Assert.Equal(TaskItem.ReminderMaxMinutes, task.ReminderMinutesBefore);
    }

    [Fact]
    public void Complete_ATaskThatDoesNotRepeat_HasNoNext()
    {
        var task = TaskItem.Create(GroupId, Details(), Ana, Now);

        var next = task.Complete(Luis, Now.AddHours(1), Today);

        Assert.Null(next);
        Assert.Equal((TaskItemStatus.Done, Now.AddHours(1), Luis), (task.Status, task.CompletedAt, task.CompletedById));
        Assert.Equal(Now.AddHours(1), task.UpdatedAt);
    }

    [Fact]
    public void Complete_ARepeatingTask_CreatesTheNextWithTheSameDetails()
    {
        var details = Details(
            dueDate: new DateOnly(2026, 11, 26),
            dueTime: new TimeOnly(17, 30),
            recurrence: TaskRecurrence.Weekly,
            reminder: 30,
            assigneeId: Luis,
            notes: "Bolsa azul");
        var task = TaskItem.Create(GroupId, details, Ana, Now, "Europe/Madrid");

        var next = task.Complete(Luis, Now.AddHours(1), Today, "Europe/Madrid")!;

        Assert.Equal(details with { DueDate = new DateOnly(2026, 12, 3) }, next.Details);
        Assert.Equal(TaskItemStatus.Open, next.Status);
        Assert.Equal((GroupId, Ana, Now.AddHours(1)), (next.GroupId, next.CreatedById, next.CreatedAt));
        Assert.Null(next.CompletedAt);
        Assert.NotEqual(task.Id, next.Id);
        Assert.Equal(next.Id, task.NextTaskId);
    }

    [Fact]
    public void Complete_AMonthlySeriesOnThe31st_ComesBackToThe31st()
    {
        var task = TaskItem.Create(
            GroupId, Details(dueDate: new DateOnly(2027, 1, 31), recurrence: TaskRecurrence.Monthly), Ana, Now);

        var february = task.Complete(Ana, Now, Today)!;
        var march = february.Complete(Ana, Now, Today)!;

        Assert.Equal(new DateOnly(2027, 2, 28), february.DueDate);
        Assert.Equal(new DateOnly(2027, 3, 31), march.DueDate);
    }

    [Fact]
    public void Change_TheDueDate_StartsTheMonthlySeriesFromTheNewDay()
    {
        var task = TaskItem.Create(
            GroupId, Details(dueDate: new DateOnly(2027, 1, 31), recurrence: TaskRecurrence.Monthly), Ana, Now);
        var february = task.Complete(Ana, Now, Today)!;

        // Same date: the series keeps its day
        february.Change(february.Details with { Title = "Pagar el alquiler" }, Now);
        Assert.Equal(31, february.DayOfMonth);

        february.Change(february.Details with { DueDate = new DateOnly(2027, 2, 15) }, Now);
        var march = february.Complete(Ana, Now, Today)!;

        Assert.Equal(new DateOnly(2027, 3, 15), march.DueDate);
    }

    [Fact]
    public void Complete_AgainAfterReopening_DoesNotCreateASecondNext()
    {
        var task = TaskItem.Create(
            GroupId, Details(dueDate: new DateOnly(2026, 11, 26), recurrence: TaskRecurrence.Daily), Ana, Now);
        var first = task.Complete(Ana, Now, Today);

        task.Reopen(Now);
        var second = task.Complete(Ana, Now, Today);

        Assert.NotNull(first);
        Assert.Null(second);
        Assert.Equal(first.Id, task.NextTaskId);
    }

    [Fact]
    public void Change_AfterReopening_ToNotRepeat_ForgetsTheNextTask()
    {
        var task = TaskItem.Create(
            GroupId, Details(dueDate: new DateOnly(2026, 11, 26), recurrence: TaskRecurrence.Daily), Ana, Now);
        task.Complete(Ana, Now, Today);
        task.Reopen(Now);

        task.Change(task.Details with { Recurrence = TaskRecurrence.None }, Now);

        Assert.Null(task.NextTaskId);
        Assert.False(task.CompletionCreatesNext);
        Assert.Null(task.Complete(Ana, Now, today: null));
    }

    [Fact]
    public void Change_AfterReopening_TheDueDateOrRecurrence_StartsAFreshSeries()
    {
        var byDate = TaskItem.Create(
            GroupId, Details(dueDate: new DateOnly(2026, 11, 26), recurrence: TaskRecurrence.Daily), Ana, Now);
        var oldNext = byDate.Complete(Ana, Now, Today)!;
        byDate.Reopen(Now);
        byDate.Change(byDate.Details with { DueDate = new DateOnly(2026, 12, 10) }, Now);

        var byRecurrence = TaskItem.Create(
            GroupId, Details(dueDate: new DateOnly(2026, 11, 26), recurrence: TaskRecurrence.Daily), Ana, Now);
        byRecurrence.Complete(Ana, Now, Today);
        byRecurrence.Reopen(Now);
        byRecurrence.Change(byRecurrence.Details with { Recurrence = TaskRecurrence.Weekly }, Now);

        var freshByDate = byDate.Complete(Ana, Now, Today);
        var freshByRecurrence = byRecurrence.Complete(Ana, Now, Today);

        Assert.NotNull(freshByDate);
        Assert.NotEqual(oldNext.Id, freshByDate.Id);
        Assert.Equal(new DateOnly(2026, 12, 11), freshByDate.DueDate);
        Assert.Equal(new DateOnly(2026, 12, 3), freshByRecurrence?.DueDate);
    }

    [Fact]
    public void Change_AfterReopening_SomethingElse_KeepsTheNextTask()
    {
        var task = TaskItem.Create(
            GroupId, Details(dueDate: new DateOnly(2026, 11, 26), recurrence: TaskRecurrence.Daily), Ana, Now);
        var next = task.Complete(Ana, Now, Today)!;
        task.Reopen(Now);

        task.Change(task.Details with { Title = "Otra cosa", Notes = "Notas", DueTime = new TimeOnly(9, 0) }, Now);

        Assert.Equal(next.Id, task.NextTaskId);
        Assert.Null(task.Complete(Ana, Now, today: null));
    }

    [Fact]
    public void Complete_CreatingTheNext_NeedsToday()
    {
        var task = TaskItem.Create(
            GroupId, Details(dueDate: new DateOnly(2026, 11, 26), recurrence: TaskRecurrence.Daily), Ana, Now);

        Assert.True(task.CompletionCreatesNext);
        Assert.Throws<ArgumentNullException>(() => task.Complete(Ana, Now, today: null));
        Assert.False(task.IsDone);
    }

    [Fact]
    public void Complete_TwiceOrReopen_AnOpenTask_IsABusinessRuleError()
    {
        var task = TaskItem.Create(GroupId, Details(), Ana, Now);
        Assert.Throws<DomainException>(() => task.Reopen(Now));

        task.Complete(Ana, Now, Today);

        Assert.Throws<DomainException>(() => task.Complete(Ana, Now, Today));
    }

    [Fact]
    public void Reopen_ClearsTheCompletion()
    {
        var task = TaskItem.Create(GroupId, Details(), Ana, Now);
        task.Complete(Luis, Now, Today);

        task.Reopen(Now.AddMinutes(5));

        Assert.Equal(TaskItemStatus.Open, task.Status);
        Assert.Null(task.CompletedAt);
        Assert.Null(task.CompletedById);
        Assert.Equal(Now.AddMinutes(5), task.UpdatedAt);
    }

    [Fact]
    public void Change_ADoneTask_IsABusinessRuleError()
    {
        var task = TaskItem.Create(GroupId, Details(), Ana, Now);
        task.Complete(Ana, Now, Today);

        Assert.Throws<DomainException>(() => task.Change(Details(title: "Otra cosa"), Now));
    }

    [Fact]
    public void Unassign_ClearsTheAssignee_EvenOnADoneTask()
    {
        var task = TaskItem.Create(GroupId, Details(assigneeId: Luis), Ana, Now);
        task.Complete(Luis, Now, Today);

        task.Unassign(Now.AddDays(1));

        Assert.Null(task.AssigneeId);
        Assert.Equal(Luis, task.CompletedById);
    }
}

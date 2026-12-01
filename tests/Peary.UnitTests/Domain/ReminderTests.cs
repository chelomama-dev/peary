using Peary.Domain.Events;
using Peary.Domain.Reminders;
using Peary.Domain.Tasks;

namespace Peary.UnitTests.Domain;

/// <summary>When a reminder rings (ADR 0005): the instant, and what keeps or changes it on tasks and events.</summary>
public class ReminderTests
{
    private const string Madrid = "Europe/Madrid";
    private static readonly DateTime Now = new(2026, 11, 25, 17, 46, 0, DateTimeKind.Utc);
    private static readonly DateOnly Today = new(2026, 11, 25);
    private static readonly DateOnly Friday = new(2026, 11, 27);
    private static readonly TimeOnly HalfPastFive = new(17, 30);
    private static readonly Guid GroupId = Guid.NewGuid();
    private static readonly Guid Ana = Guid.NewGuid();

    [Theory]
    [InlineData("2026-11-27", "17:30", 0, Madrid, "2026-11-27T16:30:00Z")] // winter, +1
    [InlineData("2026-07-03", "17:30", 60, Madrid, "2026-07-03T14:30:00Z")] // summer, +2
    [InlineData("2026-11-27", "00:15", 30, Madrid, "2026-11-26T22:45:00Z")] // crosses midnight
    [InlineData("2026-11-27", "17:30", 0, "Asia/Kolkata", "2026-11-27T12:00:00Z")] // half hours
    [InlineData("2026-11-27", "17:30", 0, "America/New_York", "2026-11-27T22:30:00Z")]
    // Forward on 2026-03-29: 02:00 is 03:00. 02:30 doesn't exist and moves to 03:30 (+2)
    [InlineData("2026-03-29", "02:30", 0, Madrid, "2026-03-29T01:30:00Z")]
    [InlineData("2026-03-29", "02:00", 0, Madrid, "2026-03-29T01:00:00Z")]
    [InlineData("2026-03-29", "03:00", 0, Madrid, "2026-03-29T01:00:00Z")]
    [InlineData("2026-03-29", "01:59", 0, Madrid, "2026-03-29T00:59:00Z")]
    [InlineData("2026-03-29", "02:30", 60, Madrid, "2026-03-29T00:30:00Z")]
    // Half an hour of gap: 02:15 moves to 02:45 (+11)
    [InlineData("2026-10-04", "02:15", 0, "Australia/Lord_Howe", "2026-10-03T15:45:00Z")]
    // Dublin's winter is its "daylight saving", with a negative saving: the gap is the same one
    [InlineData("2026-03-29", "01:30", 0, "Europe/Dublin", "2026-03-29T01:30:00Z")]
    // Back on 2026-10-25: 02:30 happens twice, the first one is +2
    [InlineData("2026-10-25", "02:30", 0, Madrid, "2026-10-25T00:30:00Z")]
    [InlineData("2026-10-25", "03:00", 0, Madrid, "2026-10-25T02:00:00Z")]
    [InlineData("2026-10-25", "01:30", 0, "Europe/Dublin", "2026-10-25T00:30:00Z")]
    // Far west of UTC, the change is many hours after the local time read as UTC
    [InlineData("2026-03-08", "03:30", 0, "America/Los_Angeles", "2026-03-08T10:30:00Z")]
    [InlineData("2026-03-08", "02:30", 0, "America/Los_Angeles", "2026-03-08T10:30:00Z")]
    // The minutes are real ones: 60 before 03:00 (+1) is the second 02:00
    [InlineData("2026-10-25", "03:00", 60, Madrid, "2026-10-25T01:00:00Z")]
    // A week before, and a week across the change: 168 hours
    [InlineData("2026-11-27", "17:30", 10080, Madrid, "2026-11-20T16:30:00Z")]
    [InlineData("2026-03-31", "17:30", 10080, Madrid, "2026-03-24T15:30:00Z")]
    public void Instant_OfALocalTime(string date, string time, int minutesBefore, string timeZone, string expected)
    {
        var at = ReminderInstant.Of(DateOnly.Parse(date), TimeOnly.Parse(time), minutesBefore, timeZone);

        Assert.Equal(DateTimeOffset.Parse(expected).UtcDateTime, at);
        Assert.Equal(DateTimeKind.Utc, at.Kind);
    }

    [Fact]
    public void Instant_OfAZoneThatIsNotIana_Throws() =>
        Assert.Throws<ArgumentException>(() => ReminderInstant.Of(Friday, HalfPastFive, 0, "Romance Standard Time"));

    [Fact]
    public void Task_HasAnInstant_OnlyWithAReminder()
    {
        Assert.Equal(Utc(27, 15, 30), NewTask(reminder: 60).ReminderAt);
        Assert.Null(TaskItem.Create(GroupId, TaskDetails(null), Ana, Now).ReminderAt);
    }

    // Loud: forgetting the zone must not save a task whose reminder never rings
    [Fact]
    public void AReminderWithoutTheZone_Throws()
    {
        Assert.Throws<ArgumentNullException>(() => TaskItem.Create(GroupId, TaskDetails(60), Ana, Now));
        Assert.Throws<ArgumentNullException>(() => CalendarEvent.Create(GroupId, EventDetails(60), Ana, Now));

        var task = NewTask(60);
        Assert.Throws<ArgumentNullException>(() => task.Change(TaskDetails(30), Now));
    }

    [Fact]
    public void Task_ChangingTheDateTheTimeOrTheReminder_MovesIt_AndRemovingAnyClearsIt()
    {
        var task = NewTask(60);

        task.Change(task.Details with { DueDate = Friday.AddDays(1) }, Now, Madrid);
        Assert.Equal(Utc(28, 15, 30), task.ReminderAt);
        task.Change(task.Details with { DueTime = new TimeOnly(18, 0) }, Now, Madrid);
        Assert.Equal(Utc(28, 16, 0), task.ReminderAt);
        task.Change(task.Details with { ReminderMinutesBefore = 0 }, Now, Madrid);
        Assert.Equal(Utc(28, 17, 0), task.ReminderAt);
        task.Change(task.Details with { ReminderMinutesBefore = null }, Now, Madrid);
        Assert.Null(task.ReminderAt);

        task.Change(TaskDetails(60), Now, Madrid);
        task.Change(task.Details with { DueTime = null, ReminderMinutesBefore = null }, Now);
        Assert.Null(task.ReminderAt);
        task.Change(TaskDetails(60), Now, Madrid);
        task.Change(task.Details with { DueDate = null, DueTime = null, ReminderMinutesBefore = null }, Now);
        Assert.Null(task.ReminderAt);
    }

    [Fact]
    public void Task_Completed_HasNone_AndReopeningBringsItBack_InTheZoneOfThen()
    {
        var task = NewTask(60);

        task.Complete(Ana, Now, Today);
        Assert.Null(task.ReminderAt);

        // The zone changed while it was done
        task.Reopen(Now, "Atlantic/Canary");
        Assert.Equal(Utc(27, 16, 30), task.ReminderAt);

        task.Complete(Ana, Now, Today);
        Assert.Throws<ArgumentNullException>(() => task.Reopen(Now));
        Assert.True(task.IsDone);
    }

    [Fact]
    public void Task_TheNextOfASeries_HasItsOwn_AcrossTheChangeOfHour()
    {
        var task = TaskItem.Create(
            GroupId,
            new TaskDetails("Regar", null, null, new DateOnly(2026, 10, 24), HalfPastFive, TaskRecurrence.Daily, 30),
            Ana,
            Now,
            Madrid);
        Assert.Equal(new DateTime(2026, 10, 24, 15, 0, 0, DateTimeKind.Utc), task.ReminderAt);

        var next = task.Complete(Ana, Now, new DateOnly(2026, 10, 24), Madrid)!;

        Assert.Equal(new DateTime(2026, 10, 25, 16, 0, 0, DateTimeKind.Utc), next.ReminderAt);
        Assert.Null(task.ReminderAt);
    }

    [Fact]
    public void Task_TheNextOfASeries_NeedsTheZone_AndNothingChangesWithoutIt()
    {
        var task = TaskItem.Create(
            GroupId,
            new TaskDetails("Regar", null, null, Friday, HalfPastFive, TaskRecurrence.Daily, 30), Ana, Now, Madrid);

        Assert.Throws<ArgumentNullException>(() => task.Complete(Ana, Now, Today));

        Assert.False(task.IsDone);
        Assert.Null(task.NextTaskId);
    }

    [Fact]
    public void Task_AChangeOfTheGroupsZone_MovesIt_UnlessItIsDone_AndIsNotAnEdit()
    {
        var open = NewTask(60);
        var done = NewTask(60);
        done.Complete(Ana, Now, Today);

        open.RecomputeReminder("Atlantic/Canary");
        done.RecomputeReminder("Atlantic/Canary");

        Assert.Equal(Utc(27, 16, 30), open.ReminderAt);
        Assert.Equal(Now, open.UpdatedAt);
        Assert.Null(done.ReminderAt);
    }

    [Fact]
    public void Event_HasAnInstantFromItsStart_ThatMovesAndClears()
    {
        var calendarEvent = CalendarEvent.Create(GroupId, EventDetails(60), Ana, Now, Madrid);
        Assert.Equal(Utc(27, 15, 30), calendarEvent.ReminderAt);

        calendarEvent.Change(calendarEvent.Details with { StartTime = new TimeOnly(17, 0) }, Now, Madrid);
        Assert.Equal(Utc(27, 15, 0), calendarEvent.ReminderAt);

        calendarEvent.RecomputeReminder("Atlantic/Canary");
        Assert.Equal(Utc(27, 16, 0), calendarEvent.ReminderAt);

        calendarEvent.Change(
            calendarEvent.Details with { StartTime = null, EndTime = null, ReminderMinutesBefore = null }, Now);
        Assert.Null(calendarEvent.ReminderAt);
        calendarEvent.RecomputeReminder(Madrid);
        Assert.Null(calendarEvent.ReminderAt);
    }

    private static DateTime Utc(int day, int hour, int minute) =>
        new(2026, 11, day, hour, minute, 0, DateTimeKind.Utc);

    private static TaskItem NewTask(int reminder) => TaskItem.Create(GroupId, TaskDetails(reminder), Ana, Now, Madrid);

    private static TaskDetails TaskDetails(int? reminder) =>
        new("Dentista", null, null, Friday, HalfPastFive, TaskRecurrence.None, reminder);

    private static CalendarEventDetails EventDetails(int? reminder) =>
        new("Tutoría", null, null, Friday, HalfPastFive, Friday, new TimeOnly(18, 0), [], reminder);
}

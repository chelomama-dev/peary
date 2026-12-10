using Peary.Domain.Reminders;
using Peary.Domain.Errands;

namespace Peary.UnitTests.Domain;

/// <summary>When a reminder rings (ADR 0005): the instant, and what keeps or changes it on errands.</summary>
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
    public void Errand_HasAnInstant_OnlyWithAReminder()
    {
        Assert.Equal(Utc(27, 15, 30), NewErrand(ErrandReminder.Hour1).ReminderAt);
        Assert.Null(Errand.Create(GroupId, Details(ErrandReminder.None), Ana, Now).ReminderAt);
    }

    [Theory]
    [InlineData(ErrandReminder.AtStart, "2026-11-27T16:30:00Z")]
    [InlineData(ErrandReminder.Minutes30, "2026-11-27T16:00:00Z")]
    [InlineData(ErrandReminder.Hour1, "2026-11-27T15:30:00Z")]
    [InlineData(ErrandReminder.Hours2, "2026-11-27T14:30:00Z")]
    [InlineData(ErrandReminder.DayBefore, "2026-11-26T16:30:00Z")]
    public void Errand_WithATime_RingsThatLongBeforeIt(ErrandReminder reminder, string expected) =>
        Assert.Equal(DateTimeOffset.Parse(expected).UtcDateTime, NewErrand(reminder).ReminderAt);

    // The minutes are real ones: 24 hours before 17:30 on the day the clocks go back is 18:30 local the day before
    [Fact]
    public void Errand_ADayBefore_Is24Hours_AcrossTheChangeOfHour()
    {
        var errand = Errand.Create(
            GroupId,
            Details(ErrandReminder.DayBefore) with { Date = new DateOnly(2026, 10, 25) },
            Ana,
            Now,
            Madrid);

        Assert.Equal(new DateTime(2026, 10, 24, 16, 30, 0, DateTimeKind.Utc), errand.ReminderAt);
    }

    [Theory]
    [InlineData(Madrid, "2026-11-26T19:00:00Z")] // winter, +1
    [InlineData("Atlantic/Canary", "2026-11-26T20:00:00Z")]
    [InlineData("America/New_York", "2026-11-27T01:00:00Z")]
    public void Errand_ForTheWholeDay_RingsAt20TheDayBefore_InTheGroupsZone(string timeZone, string expected)
    {
        var errand = Errand.Create(
            GroupId, Details(ErrandReminder.DayBefore) with { StartTime = null }, Ana, Now, timeZone);

        Assert.Equal(DateTimeOffset.Parse(expected).UtcDateTime, errand.ReminderAt);
    }

    // Loud: forgetting the zone must not save an errand whose reminder never rings
    [Fact]
    public void AReminderWithoutTheZone_Throws()
    {
        Assert.Throws<ArgumentNullException>(() => Errand.Create(GroupId, Details(ErrandReminder.Hour1), Ana, Now));
        Assert.Throws<ArgumentNullException>(
            () => Errand.Create(GroupId, Details(ErrandReminder.DayBefore) with { StartTime = null }, Ana, Now));

        var errand = NewErrand(ErrandReminder.Hour1);
        Assert.Throws<ArgumentNullException>(() => errand.Change(Details(ErrandReminder.Minutes30), Now));
    }

    [Fact]
    public void Errand_ChangingTheDateTheTimeOrTheReminder_MovesIt_AndRemovingItClearsIt()
    {
        var errand = NewErrand(ErrandReminder.Hour1);

        errand.Change(errand.Details with { Date = Friday.AddDays(1) }, Now, Madrid);
        Assert.Equal(Utc(28, 15, 30), errand.ReminderAt);
        errand.Change(errand.Details with { StartTime = new TimeOnly(18, 0) }, Now, Madrid);
        Assert.Equal(Utc(28, 16, 0), errand.ReminderAt);
        errand.Change(errand.Details with { Reminder = ErrandReminder.AtStart }, Now, Madrid);
        Assert.Equal(Utc(28, 17, 0), errand.ReminderAt);
        errand.Change(errand.Details with { Reminder = ErrandReminder.DayBefore, StartTime = null }, Now, Madrid);
        Assert.Equal(Utc(27, 19, 0), errand.ReminderAt);
        errand.Change(errand.Details with { Reminder = ErrandReminder.None }, Now, Madrid);
        Assert.Null(errand.ReminderAt);

        errand.Change(Details(ErrandReminder.Hour1), Now, Madrid);
        errand.Change(errand.Details with { StartTime = null, Reminder = ErrandReminder.None }, Now);
        Assert.Null(errand.ReminderAt);
    }

    [Fact]
    public void Errand_Completed_HasNone_AndReopeningBringsItBack_InTheZoneOfThen()
    {
        var errand = NewErrand(ErrandReminder.Hour1);

        errand.Complete(Ana, Now, Today);
        Assert.Null(errand.ReminderAt);

        // The zone changed while it was done
        errand.Reopen(Now, "Atlantic/Canary");
        Assert.Equal(Utc(27, 16, 30), errand.ReminderAt);

        errand.Complete(Ana, Now, Today);
        Assert.Throws<ArgumentNullException>(() => errand.Reopen(Now));
        Assert.True(errand.IsDone);
    }

    [Fact]
    public void Errand_TheNextOfASeries_HasItsOwn_AcrossTheChangeOfHour()
    {
        var errand = Errand.Create(
            GroupId,
            Details(ErrandReminder.Minutes30) with
            {
                Date = new DateOnly(2026, 10, 24), Recurrence = ErrandRecurrence.Daily,
            },
            Ana,
            Now,
            Madrid);
        Assert.Equal(new DateTime(2026, 10, 24, 15, 0, 0, DateTimeKind.Utc), errand.ReminderAt);

        var next = errand.Complete(Ana, Now, new DateOnly(2026, 10, 24), Madrid)!;

        Assert.Equal(new DateTime(2026, 10, 25, 16, 0, 0, DateTimeKind.Utc), next.ReminderAt);
        Assert.Null(errand.ReminderAt);
    }

    [Fact]
    public void Errand_TheNextOfASeries_NeedsTheZone_AndNothingChangesWithoutIt()
    {
        var errand = Errand.Create(
            GroupId,
            Details(ErrandReminder.Minutes30) with { Recurrence = ErrandRecurrence.Daily },
            Ana,
            Now,
            Madrid);

        Assert.Throws<ArgumentNullException>(() => errand.Complete(Ana, Now, Today));

        Assert.False(errand.IsDone);
        Assert.Null(errand.NextErrandId);
    }

    [Fact]
    public void Errand_AChangeOfTheGroupsZone_MovesIt_UnlessItIsDone_AndIsNotAnEdit()
    {
        var open = NewErrand(ErrandReminder.Hour1);
        var done = NewErrand(ErrandReminder.Hour1);
        done.Complete(Ana, Now, Today);

        open.RecomputeReminder("Atlantic/Canary");
        done.RecomputeReminder("Atlantic/Canary");

        Assert.Equal(Utc(27, 16, 30), open.ReminderAt);
        Assert.Equal(Now, open.UpdatedAt);
        Assert.Null(done.ReminderAt);
    }

    private static DateTime Utc(int day, int hour, int minute) =>
        new(2026, 11, day, hour, minute, 0, DateTimeKind.Utc);

    private static Errand NewErrand(ErrandReminder reminder) =>
        Errand.Create(GroupId, Details(reminder), Ana, Now, Madrid);

    private static ErrandDetails Details(ErrandReminder reminder) =>
        new("Dentista", ErrandCategory.Health, null, null, Friday, HalfPastFive, null, null, ErrandRecurrence.None,
            reminder);
}

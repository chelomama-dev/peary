using Peary.Domain.Groups;
using Peary.Domain.Tasks;

namespace Peary.UnitTests.Domain;

public class TaskScheduleTests
{
    private static readonly DateOnly LongAgo = new(2000, 1, 1);

    [Theory]
    [InlineData(TaskRecurrence.Daily, "2026-11-28", "2026-11-29")]
    [InlineData(TaskRecurrence.Daily, "2026-12-31", "2027-01-01")]
    [InlineData(TaskRecurrence.Daily, "2028-02-28", "2028-02-29")]
    [InlineData(TaskRecurrence.Weekly, "2026-11-28", "2026-12-05")]
    [InlineData(TaskRecurrence.Weekly, "2026-12-28", "2027-01-04")]
    [InlineData(TaskRecurrence.Monthly, "2026-11-28", "2026-12-28")]
    [InlineData(TaskRecurrence.Monthly, "2026-12-15", "2027-01-15")]
    public void NextDueDate_IsADayAWeekOrAMonthLater(TaskRecurrence recurrence, string due, string expected)
    {
        var dueDate = DateOnly.Parse(due);

        var next = TaskSchedule.NextDueDate(recurrence, dueDate, dueDate.Day, LongAgo);

        Assert.Equal(DateOnly.Parse(expected), next);
    }

    [Theory]
    [InlineData("2027-01-31", 31, "2027-02-28")]
    [InlineData("2028-01-31", 31, "2028-02-29")] // leap year
    [InlineData("2028-01-30", 30, "2028-02-29")]
    [InlineData("2027-03-31", 31, "2027-04-30")]
    [InlineData("2027-02-28", 31, "2027-03-31")] // back to the 31st after a short month
    [InlineData("2027-04-30", 31, "2027-05-31")]
    [InlineData("2027-02-28", 30, "2027-03-30")]
    [InlineData("2027-02-28", 28, "2027-03-28")]
    [InlineData("2026-12-31", 31, "2027-01-31")]
    public void NextDueDate_Monthly_FallsOnTheLastDayOfShorterMonths(string due, int dayOfMonth, string expected)
    {
        var next = TaskSchedule.NextDueDate(TaskRecurrence.Monthly, DateOnly.Parse(due), dayOfMonth, LongAgo);

        Assert.Equal(DateOnly.Parse(expected), next);
    }

    [Fact]
    public void NextDueDate_Monthly_KeepsTheDayAcrossAWholeYear()
    {
        var date = new DateOnly(2027, 1, 31);
        var dates = new List<DateOnly>();
        for (var i = 0; i < 12; i++)
        {
            date = TaskSchedule.NextDueDate(TaskRecurrence.Monthly, date, 31, LongAgo);
            dates.Add(date);
        }

        Assert.Equal(
            [28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31, 31],
            dates.Select(d => d.Day));
    }

    [Theory]
    [InlineData(TaskRecurrence.Daily, "2026-11-20", "2026-11-28", "2026-11-28")]
    [InlineData(TaskRecurrence.Weekly, "2026-11-07", "2026-11-28", "2026-11-28")]
    [InlineData(TaskRecurrence.Weekly, "2026-11-06", "2026-11-28", "2026-12-04")]
    [InlineData(TaskRecurrence.Monthly, "2026-08-31", "2026-11-28", "2026-11-30")]
    [InlineData(TaskRecurrence.Monthly, "2026-08-31", "2026-12-01", "2026-12-31")]
    public void NextDueDate_CompletedLate_SkipsDatesAlreadyPast(
        TaskRecurrence recurrence, string due, string today, string expected)
    {
        var dueDate = DateOnly.Parse(due);

        var next = TaskSchedule.NextDueDate(recurrence, dueDate, dueDate.Day, DateOnly.Parse(today));

        Assert.Equal(DateOnly.Parse(expected), next);
    }

    [Theory]
    [InlineData(TaskRecurrence.Daily, "2026-11-27", "2026-11-28", "2026-11-28")]
    [InlineData(TaskRecurrence.Weekly, "2026-11-21", "2026-11-28", "2026-11-28")] // exactly a week late
    [InlineData(TaskRecurrence.Weekly, "2026-11-20", "2026-11-28", "2026-12-04")]
    [InlineData(TaskRecurrence.Monthly, "2026-10-28", "2026-11-28", "2026-11-28")] // exactly a month late
    [InlineData(TaskRecurrence.Monthly, "2026-10-27", "2026-11-28", "2026-12-27")] // this month's already passed
    [InlineData(TaskRecurrence.Monthly, "2025-01-31", "2026-02-28", "2026-02-28")]
    [InlineData(TaskRecurrence.Monthly, "2025-01-31", "2026-03-01", "2026-03-31")]
    [InlineData(TaskRecurrence.Monthly, "2026-12-15", "2027-01-20", "2027-02-15")] // across a year
    public void NextDueDate_CompletedLate_LandsOnTheFirstOccurrenceFromToday(
        TaskRecurrence recurrence, string due, string today, string expected)
    {
        var dueDate = DateOnly.Parse(due);

        var next = TaskSchedule.NextDueDate(recurrence, dueDate, dueDate.Day, DateOnly.Parse(today));

        Assert.Equal(DateOnly.Parse(expected), next);
    }

    [Theory]
    [InlineData(TaskRecurrence.Daily, "2026-11-28")]
    [InlineData(TaskRecurrence.Weekly, "2026-11-30")] // 0001-01-01 was a Monday, and so is every week after it
    [InlineData(TaskRecurrence.Monthly, "2026-12-01")]
    public void NextDueDate_FromTheFirstDateThereIs_JumpsStraightToTheFirstOccurrenceFromToday(TaskRecurrence recurrence, string expected)
    {
        var next = TaskSchedule.NextDueDate(recurrence, DateOnly.MinValue, 1, new DateOnly(2026, 11, 28));

        Assert.Equal(DateOnly.Parse(expected), next);
    }

    [Theory]
    [InlineData(TaskRecurrence.Daily)]
    [InlineData(TaskRecurrence.Weekly)]
    [InlineData(TaskRecurrence.Monthly)]
    public void NextDueDate_PastTheLastDateThereIs_IsOutOfRange(TaskRecurrence recurrence)
    {
        // The API never gets here: due dates are 2000 to 2100 (TaskItem.MaxDueDate)
        Assert.Throws<ArgumentOutOfRangeException>(
            () => TaskSchedule.NextDueDate(recurrence, DateOnly.MaxValue, 31, LongAgo));
    }

    [Fact]
    public void NextDueDate_CompletedEarly_IsStillOnePeriodLater()
    {
        var next = TaskSchedule.NextDueDate(
            TaskRecurrence.Weekly, new DateOnly(2026, 12, 4), 4, today: new DateOnly(2026, 11, 28));

        Assert.Equal(new DateOnly(2026, 12, 11), next);
    }

    [Fact]
    public void NextDueDate_OfATaskThatDoesNotRepeat_Throws()
    {
        Assert.Throws<ArgumentException>(
            () => TaskSchedule.NextDueDate(TaskRecurrence.None, new DateOnly(2026, 11, 28), 28, LongAgo));
    }

    [Theory]
    // 23:30 UTC is already tomorrow in Madrid (UTC+1 in winter) but still today in New York (UTC-5)
    [InlineData("2026-11-28T23:30:00Z", "Europe/Madrid", "2026-11-29")]
    [InlineData("2026-11-28T23:30:00Z", "America/New_York", "2026-11-28")]
    [InlineData("2026-11-28T22:59:00Z", "Europe/Madrid", "2026-11-28")]
    // Summer time: Madrid is UTC+2
    [InlineData("2026-07-14T22:30:00Z", "Europe/Madrid", "2026-07-15")]
    [InlineData("2026-07-14T21:30:00Z", "Europe/Madrid", "2026-07-14")]
    [InlineData("2026-11-28T10:30:00Z", "Pacific/Kiritimati", "2026-11-29")] // UTC+14
    [InlineData("2026-11-28T10:30:00Z", "Pacific/Pago_Pago", "2026-11-27")] // UTC-11
    public void Today_IsTheDateInTheGroupsTimeZone(string utcNow, string timeZone, string expected)
    {
        var now = DateTime.Parse(utcNow, null, System.Globalization.DateTimeStyles.AdjustToUniversal);

        Assert.Equal(DateOnly.Parse(expected), GroupTimeZone.Today(timeZone, now));
    }

    [Fact]
    public void Today_NeedsAUtcTimeAndAnIanaZone()
    {
        Assert.Throws<ArgumentException>(() => GroupTimeZone.Today("Europe/Madrid", DateTime.Now));
        Assert.Throws<ArgumentException>(() => GroupTimeZone.Today("Romance Standard Time", DateTime.UtcNow));
    }
}

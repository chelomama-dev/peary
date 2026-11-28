namespace Peary.Domain.Tasks;

/// <summary>How a task repeats. Anything but <see cref="None"/> needs a due date.</summary>
public enum TaskRecurrence
{
    None,
    Daily,
    Weekly,
    Monthly,
}

/// <summary>The calendar math of a repeating task. Dates are in the group's time zone, so there are no instants here.</summary>
public static class TaskSchedule
{
    /// <summary>
    /// The due date of the task that follows one due on <paramref name="dueDate"/>: a day, a week or a month later,
    /// skipping occurrences before <paramref name="today"/> so completing a task late doesn't create one that is
    /// already overdue.
    /// </summary>
    /// <param name="dayOfMonth">
    /// The day of the month the series started on. A monthly task on the 31st falls on the last day of shorter
    /// months and goes back to the 31st after them: Jan 31 → Feb 28 → Mar 31.
    /// </param>
    /// <param name="today">Today in the group's time zone (<see cref="Groups.GroupTimeZone.Today"/>).</param>
    public static DateOnly NextDueDate(TaskRecurrence recurrence, DateOnly dueDate, int dayOfMonth, DateOnly today)
    {
        if (recurrence == TaskRecurrence.None)
        {
            throw new ArgumentException("A task that doesn't repeat has no next due date.", nameof(recurrence));
        }

        if (dayOfMonth is < 1 or > 31)
        {
            throw new ArgumentOutOfRangeException(nameof(dayOfMonth), dayOfMonth, "A day of the month is 1 to 31.");
        }

        var next = dueDate;
        do
        {
            next = Advance(recurrence, next, dayOfMonth);
        }
        while (next < today);

        return next;
    }

    private static DateOnly Advance(TaskRecurrence recurrence, DateOnly date, int dayOfMonth) => recurrence switch
    {
        TaskRecurrence.Daily => date.AddDays(1),
        TaskRecurrence.Weekly => date.AddDays(7),
        TaskRecurrence.Monthly => InMonth(date.AddMonths(1), dayOfMonth),
        _ => throw new ArgumentOutOfRangeException(nameof(recurrence), recurrence, null),
    };

    // The series' day in that month, or the month's last day if it is shorter
    private static DateOnly InMonth(DateOnly anyDayOfMonth, int dayOfMonth) => new(
        anyDayOfMonth.Year,
        anyDayOfMonth.Month,
        Math.Min(dayOfMonth, DateTime.DaysInMonth(anyDayOfMonth.Year, anyDayOfMonth.Month)));
}

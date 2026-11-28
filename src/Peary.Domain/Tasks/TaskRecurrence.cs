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
    /// <exception cref="ArgumentOutOfRangeException">
    /// The next date would be after <see cref="DateOnly.MaxValue"/>. Due dates the API accepts are far from it
    /// (<see cref="TaskItem.MaxDueDate"/>).
    /// </exception>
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

        // Straight to the first occurrence that is due today or later, in O(1): completing a task that was due years
        // ago must not walk through every missed date
        return recurrence switch
        {
            TaskRecurrence.Daily => Later(dueDate, Math.Max(1, today.DayNumber - dueDate.DayNumber)),
            TaskRecurrence.Weekly => Later(dueDate, 7 * Math.Max(1, CeilingDiv(today.DayNumber - dueDate.DayNumber, 7))),
            TaskRecurrence.Monthly => NextMonthly(dueDate, dayOfMonth, today),
            _ => throw new ArgumentOutOfRangeException(nameof(recurrence), recurrence, null),
        };
    }

    private static DateOnly NextMonthly(DateOnly dueDate, int dayOfMonth, DateOnly today)
    {
        // Months counted from year 1, so "a month later" is + 1 across years too
        var month = MonthNumber(dueDate) + 1;
        if (InMonth(month, dayOfMonth) < today)
        {
            // today is past an occurrence in a later month, so today's month is after the due date's: its
            // occurrence, or the next month's if that one already passed
            month = MonthNumber(today);
            if (InMonth(month, dayOfMonth) < today)
            {
                month++;
            }
        }

        return InMonth(month, dayOfMonth);
    }

    /// <exception cref="ArgumentOutOfRangeException">Past <see cref="DateOnly.MaxValue"/>.</exception>
    private static DateOnly Later(DateOnly date, int days) =>
        days <= DateOnly.MaxValue.DayNumber - date.DayNumber
            ? DateOnly.FromDayNumber(date.DayNumber + days)
            : throw new ArgumentOutOfRangeException(nameof(days), "The next due date is past the last date there is.");

    private static int CeilingDiv(int dividend, int divisor) => dividend <= 0 ? 0 : (dividend + divisor - 1) / divisor;

    private static int MonthNumber(DateOnly date) => (date.Year - 1) * 12 + date.Month - 1;

    /// <summary>The series' day in that month, or the month's last day if it is shorter.</summary>
    /// <exception cref="ArgumentOutOfRangeException">Past the year 9999.</exception>
    private static DateOnly InMonth(int monthNumber, int dayOfMonth)
    {
        var year = monthNumber / 12 + 1;
        var month = monthNumber % 12 + 1;
        if (year > DateOnly.MaxValue.Year)
        {
            throw new ArgumentOutOfRangeException(nameof(monthNumber), "The next due date is past the last date there is.");
        }

        return new DateOnly(year, month, Math.Min(dayOfMonth, DateTime.DaysInMonth(year, month)));
    }
}

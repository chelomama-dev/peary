namespace Peary.Domain.Errands;

/// <summary>How an errand repeats.</summary>
public enum ErrandRecurrence
{
    None,
    Daily,
    Weekly,
    Monthly,

    /// <summary>Birthdays and the like. On 29 February, it falls on the 28th of other years.</summary>
    Yearly,
}

/// <summary>The calendar math of a repeating errand. Dates are in the group's time zone, so there are no instants here.</summary>
public static class ErrandSchedule
{
    /// <summary>
    /// The date of the errand that follows one on <paramref name="date"/>: a day, a week, a month or a year later,
    /// skipping occurrences before <paramref name="today"/> so completing an errand late doesn't create one that is
    /// already overdue.
    /// </summary>
    /// <param name="dayOfMonth">
    /// The day of the month the series started on. A monthly errand on the 31st falls on the last day of shorter
    /// months and goes back to the 31st after them: Jan 31 → Feb 28 → Mar 31. A yearly one on 29 February falls on
    /// the 28th of other years and goes back to the 29th in leap years.
    /// </param>
    /// <param name="today">Today in the group's time zone (<see cref="Groups.GroupTimeZone.Today"/>).</param>
    /// <exception cref="ArgumentOutOfRangeException">
    /// The next date would be after <see cref="DateOnly.MaxValue"/>. Dates the API accepts are far from it
    /// (<see cref="Errand.MaxDate"/>).
    /// </exception>
    public static DateOnly NextDate(ErrandRecurrence recurrence, DateOnly date, int dayOfMonth, DateOnly today)
    {
        if (recurrence == ErrandRecurrence.None)
        {
            throw new ArgumentException("An errand that doesn't repeat has no next date.", nameof(recurrence));
        }

        if (dayOfMonth is < 1 or > 31)
        {
            throw new ArgumentOutOfRangeException(nameof(dayOfMonth), dayOfMonth, "A day of the month is 1 to 31.");
        }

        // Straight to the first occurrence that is today or later, in O(1): completing an errand that was due years
        // ago must not walk through every missed date
        return recurrence switch
        {
            ErrandRecurrence.Daily => Later(date, Math.Max(1, today.DayNumber - date.DayNumber)),
            ErrandRecurrence.Weekly => Later(date, 7 * Math.Max(1, CeilingDiv(today.DayNumber - date.DayNumber, 7))),
            ErrandRecurrence.Monthly => NextMonthly(date, dayOfMonth, today),
            ErrandRecurrence.Yearly => NextYearly(date, dayOfMonth, today),
            _ => throw new ArgumentOutOfRangeException(nameof(recurrence), recurrence, null),
        };
    }

    private static DateOnly NextMonthly(DateOnly date, int dayOfMonth, DateOnly today)
    {
        // Months counted from year 1, so "a month later" is + 1 across years too
        var month = MonthNumber(date) + 1;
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

    // The same month every year: only the year moves
    private static DateOnly NextYearly(DateOnly date, int dayOfMonth, DateOnly today)
    {
        var month = MonthNumber(date) + 12;
        if (InMonth(month, dayOfMonth) < today)
        {
            month = MonthNumber(new DateOnly(today.Year, date.Month, 1));
            if (InMonth(month, dayOfMonth) < today)
            {
                month += 12;
            }
        }

        return InMonth(month, dayOfMonth);
    }

    /// <exception cref="ArgumentOutOfRangeException">Past <see cref="DateOnly.MaxValue"/>.</exception>
    private static DateOnly Later(DateOnly date, int days) =>
        days <= DateOnly.MaxValue.DayNumber - date.DayNumber
            ? DateOnly.FromDayNumber(date.DayNumber + days)
            : throw new ArgumentOutOfRangeException(nameof(days), "The next date is past the last date there is.");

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
            throw new ArgumentOutOfRangeException(nameof(monthNumber), "The next date is past the last date there is.");
        }

        return new DateOnly(year, month, Math.Min(dayOfMonth, DateTime.DaysInMonth(year, month)));
    }
}

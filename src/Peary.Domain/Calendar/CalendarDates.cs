namespace Peary.Domain.Calendar;

/// <summary>The limits of the calendar's dates (docs/api.md, v0.2).</summary>
public static class CalendarDates
{
    /// <summary>
    /// The earliest date a member can write (a shift, an event's start). Anything outside
    /// <see cref="MinDate"/>..<see cref="MaxDate"/> is a typo, as with a task's due date.
    /// </summary>
    public static readonly DateOnly MinDate = new(2000, 1, 1);

    /// <summary>The latest date a member can write (see <see cref="MinDate"/>).</summary>
    public static readonly DateOnly MaxDate = new(2100, 12, 31);

    /// <summary>
    /// How many days apart the two ends of a range can be at most: a range read at once (<c>from</c>, <c>to</c>) and
    /// an event's start and end. A leap year from the 1st of a month to the 1st of the same month a year later fits.
    /// </summary>
    public const int MaxDaysApart = 366;

    public static bool IsWritable(DateOnly date) => date >= MinDate && date <= MaxDate;

    /// <summary><paramref name="from"/> is not after <paramref name="to"/>, and they are at most
    /// <see cref="MaxDaysApart"/> days apart.</summary>
    public static bool IsValidRange(DateOnly from, DateOnly to) =>
        to.DayNumber >= from.DayNumber && to.DayNumber - from.DayNumber <= MaxDaysApart;
}

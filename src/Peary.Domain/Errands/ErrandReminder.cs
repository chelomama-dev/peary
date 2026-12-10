using Peary.Domain.Reminders;

namespace Peary.Domain.Errands;

/// <summary>
/// When an errand's reminder rings (ADR 0010). A whole-day errand (no start time) only takes <see cref="None"/> or
/// <see cref="DayBefore"/>.
/// </summary>
public enum ErrandReminder
{
    None,
    AtStart,
    Minutes30,
    Hour1,
    Hours2,

    /// <summary>24 hours before the start time, or at 20:00 the day before for a whole-day errand.</summary>
    DayBefore,
}

/// <summary>The instant of an errand's reminder, in UTC (ADR 0005).</summary>
public static class ErrandReminders
{
    /// <summary>When the reminder of a whole-day errand rings, the day before, in the group's time zone.</summary>
    public static readonly TimeOnly WholeDayAt = new(20, 0);

    /// <summary>Whether an errand with or without a start time can have this reminder.</summary>
    public static bool IsAllowed(ErrandReminder reminder, bool hasStartTime) =>
        Enum.IsDefined(reminder) && (hasStartTime || reminder is ErrandReminder.None or ErrandReminder.DayBefore);

    /// <summary>Null without a reminder.</summary>
    /// <exception cref="ArgumentException">The reminder isn't allowed without a start time, or the zone isn't IANA.
    /// </exception>
    /// <exception cref="ArgumentNullException">There is a reminder and no time zone.</exception>
    public static DateTime? InstantOf(DateOnly date, TimeOnly? startTime, ErrandReminder reminder, string? timeZone)
    {
        if (reminder == ErrandReminder.None)
        {
            return null;
        }

        if (!IsAllowed(reminder, startTime is not null))
        {
            throw new ArgumentException("A whole-day errand can only be reminded the day before.", nameof(reminder));
        }

        ArgumentNullException.ThrowIfNull(timeZone);
        return startTime is { } time
            ? ReminderInstant.Of(date, time, MinutesBefore(reminder), timeZone)
            : ReminderInstant.Of(date.AddDays(-1), WholeDayAt, 0, timeZone);
    }

    /// <summary>How long before the start time a timed errand's reminder rings: real minutes, as
    /// <see cref="ReminderInstant.Of"/> counts them.</summary>
    public static int MinutesBefore(ErrandReminder reminder) => reminder switch
    {
        ErrandReminder.AtStart => 0,
        ErrandReminder.Minutes30 => 30,
        ErrandReminder.Hour1 => 60,
        ErrandReminder.Hours2 => 120,
        ErrandReminder.DayBefore => 24 * 60,
        _ => throw new ArgumentOutOfRangeException(nameof(reminder), reminder, "It has no time before the start."),
    };
}

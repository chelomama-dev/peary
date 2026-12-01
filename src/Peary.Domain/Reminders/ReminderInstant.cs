using Peary.Domain.Groups;

namespace Peary.Domain.Reminders;

/// <summary>When a reminder rings: a date and a time of day in the group's time zone, as a UTC instant (ADR 0005).</summary>
public static class ReminderInstant
{
    /// <summary>
    /// <paramref name="minutesBefore"/> real minutes before the local time: across a change of hour, a week before is
    /// 168 hours, not the same time of day. A local time that doesn't exist (clocks go forward) moves forward by the
    /// gap; one that happens twice (clocks go back) is the first.
    /// </summary>
    /// <exception cref="ArgumentException"><paramref name="timeZone"/> isn't a valid IANA name.</exception>
    public static DateTime Of(DateOnly date, TimeOnly time, int minutesBefore, string timeZone)
    {
        if (!GroupTimeZone.IsValid(timeZone))
        {
            throw new ArgumentException($"'{timeZone}' is not an IANA time zone.", nameof(timeZone));
        }

        var zone = TimeZoneInfo.FindSystemTimeZoneById(timeZone);
        var local = date.ToDateTime(time, DateTimeKind.Unspecified);
        return ToUtc(local, zone).AddMinutes(-minutesBefore);
    }

    /// <summary>As <see cref="Of"/>, or null without a reminder (which needs a date and a time).</summary>
    /// <exception cref="ArgumentNullException">There is a reminder and no time zone.</exception>
    internal static DateTime? OfOptional(DateOnly? date, TimeOnly? time, int? minutesBefore, string? timeZone)
    {
        if (date is not { } day || time is not { } timeOfDay || minutesBefore is not { } minutes)
        {
            return null;
        }

        ArgumentNullException.ThrowIfNull(timeZone);
        return Of(day, timeOfDay, minutes, timeZone);
    }

    /// <remarks>
    /// Asked from the UTC side, where every instant has one offset. <see cref="TimeZoneInfo.IsInvalidTime"/> misses the
    /// gap of zones whose daylight saving is negative, like Europe/Dublin.
    /// </remarks>
    private static DateTime ToUtc(DateTime local, TimeZoneInfo zone)
    {
        var asUtc = DateTime.SpecifyKind(local, DateTimeKind.Utc);
        var before = zone.GetUtcOffset(asUtc.AddDays(-1));
        var after = zone.GetUtcOffset(asUtc.AddDays(1));

        // The offset from before the change gives the first of two repeated times. In a gap neither gives the local
        // time back, and the one from before moves it forward by the gap's length
        var withBefore = asUtc - before;
        var withAfter = asUtc - after;
        return zone.GetUtcOffset(withBefore) != before && zone.GetUtcOffset(withAfter) == after
            ? withAfter
            : withBefore;
    }
}

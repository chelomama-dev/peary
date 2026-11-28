namespace Peary.Domain.Groups;

/// <summary>A group's dates and times of day are in its time zone, an IANA name such as <c>Europe/Madrid</c>.</summary>
public static class GroupTimeZone
{
    public const int MaxLength = 64;

    /// <summary>
    /// True for IANA names this machine knows. Windows ids ("Romance Standard Time") are rejected even where the
    /// runtime would understand them: the contract says IANA, and the app sends the phone's.
    /// </summary>
    public static bool IsValid(string? timeZone) =>
        !string.IsNullOrWhiteSpace(timeZone)
        && timeZone.Length <= MaxLength
        && TimeZoneInfo.TryConvertIanaIdToWindowsId(timeZone, out _)
        && TimeZoneInfo.TryFindSystemTimeZoneById(timeZone, out _);

    /// <summary>The date it is in <paramref name="timeZone"/> at the UTC instant <paramref name="utcNow"/>.</summary>
    /// <exception cref="ArgumentException">It isn't a valid IANA name.</exception>
    public static DateOnly Today(string timeZone, DateTime utcNow)
    {
        if (!IsValid(timeZone))
        {
            throw new ArgumentException($"'{timeZone}' is not an IANA time zone.", nameof(timeZone));
        }

        if (utcNow.Kind != DateTimeKind.Utc)
        {
            throw new ArgumentException("Expected a UTC time.", nameof(utcNow));
        }

        var local = TimeZoneInfo.ConvertTimeFromUtc(utcNow, TimeZoneInfo.FindSystemTimeZoneById(timeZone));
        return DateOnly.FromDateTime(local);
    }
}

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
}

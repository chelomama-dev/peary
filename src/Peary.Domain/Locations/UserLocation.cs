namespace Peary.Domain.Locations;

/// <summary>
/// A user's last known position (ADR 0011): one per user, overwritten by each newer fix, no history. It belongs to the
/// user and a group reads it only through a membership that shares it; it exists only while the user shares their
/// location with some group, and for at most <see cref="Lifetime"/> without an update.
/// </summary>
public sealed class UserLocation
{
    /// <summary>A position not updated for this long is deleted, and the reads leave it out before that.</summary>
    public static readonly TimeSpan Lifetime = TimeSpan.FromHours(24);

    /// <summary>How far in the future a phone's clock may put a fix.</summary>
    public static readonly TimeSpan MaxClockSkew = TimeSpan.FromMinutes(5);

    private UserLocation(Guid userId, DateTime receivedAt)
    {
        UserId = userId;
        ReceivedAt = receivedAt;
    }

    public Guid UserId { get; private set; }

    public double Latitude { get; private set; }

    public double Longitude { get; private set; }

    /// <summary>Metres.</summary>
    public double Accuracy { get; private set; }

    /// <summary>When the phone got the fix (UTC, by the phone's clock).</summary>
    public DateTime CapturedAt { get; private set; }

    /// <summary>When the API stored it (UTC, by the server's clock).</summary>
    public DateTime ReceivedAt { get; private set; }

    /// <exception cref="ArgumentOutOfRangeException"><paramref name="capturedAt"/> is too far in the future.</exception>
    public static UserLocation Create(Guid userId, Position position, DateTime capturedAt, DateTime now)
    {
        if (userId == Guid.Empty)
        {
            throw new ArgumentException("A location needs an owner.", nameof(userId));
        }

        var location = new UserLocation(userId, now);
        location.Set(position, CheckCapturedAt(capturedAt, now), now);
        return location;
    }

    /// <summary>
    /// Takes a new fix, unless it is older than the one kept: a late background run never overwrites a newer one.
    /// Returns whether it changed.
    /// </summary>
    /// <exception cref="ArgumentOutOfRangeException"><paramref name="capturedAt"/> is too far in the future.</exception>
    public bool Update(Position position, DateTime capturedAt, DateTime now)
    {
        if (CheckCapturedAt(capturedAt, now) < CapturedAt)
        {
            return false;
        }

        Set(position, capturedAt, now);
        return true;
    }

    /// <summary>Whether a fix captured then may be stored now.</summary>
    public static bool IsAcceptableCaptureTime(DateTime capturedAt, DateTime now) => capturedAt <= now + MaxClockSkew;

    private void Set(Position position, DateTime capturedAt, DateTime now)
    {
        Latitude = position.Latitude;
        Longitude = position.Longitude;
        Accuracy = position.Accuracy;
        CapturedAt = capturedAt;
        ReceivedAt = now;
    }

    private static DateTime CheckCapturedAt(DateTime capturedAt, DateTime now) =>
        IsAcceptableCaptureTime(capturedAt, now)
            ? capturedAt
            : throw new ArgumentOutOfRangeException(
                nameof(capturedAt), capturedAt, $"A fix can't be more than {MaxClockSkew} in the future.");
}

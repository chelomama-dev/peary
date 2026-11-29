using Peary.Domain.Calendar;

namespace Peary.Domain.Shifts;

/// <summary>
/// "This user works this type of shift on this date". A day has at most one (ADR 0004): the user and the date are
/// the key. The date is the worker's local wall date, with no time zone.
/// </summary>
public sealed class Shift
{
    private Shift(Guid userId, DateOnly date, Guid shiftTypeId)
    {
        UserId = userId;
        Date = date;
        ShiftTypeId = shiftTypeId;
    }

    public Guid UserId { get; private set; }

    public DateOnly Date { get; private set; }

    /// <summary>One of the same user's types (checked by the caller, who has them; the database enforces it too).</summary>
    public Guid ShiftTypeId { get; private set; }

    /// <exception cref="ArgumentException">The date is out of <see cref="CalendarDates"/>' limits, or an id is empty.</exception>
    public static Shift Paint(Guid userId, DateOnly date, Guid shiftTypeId)
    {
        if (userId == Guid.Empty)
        {
            throw new ArgumentException("A shift needs an owner.", nameof(userId));
        }

        if (!CalendarDates.IsWritable(date))
        {
            throw new ArgumentOutOfRangeException(nameof(date), date, "A shift's date is between 2000 and 2100.");
        }

        return new Shift(userId, date, CheckType(shiftTypeId));
    }

    /// <summary>The day changes to another of the user's types.</summary>
    public void Repaint(Guid shiftTypeId) => ShiftTypeId = CheckType(shiftTypeId);

    private static Guid CheckType(Guid shiftTypeId) =>
        shiftTypeId != Guid.Empty ? shiftTypeId : throw new ArgumentException("A shift needs a type.", nameof(shiftTypeId));
}

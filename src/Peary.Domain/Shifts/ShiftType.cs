using System.Text.RegularExpressions;
using Peary.Domain.Common;

namespace Peary.Domain.Shifts;

/// <summary>What a shift type says: everything its owner can set.</summary>
/// <param name="StartTime">Local wall time, with no time zone (ADR 0004). Null with <paramref name="EndTime"/>: a type
/// with no hours ("Libre", "Vacaciones").</param>
/// <param name="EndTime">Earlier than or equal to <paramref name="StartTime"/>: it ends the next day ("Noche").</param>
public sealed record ShiftTypeDetails(string Name, string Code, string Color, TimeOnly? StartTime, TimeOnly? EndTime);

/// <summary>
/// A kind of work shift ("Mañana, M, 07:00 to 15:00") that its owner paints on the days of the calendar. Belongs to
/// the user, not to a group (ADR 0004).
/// </summary>
public sealed partial class ShiftType
{
    public const int NameMaxLength = 30;
    public const int CodeMaxLength = 3;
    public const int ColorLength = 7;

    /// <summary>How many types a user can have.</summary>
    public const int MaxPerUser = 20;

    private ShiftType(Guid id, Guid userId, DateTime createdAt)
    {
        Id = id;
        UserId = userId;
        CreatedAt = createdAt;
        Name = string.Empty;
        Code = string.Empty;
        Color = string.Empty;
    }

    public Guid Id { get; private set; }

    /// <summary>Its owner.</summary>
    public Guid UserId { get; private set; }

    /// <summary>Unique among the owner's types, ignoring case (checked by the caller, who has them all).</summary>
    public string Name { get; private set; }

    public string Code { get; private set; }

    /// <summary><c>#RRGGBB</c>, upper case.</summary>
    public string Color { get; private set; }

    public TimeOnly? StartTime { get; private set; }

    public TimeOnly? EndTime { get; private set; }

    public DateTime CreatedAt { get; private set; }

    public ShiftTypeDetails Details => new(Name, Code, Color, StartTime, EndTime);

    /// <param name="existingCount">How many types the user has now.</param>
    /// <exception cref="DomainException">The user already has <see cref="MaxPerUser"/> types.</exception>
    /// <exception cref="ArgumentException">The details break a rule of <see cref="ShiftTypeDetails"/>.</exception>
    public static ShiftType Create(Guid userId, ShiftTypeDetails details, int existingCount, DateTime now)
    {
        if (userId == Guid.Empty)
        {
            throw new ArgumentException("A shift type needs an owner.", nameof(userId));
        }

        if (existingCount >= MaxPerUser)
        {
            throw new DomainException(
                $"Ya tienes {MaxPerUser} tipos de turno, el máximo. Borra alguno que no uses antes de crear otro.");
        }

        var type = new ShiftType(Guid.CreateVersion7(), userId, now);
        type.Apply(details);
        return type;
    }

    /// <exception cref="ArgumentException">The details break a rule of <see cref="ShiftTypeDetails"/>.</exception>
    public void Change(ShiftTypeDetails details) => Apply(details);

    public static bool IsColor(string? color) => color is not null && ColorPattern().IsMatch(color);

    private void Apply(ShiftTypeDetails details)
    {
        var name = details.Name?.Trim();
        if (string.IsNullOrEmpty(name) || name.Length > NameMaxLength)
        {
            throw new ArgumentException($"A shift type's name has 1 to {NameMaxLength} characters.", nameof(details));
        }

        var code = details.Code?.Trim();
        if (string.IsNullOrEmpty(code) || code.Length > CodeMaxLength)
        {
            throw new ArgumentException($"A shift type's code has 1 to {CodeMaxLength} characters.", nameof(details));
        }

        if (!IsColor(details.Color))
        {
            throw new ArgumentException("A shift type's color is #RRGGBB.", nameof(details));
        }

        if (details.StartTime is null != details.EndTime is null)
        {
            throw new ArgumentException("A shift type has both a start and an end time, or neither.", nameof(details));
        }

        Name = name;
        Code = code;
        Color = details.Color.ToUpperInvariant();
        StartTime = details.StartTime;
        EndTime = details.EndTime;
    }

    [GeneratedRegex("^#[0-9A-Fa-f]{6}$")]
    private static partial Regex ColorPattern();
}

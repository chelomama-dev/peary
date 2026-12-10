using System.Buffers.Text;
using System.Globalization;
using System.Text;
using Peary.Domain.Errands;

namespace Peary.Application.Errands;

/// <summary>Whose errands to list.</summary>
public enum ErrandAssigneeFilter
{
    Anyone,

    /// <summary>The ones for everyone (no assignee).</summary>
    Everyone,

    /// <summary>The ones assigned to <see cref="ErrandListQuery.AssigneeId"/>.</summary>
    User,

    /// <summary>The ones assigned to <see cref="ErrandListQuery.AssigneeId"/> or to everyone: <c>assignee=me</c>.</summary>
    UserOrEveryone,
}

/// <summary>
/// A page of a group's errands with one status, or all of them (docs/api.md, "List errands"). Open errands come by
/// date, earliest first, the whole-day ones before the timed ones on the same date, then by start time; ties go by
/// creation (and ID). Done errands come by completion, newest first. All of them (<see cref="Status"/> null) come in
/// the order of open errands.
/// </summary>
/// <param name="Status">Null: every errand, open or done.</param>
/// <param name="AssigneeId">With <see cref="ErrandAssigneeFilter.User"/> and
/// <see cref="ErrandAssigneeFilter.UserOrEveryone"/>.</param>
/// <param name="From">Only errands on this date or later.</param>
/// <param name="To">Only errands on this date or earlier.</param>
/// <param name="After">Continue after the errand at this position (the last one of the previous page).</param>
/// <param name="Take">How many errands at most.</param>
/// <param name="Category">Null: every category.</param>
public sealed record ErrandListQuery(
    Guid GroupId,
    ErrandStatus? Status,
    ErrandAssigneeFilter Assignee,
    Guid? AssigneeId,
    ErrandListPosition? After,
    int Take,
    DateOnly? From = null,
    DateOnly? To = null,
    ErrandCategory? Category = null)
{
    /// <summary>Whether the list goes by completion (done errands) rather than by date (open ones, or all).</summary>
    public bool ByCompletion => Status == ErrandStatus.Done;
}

/// <summary>
/// Where an errand sits in its list: the values it is sorted by. In the list of open errands, or of all of them
/// (<see cref="Status"/> null), <see cref="Date"/>, <see cref="StartTime"/> and <see cref="At"/> (its creation); in
/// the list of done errands, only <see cref="At"/> (its completion). The ID breaks ties.
/// </summary>
public sealed record ErrandListPosition(ErrandStatus? Status, DateOnly? Date, TimeOnly? StartTime, DateTime At, Guid Id)
{
    /// <summary>The errand's position in its own status' list.</summary>
    public static ErrandListPosition Of(Errand errand) => Of(errand, errand.Status);

    /// <summary>The errand's position in the list of <paramref name="status"/> (null: all errands).</summary>
    public static ErrandListPosition Of(Errand errand, ErrandStatus? status) => status == ErrandStatus.Done
        ? new(ErrandStatus.Done, null, null, errand.CompletedAt!.Value, errand.Id)
        : new(status, errand.Date, errand.StartTime, errand.CreatedAt, errand.Id);

    /// <summary>The opaque <c>nextCursor</c> of the contract.</summary>
    public string ToCursor()
    {
        var text = string.Join('|',
            Status switch { ErrandStatus.Done => "d", ErrandStatus.Open => "o", _ => "a" },
            Date?.DayNumber.ToString(CultureInfo.InvariantCulture) ?? "",
            StartTime?.Ticks.ToString(CultureInfo.InvariantCulture) ?? "",
            At.Ticks.ToString(CultureInfo.InvariantCulture),
            Id.ToString("N"));
        return Base64Url.EncodeToString(Encoding.UTF8.GetBytes(text));
    }

    /// <summary>Reads a cursor made by <see cref="ToCursor"/>; false for anything else.</summary>
    public static bool TryParse(string cursor, out ErrandListPosition position)
    {
        position = null!;
        string text;
        try
        {
            text = Encoding.UTF8.GetString(Base64Url.DecodeFromChars(cursor));
        }
        catch (FormatException)
        {
            return false;
        }

        var parts = text.Split('|');
        if (parts.Length != 5
            || parts[0] is not ("o" or "d" or "a")
            || !TryParseOptional(parts[1], out var dayNumber)
            || !TryParseOptional(parts[2], out var timeTicks)
            || !long.TryParse(parts[3], NumberStyles.None, CultureInfo.InvariantCulture, out var atTicks)
            || !Guid.TryParseExact(parts[4], "N", out var id)
            || dayNumber is < 0 or > 3652058 // DateOnly.MaxValue.DayNumber
            || timeTicks is < 0 or >= TimeSpan.TicksPerDay
            || atTicks > DateTime.MaxValue.Ticks)
        {
            return false;
        }

        ErrandStatus? status = parts[0] switch { "d" => ErrandStatus.Done, "o" => ErrandStatus.Open, _ => null };
        position = new ErrandListPosition(
            status,
            dayNumber is { } day ? DateOnly.FromDayNumber((int)day) : null,
            timeTicks is { } ticks ? new TimeOnly(ticks) : null,
            new DateTime(atTicks, DateTimeKind.Utc),
            id);
        // As ErrandListPosition.Of makes them: by date there's always a date; by completion there's neither
        return status != ErrandStatus.Done
            ? position.Date is not null
            : position.Date is null && position.StartTime is null;
    }

    private static bool TryParseOptional(string value, out long? number)
    {
        number = null;
        if (value.Length == 0)
        {
            return true;
        }

        if (!long.TryParse(value, NumberStyles.None, CultureInfo.InvariantCulture, out var parsed))
        {
            return false;
        }

        number = parsed;
        return true;
    }
}

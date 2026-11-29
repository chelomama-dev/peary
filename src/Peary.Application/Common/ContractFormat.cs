using System.Globalization;
using Peary.Domain.Calendar;

namespace Peary.Application.Common;

/// <summary>How the contract spells dates (<c>"2026-11-28"</c>) and times of day (<c>"17:30"</c>).</summary>
public static class ContractFormat
{
    private const string DateFormat = "yyyy-MM-dd";
    private const string TimeFormat = "HH:mm";

    public static string Format(DateOnly date) => date.ToString(DateFormat, CultureInfo.InvariantCulture);

    public static string Format(TimeOnly time) => time.ToString(TimeFormat, CultureInfo.InvariantCulture);

    public static bool TryParseDate(string? value, out DateOnly date) =>
        DateOnly.TryParseExact(value, DateFormat, CultureInfo.InvariantCulture, DateTimeStyles.None, out date);

    public static bool TryParseTime(string? value, out TimeOnly time) =>
        TimeOnly.TryParseExact(value, TimeFormat, CultureInfo.InvariantCulture, DateTimeStyles.None, out time);
}

internal static class DateRangeValidation
{
    /// <summary>
    /// Checks the <c>from</c> and <c>to</c> of a query: dates, both included, <c>from</c> not after <c>to</c> and at
    /// most <see cref="CalendarDates.MaxDaysApart"/> days apart. Either may be missing unless
    /// <paramref name="required"/>. Returns what parsed (null if missing or malformed).
    /// </summary>
    public static (DateOnly? From, DateOnly? To) CheckRange(
        this Validation validation, string? from, string? to, bool required)
    {
        var fromDate = Parse(validation, from, "from", required);
        var toDate = Parse(validation, to, "to", required);
        if (fromDate is { } start && toDate is { } end)
        {
            validation.Check(
                CalendarDates.IsValidRange(start, end),
                "to",
                $"'to' is 'from' or later, at most {CalendarDates.MaxDaysApart} days after it.");
        }

        return (fromDate, toDate);
    }

    private static DateOnly? Parse(Validation validation, string? value, string field, bool required)
    {
        if (value is null)
        {
            validation.Check(!required, field, $"'{field}' is required.");
            return null;
        }

        var valid = ContractFormat.TryParseDate(value, out var date);
        validation.Check(valid, field, $"'{field}' must be a date such as '2026-11-28'.");
        return valid ? date : null;
    }
}

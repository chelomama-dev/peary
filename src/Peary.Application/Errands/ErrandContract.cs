using Peary.Application.Common;
using Peary.Domain.Errands;

namespace Peary.Application.Errands;

/// <summary>How the contract spells an errand's values (docs/api.md, "Errands").</summary>
public static class ErrandContract
{
    public const string Open = "open";
    public const string Done = "done";
    public const string All = "all";

    private static readonly IReadOnlyDictionary<ErrandCategory, string> Categories = new Dictionary<ErrandCategory, string>
    {
        [ErrandCategory.Shopping] = "shopping",
        [ErrandCategory.Health] = "health",
        [ErrandCategory.Vehicle] = "vehicle",
        [ErrandCategory.Home] = "home",
        [ErrandCategory.Paperwork] = "paperwork",
        [ErrandCategory.Event] = "event",
        [ErrandCategory.Pickup] = "pickup",
        [ErrandCategory.Other] = "other",
    };

    private static readonly IReadOnlyDictionary<ErrandRecurrence, string> Recurrences =
        new Dictionary<ErrandRecurrence, string>
        {
            [ErrandRecurrence.None] = "none",
            [ErrandRecurrence.Daily] = "daily",
            [ErrandRecurrence.Weekly] = "weekly",
            [ErrandRecurrence.Monthly] = "monthly",
            [ErrandRecurrence.Yearly] = "yearly",
        };

    private static readonly IReadOnlyDictionary<ErrandReminder, string> Reminders = new Dictionary<ErrandReminder, string>
    {
        [ErrandReminder.None] = "none",
        [ErrandReminder.AtStart] = "atStart",
        [ErrandReminder.Minutes30] = "minutes30",
        [ErrandReminder.Hour1] = "hour1",
        [ErrandReminder.Hours2] = "hours2",
        [ErrandReminder.DayBefore] = "dayBefore",
    };

    /// <summary>"'shopping', 'health', … or 'other'", for the messages of a 400.</summary>
    public static readonly string CategoryList = List(Categories.Values);

    public static readonly string RecurrenceList = List(Recurrences.Values);

    public static readonly string ReminderList = List(Reminders.Values);

    public static string ToContract(ErrandCategory category) => Categories[category];

    public static ErrandCategory? ParseCategory(string? category) => Parse(Categories, category);

    public static string ToContract(ErrandRecurrence recurrence) => Recurrences[recurrence];

    public static ErrandRecurrence? ParseRecurrence(string? recurrence) => Parse(Recurrences, recurrence);

    public static string ToContract(ErrandReminder reminder) => Reminders[reminder];

    public static ErrandReminder? ParseReminder(string? reminder) => Parse(Reminders, reminder);

    public static string ToContract(ErrandStatus status) => status == ErrandStatus.Done ? Done : Open;

    public static ErrandStatus? ParseStatus(string? status) => status switch
    {
        Open => ErrandStatus.Open,
        Done => ErrandStatus.Done,
        _ => null,
    };

    public static string Format(DateOnly date) => ContractFormat.Format(date);

    public static string Format(TimeOnly time) => ContractFormat.Format(time);

    public static bool TryParseDate(string? value, out DateOnly date) => ContractFormat.TryParseDate(value, out date);

    public static bool TryParseTime(string? value, out TimeOnly time) => ContractFormat.TryParseTime(value, out time);

    // Exact spelling only: the contract's values are case-sensitive
    private static T? Parse<T>(IReadOnlyDictionary<T, string> values, string? value)
        where T : struct, Enum
    {
        foreach (var (key, spelling) in values)
        {
            if (spelling == value)
            {
                return key;
            }
        }

        return null;
    }

    private static string List(IEnumerable<string> values)
    {
        var quoted = values.Select(v => $"'{v}'").ToList();
        return $"{string.Join(", ", quoted[..^1])} or {quoted[^1]}";
    }
}

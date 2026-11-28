using System.Globalization;
using Peary.Domain.Tasks;

namespace Peary.Application.Tasks;

/// <summary>How the contract spells a task's values (docs/api.md, Tasks).</summary>
public static class TaskContract
{
    public const string Open = "open";
    public const string Done = "done";

    private const string DateFormat = "yyyy-MM-dd";
    private const string TimeFormat = "HH:mm";

    public static string ToContract(TaskRecurrence recurrence) => recurrence switch
    {
        TaskRecurrence.Daily => "daily",
        TaskRecurrence.Weekly => "weekly",
        TaskRecurrence.Monthly => "monthly",
        _ => "none",
    };

    public static TaskRecurrence? ParseRecurrence(string? recurrence) => recurrence switch
    {
        "none" => TaskRecurrence.None,
        "daily" => TaskRecurrence.Daily,
        "weekly" => TaskRecurrence.Weekly,
        "monthly" => TaskRecurrence.Monthly,
        _ => null,
    };

    public static string ToContract(TaskItemStatus status) => status == TaskItemStatus.Done ? Done : Open;

    public static TaskItemStatus? ParseStatus(string? status) => status switch
    {
        Open => TaskItemStatus.Open,
        Done => TaskItemStatus.Done,
        _ => null,
    };

    public static string Format(DateOnly date) => date.ToString(DateFormat, CultureInfo.InvariantCulture);

    public static string Format(TimeOnly time) => time.ToString(TimeFormat, CultureInfo.InvariantCulture);

    public static bool TryParseDate(string? value, out DateOnly date) =>
        DateOnly.TryParseExact(value, DateFormat, CultureInfo.InvariantCulture, DateTimeStyles.None, out date);

    public static bool TryParseTime(string? value, out TimeOnly time) =>
        TimeOnly.TryParseExact(value, TimeFormat, CultureInfo.InvariantCulture, DateTimeStyles.None, out time);
}

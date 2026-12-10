using Peary.Application.Common;
using Peary.Domain.Tasks;

namespace Peary.Application.Tasks;

/// <summary>How the contract spells a task's values (docs/api.md, Tasks).</summary>
public static class TaskContract
{
    public const string Open = "open";
    public const string Done = "done";
    public const string All = "all";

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

    public static string Format(DateOnly date) => ContractFormat.Format(date);

    public static string Format(TimeOnly time) => ContractFormat.Format(time);

    public static bool TryParseDate(string? value, out DateOnly date) => ContractFormat.TryParseDate(value, out date);

    public static bool TryParseTime(string? value, out TimeOnly time) => ContractFormat.TryParseTime(value, out time);
}

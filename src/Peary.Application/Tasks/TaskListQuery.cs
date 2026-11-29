using System.Buffers.Text;
using System.Globalization;
using System.Text;
using Peary.Domain.Tasks;

namespace Peary.Application.Tasks;

/// <summary>Whose tasks to list.</summary>
public enum TaskAssigneeFilter
{
    Anyone,
    Unassigned,
    User,
}

/// <summary>
/// A page of a group's tasks with one status, or all of them (docs/api.md, "List tasks"). Open tasks come by due date
/// and time, earliest first, the whole-day ones before the timed ones on the same date, then the ones with no date;
/// ties go by creation (and ID). Done tasks come by completion, newest first. All of them (<see cref="Status"/> null)
/// come in the order of open tasks.
/// </summary>
/// <param name="Status">Null: every task, open or done.</param>
/// <param name="AssigneeId">With <see cref="TaskAssigneeFilter.User"/>.</param>
/// <param name="From">Only tasks due on this date or later (tasks with no date are left out).</param>
/// <param name="To">Only tasks due on this date or earlier (tasks with no date are left out).</param>
/// <param name="After">Continue after the task at this position (the last one of the previous page).</param>
/// <param name="Take">How many tasks at most.</param>
public sealed record TaskListQuery(
    Guid GroupId,
    TaskItemStatus? Status,
    TaskAssigneeFilter Assignee,
    Guid? AssigneeId,
    TaskListPosition? After,
    int Take,
    DateOnly? From = null,
    DateOnly? To = null)
{
    /// <summary>Whether the list goes by completion (done tasks) rather than by due date (open ones, or all).</summary>
    public bool ByCompletion => Status == TaskItemStatus.Done;
}

/// <summary>
/// Where a task sits in its list: the values it is sorted by. In the list of open tasks, or of all of them
/// (<see cref="Status"/> null), <see cref="DueDate"/>, <see cref="DueTime"/> and <see cref="At"/> (its creation); in
/// the list of done tasks, only <see cref="At"/> (its completion). The ID breaks ties.
/// </summary>
public sealed record TaskListPosition(TaskItemStatus? Status, DateOnly? DueDate, TimeOnly? DueTime, DateTime At, Guid Id)
{
    /// <summary>The task's position in its own status' list.</summary>
    public static TaskListPosition Of(TaskItem task) => Of(task, task.Status);

    /// <summary>The task's position in the list of <paramref name="status"/> (null: all tasks).</summary>
    public static TaskListPosition Of(TaskItem task, TaskItemStatus? status) => status == TaskItemStatus.Done
        ? new(TaskItemStatus.Done, null, null, task.CompletedAt!.Value, task.Id)
        : new(status, task.DueDate, task.DueTime, task.CreatedAt, task.Id);

    /// <summary>The opaque <c>nextCursor</c> of the contract.</summary>
    public string ToCursor()
    {
        var text = string.Join('|',
            Status switch { TaskItemStatus.Done => "d", TaskItemStatus.Open => "o", _ => "a" },
            DueDate?.DayNumber.ToString(CultureInfo.InvariantCulture) ?? "",
            DueTime?.Ticks.ToString(CultureInfo.InvariantCulture) ?? "",
            At.Ticks.ToString(CultureInfo.InvariantCulture),
            Id.ToString("N"));
        return Base64Url.EncodeToString(Encoding.UTF8.GetBytes(text));
    }

    /// <summary>Reads a cursor made by <see cref="ToCursor"/>; false for anything else.</summary>
    public static bool TryParse(string cursor, out TaskListPosition position)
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

        TaskItemStatus? status = parts[0] switch { "d" => TaskItemStatus.Done, "o" => TaskItemStatus.Open, _ => null };
        position = new TaskListPosition(
            status,
            dayNumber is { } day ? DateOnly.FromDayNumber((int)day) : null,
            timeTicks is { } ticks ? new TimeOnly(ticks) : null,
            new DateTime(atTicks, DateTimeKind.Utc),
            id);
        // As TaskListPosition.Of makes them: by due date a time comes with a date; by completion there's neither
        return status != TaskItemStatus.Done
            ? position.DueTime is null || position.DueDate is not null
            : position.DueDate is null && position.DueTime is null;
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

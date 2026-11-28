using Peary.Application.Common;
using Peary.Domain.Tasks;

namespace Peary.Application.Tasks;

/// <summary>The task object of the contract.</summary>
public sealed record TaskResponse(
    Guid TaskId,
    string Title,
    string? Notes,
    TaskPersonResponse? Assignee,
    string? DueDate,
    string? DueTime,
    string Recurrence,
    int? ReminderMinutesBefore,
    string Status,
    DateTime? CompletedAt,
    TaskPersonResponse? CompletedBy,
    TaskPersonResponse CreatedBy,
    DateTime CreatedAt,
    DateTime UpdatedAt);

/// <summary>Someone on a task. A user who left the group keeps their name here.</summary>
public sealed record TaskPersonResponse(Guid UserId, string? Name);

public sealed record TaskListResponse(IReadOnlyList<TaskResponse> Items, string? NextCursor);

public sealed record CompleteTaskResponse(TaskResponse Completed, TaskResponse? Next);

/// <summary>Builds task objects, looking up the names of everyone on them in one query.</summary>
public sealed class TaskResponseBuilder(IUserRepository users)
{
    public async Task<TaskResponse> BuildAsync(TaskItem task, CancellationToken cancellationToken) =>
        (await BuildAsync([task], cancellationToken))[0];

    public async Task<IReadOnlyList<TaskResponse>> BuildAsync(
        IReadOnlyList<TaskItem> tasks, CancellationToken cancellationToken)
    {
        var people = tasks
            .SelectMany(t => new[] { t.AssigneeId, t.CompletedById, t.CreatedById })
            .OfType<Guid>()
            .ToHashSet();
        var names = await users.GetNamesAsync(people, cancellationToken);

        TaskPersonResponse Person(Guid userId) => new(userId, names.GetValueOrDefault(userId));

        return
        [
            .. tasks.Select(t => new TaskResponse(
                t.Id,
                t.Title,
                t.Notes,
                t.AssigneeId is { } assignee ? Person(assignee) : null,
                t.DueDate is { } date ? TaskContract.Format(date) : null,
                t.DueTime is { } time ? TaskContract.Format(time) : null,
                TaskContract.ToContract(t.Recurrence),
                t.ReminderMinutesBefore,
                TaskContract.ToContract(t.Status),
                t.CompletedAt,
                t.CompletedById is { } completedBy ? Person(completedBy) : null,
                Person(t.CreatedById),
                t.CreatedAt,
                t.UpdatedAt)),
        ];
    }
}

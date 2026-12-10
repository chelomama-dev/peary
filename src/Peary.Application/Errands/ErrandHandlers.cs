using System.Globalization;
using Peary.Application.Common;
using Peary.Application.Groups;
using Peary.Application.Reminders;
using Peary.Domain.Groups;
using Peary.Domain.Tasks;

namespace Peary.Application.Tasks;

/// <summary>Only <c>title</c> is required; the rest default to <c>null</c> and <c>none</c>.</summary>
public sealed record CreateTaskRequest(
    string? Title,
    string? Notes,
    string? AssigneeId,
    string? DueDate,
    string? DueTime,
    string? Recurrence,
    int? ReminderMinutesBefore);

/// <summary>Only the fields that change. Nullable fields are cleared with <c>null</c>; for <c>title</c> and
/// <c>recurrence</c>, which aren't nullable, <c>null</c> means "not sent".</summary>
public sealed record ChangeTaskRequest(
    Optional<string?> Title,
    Optional<string?> Notes,
    Optional<string?> AssigneeId,
    Optional<string?> DueDate,
    Optional<string?> DueTime,
    Optional<string?> Recurrence,
    Optional<int?> ReminderMinutesBefore);

/// <summary>The query string of <c>GET /api/groups/{groupId}/tasks</c>, as sent.</summary>
public sealed record ListTasksRequest(
    string? Status, string? Assignee, string? Cursor, string? Limit, string? From = null, string? To = null);

/// <summary><c>GET /api/groups/{groupId}/tasks</c>: a page of the group's tasks, filtered.</summary>
public sealed class ListTasksHandler(GroupContext context, ITaskRepository tasks, TaskResponseBuilder responses)
{
    public const int DefaultLimit = 50;
    public const int MaxLimit = 100;

    public async Task<TaskListResponse> HandleAsync(ListTasksRequest request, CancellationToken cancellationToken)
    {
        var validation = new Validation();

        // null: every task (status=all)
        TaskItemStatus? status = TaskItemStatus.Open;
        var statusValid = true;
        if (request.Status is not null && request.Status != TaskContract.All)
        {
            status = TaskContract.ParseStatus(request.Status);
            statusValid = validation.Passes(
                status is not null, "status", "The status must be 'open', 'done' or 'all'.");
        }
        else if (request.Status == TaskContract.All)
        {
            status = null;
        }

        var (from, to) = validation.CheckRange(request.From, request.To, required: false);

        var assignee = TaskAssigneeFilter.Anyone;
        Guid? assigneeId = null;
        switch (request.Assignee)
        {
            case null:
                break;
            case "me":
                assignee = TaskAssigneeFilter.User;
                assigneeId = context.UserId;
                break;
            case "unassigned":
                assignee = TaskAssigneeFilter.Unassigned;
                break;
            default:
                var valid = Guid.TryParse(request.Assignee, out var userId);
                validation.Check(valid, "assignee", "The assignee must be 'me', 'unassigned' or a userId.");
                assignee = TaskAssigneeFilter.User;
                assigneeId = userId;
                break;
        }

        var limit = DefaultLimit;
        if (request.Limit is not null)
        {
            validation.Check(
                int.TryParse(request.Limit, NumberStyles.None, CultureInfo.InvariantCulture, out limit)
                && limit is >= 1 and <= MaxLimit,
                "limit",
                $"The limit is 1 to {MaxLimit}.");
        }

        TaskListPosition? after = null;
        if (request.Cursor is not null)
        {
            // An invalid status is reported on its own: a cursor can't be checked against it
            validation.Check(
                TaskListPosition.TryParse(request.Cursor, out after!) && (!statusValid || after.Status == status),
                "cursor",
                "The cursor must be the nextCursor of the previous page, with the same status.");
        }

        validation.ThrowIfInvalid();

        // One more than the page, to know whether there's another one
        var page = await tasks.ListAsync(
            new TaskListQuery(context.GroupId, status, assignee, assigneeId, after, limit + 1, from, to), cancellationToken);
        var items = page.Take(limit).ToList();
        var nextCursor = page.Count > limit ? TaskListPosition.Of(items[^1], status).ToCursor() : null;

        return new TaskListResponse(await responses.BuildAsync(items, cancellationToken), nextCursor);
    }
}

/// <summary><c>POST /api/groups/{groupId}/tasks</c>. Notifies the assignee if it isn't the caller.</summary>
public sealed class CreateTaskHandler(
    GroupContext context,
    IGroupRepository groups,
    ITaskRepository tasks,
    TaskResponseBuilder responses,
    ITaskNotifier notifier,
    IReminderScheduler reminders,
    IUnitOfWork unitOfWork,
    TimeProvider time)
{
    public async Task<TaskResponse> HandleAsync(CreateTaskRequest request, CancellationToken cancellationToken)
    {
        // Tracked: assigning someone, or setting a reminder, saves the group's version too, so it can't race with them
        // leaving or with a change of the group's time zone (PearyDbContext)
        var group = await groups.GetAsync(context.GroupId, cancellationToken)
            ?? throw new NotFoundException($"Group {context.GroupId} was not found.");

        var fields = new TaskFields(
            request.Title,
            request.Notes,
            request.AssigneeId,
            request.DueDate,
            request.DueTime,
            request.Recurrence ?? TaskContract.ToContract(TaskRecurrence.None),
            request.ReminderMinutesBefore);
        var details = fields.Resolve(current: null, group);

        var task = TaskItem.Create(context.GroupId, details, context.UserId, time.UtcNow(), group.TimeZone);
        tasks.Add(task);
        await unitOfWork.SaveChangesAsync(cancellationToken);

        if (task.AssigneeId is { } assignee && assignee != context.UserId)
        {
            await notifier.TaskAssignedAsync(task, context.UserId, cancellationToken);
        }

        // Last, so a queue that is down doesn't delay the push
        await reminders.ScheduleAsync([Reminder.ToSchedule(task)]);

        return await responses.BuildAsync(task, cancellationToken);
    }
}

/// <summary><c>GET /api/groups/{groupId}/tasks/{taskId}</c>.</summary>
public sealed class GetTaskHandler(GroupContext context, ITaskRepository tasks, TaskResponseBuilder responses)
{
    public async Task<TaskResponse> HandleAsync(Guid taskId, CancellationToken cancellationToken)
    {
        var task = await tasks.ReadAsync(context.GroupId, taskId, cancellationToken)
            ?? throw TaskNotFound(taskId);

        return await responses.BuildAsync(task, cancellationToken);
    }

    internal static NotFoundException TaskNotFound(Guid taskId) => new($"Task {taskId} was not found.");
}

/// <summary>
/// <c>PATCH /api/groups/{groupId}/tasks/{taskId}</c>: 409 if it's done. Notifies a new assignee who isn't the caller.
/// </summary>
public sealed class ChangeTaskHandler(
    GroupContext context,
    IGroupRepository groups,
    ITaskRepository tasks,
    TaskResponseBuilder responses,
    ITaskNotifier notifier,
    IReminderScheduler reminders,
    IUnitOfWork unitOfWork,
    TimeProvider time)
{
    public async Task<TaskResponse> HandleAsync(
        Guid taskId, ChangeTaskRequest request, CancellationToken cancellationToken)
    {
        var task = await tasks.GetAsync(context.GroupId, taskId, cancellationToken)
            ?? throw GetTaskHandler.TaskNotFound(taskId);
        // Before validating: whatever was sent, a done task can't change
        task.EnsureOpen();

        var assigneeBefore = task.AssigneeId;
        var fields = new TaskFields(
            request.Title,
            request.Notes,
            request.AssigneeId,
            request.DueDate,
            request.DueTime,
            request.Recurrence,
            request.ReminderMinutesBefore);

        // The group only to assign someone (to check they're a member) or with a reminder (for its time zone), and
        // tracked so its version is saved too and the change can't race with them leaving or with the zone changing
        // (PearyDbContext). Unassigning or any other change needs neither
        Group? group = null;
        if (fields.AssignsSomeone || fields.SetsReminder || task.ReminderMinutesBefore is not null)
        {
            group = await groups.GetAsync(context.GroupId, cancellationToken)
                ?? throw new NotFoundException($"Group {context.GroupId} was not found.");
        }

        task.Change(fields.Resolve(task.Details, group), time.UtcNow(), group?.TimeZone);
        await unitOfWork.SaveChangesAsync(cancellationToken);

        if (task.AssigneeId is { } assignee && assignee != assigneeBefore && assignee != context.UserId)
        {
            await notifier.TaskAssignedAsync(task, context.UserId, cancellationToken);
        }

        // Last, so a queue that is down doesn't delay the push
        await reminders.ScheduleAsync([Reminder.ToSchedule(task)]);

        return await responses.BuildAsync(task, cancellationToken);
    }
}

/// <summary><c>DELETE /api/groups/{groupId}/tasks/{taskId}</c>.</summary>
public sealed class DeleteTaskHandler(GroupContext context, ITaskRepository tasks, IUnitOfWork unitOfWork)
{
    public async Task HandleAsync(Guid taskId, CancellationToken cancellationToken)
    {
        var task = await tasks.GetAsync(context.GroupId, taskId, cancellationToken)
            ?? throw GetTaskHandler.TaskNotFound(taskId);

        tasks.Remove(task);
        await unitOfWork.SaveChangesAsync(cancellationToken);
    }
}

/// <summary>
/// <c>POST /api/groups/{groupId}/tasks/{taskId}/complete</c>: done by the caller; a repeating task gets its next
/// one, due on the next date that isn't already past in the group's time zone. 409 if it's already done.
/// </summary>
public sealed class CompleteTaskHandler(
    GroupContext context,
    IGroupRepository groups,
    ITaskRepository tasks,
    TaskResponseBuilder responses,
    IReminderScheduler reminders,
    IUnitOfWork unitOfWork,
    TimeProvider time)
{
    public async Task<CompleteTaskResponse> HandleAsync(Guid taskId, CancellationToken cancellationToken)
    {
        var task = await tasks.GetAsync(context.GroupId, taskId, cancellationToken)
            ?? throw GetTaskHandler.TaskNotFound(taskId);
        var now = time.UtcNow();

        // The group only for its time zone, when a next task is created. No need to track it against members
        // leaving (PearyDbContext): the next task copies this one's assignee, and their leaving unassigns this task
        // too, so the two saves conflict on this task's version whichever goes first. The next task's reminder does
        // need it: the zone could change meanwhile
        DateOnly? today = null;
        Group? group = null;
        if (task.CompletionCreatesNext)
        {
            group = (task.ReminderMinutesBefore is null
                    ? await groups.ReadAsync(context.GroupId, cancellationToken)
                    : await groups.GetAsync(context.GroupId, cancellationToken))
                ?? throw new NotFoundException($"Group {context.GroupId} was not found.");
            today = GroupTimeZone.Today(group.TimeZone, now);
        }

        var next = task.Complete(context.UserId, now, today, group?.TimeZone);
        if (next is not null)
        {
            tasks.Add(next);
        }

        await unitOfWork.SaveChangesAsync(cancellationToken);
        if (next is not null)
        {
            await reminders.ScheduleAsync([Reminder.ToSchedule(next)]);
        }

        // Completed again after a reopen: the next task is the one the first completion created, if it's still there.
        // Changing the series in between clears it (TaskItem.NextTaskId), so it's never one of an old series
        if (next is null && task.NextTaskId is { } existing)
        {
            next = await tasks.ReadAsync(context.GroupId, existing, cancellationToken);
        }

        IReadOnlyList<TaskItem> both = next is null ? [task] : [task, next];
        var built = await responses.BuildAsync(both, cancellationToken);
        return new CompleteTaskResponse(built[0], next is null ? null : built[1]);
    }
}

/// <summary>
/// <c>POST /api/groups/{groupId}/tasks/{taskId}/reopen</c>: undoes a completion (the next task it created stays).
/// 409 if it's already open.
/// </summary>
public sealed class ReopenTaskHandler(
    GroupContext context,
    IGroupRepository groups,
    ITaskRepository tasks,
    TaskResponseBuilder responses,
    IReminderScheduler reminders,
    IUnitOfWork unitOfWork,
    TimeProvider time)
{
    public async Task<TaskResponse> HandleAsync(Guid taskId, CancellationToken cancellationToken)
    {
        var task = await tasks.GetAsync(context.GroupId, taskId, cancellationToken)
            ?? throw GetTaskHandler.TaskNotFound(taskId);

        // The group only for the reminder, which is computed again: the zone may have changed while it was done.
        // Tracked, as when changing a task
        var group = task.ReminderMinutesBefore is null
            ? null
            : await groups.GetAsync(context.GroupId, cancellationToken)
                ?? throw new NotFoundException($"Group {context.GroupId} was not found.");

        task.Reopen(time.UtcNow(), group?.TimeZone);
        await unitOfWork.SaveChangesAsync(cancellationToken);
        await reminders.ScheduleAsync([Reminder.ToSchedule(task)]);

        return await responses.BuildAsync(task, cancellationToken);
    }
}

using Microsoft.Extensions.Logging;
using Peary.Application.Common;
using Peary.Application.Notifications;
using Peary.Domain.Tasks;

namespace Peary.Application.Tasks;

/// <summary>
/// The pushes about tasks (docs/api.md, "Push notifications"): who gets them, what they say and their data.
/// </summary>
/// <remarks>
/// Best effort and inline: the API scales to zero, so nothing is left running after the answer. It is called once the
/// change is saved, so nothing here may fail the request, and above all not with a <see cref="SaveConflictException"/>,
/// which would run the whole request again (<see cref="ConflictRetry"/>).
/// </remarks>
public sealed class TaskPushNotifier(
    IGroupRepository groups, IUserRepository users, UserPush push, ILogger<TaskPushNotifier> logger) : ITaskNotifier
{
    /// <summary>The most a push can delay the answer. A cold start still has to fetch FCM's access token.</summary>
    public TimeSpan Timeout { get; init; } = TimeSpan.FromSeconds(5);

    public async Task TaskAssignedAsync(TaskItem task, Guid assignedById, CancellationToken cancellationToken)
    {
        if (task.AssigneeId is not { } assigneeId || assigneeId == assignedById)
        {
            return;
        }

        // Not the request's token: the task is saved, so the assignee is told even if the caller stopped waiting
        using var timeout = new CancellationTokenSource(Timeout);
        try
        {
            // Read again: they may have left the group since the save
            var group = await groups.ReadAsync(task.GroupId, timeout.Token);
            if (group is null || !group.IsMember(assigneeId))
            {
                return;
            }

            var names = await users.GetNamesAsync([assignedById], timeout.Token);
            var assignedBy = names.GetValueOrDefault(assignedById);
            var message = new PushMessage(
                group.Name,
                $"{(string.IsNullOrWhiteSpace(assignedBy) ? "Alguien" : assignedBy)} te ha asignado: {task.Title}",
                new Dictionary<string, string>
                {
                    ["type"] = "taskAssigned",
                    ["groupId"] = task.GroupId.ToString(),
                    ["taskId"] = task.Id.ToString(),
                });

            await push.SendAsync(assigneeId, message, timeout.Token);
            timeout.Token.ThrowIfCancellationRequested();
        }
        catch (Exception exception)
        {
            // Only the type: a message could echo a push token, a title or a name
            logger.LogWarning(
                "The push for task {TaskId} of group {GroupId} failed: {ErrorType}.",
                task.Id, task.GroupId, exception.GetType().Name);
        }
    }
}

using Peary.Domain.Tasks;

namespace Peary.Application.Tasks;

/// <summary>
/// Tells people about tasks (docs/api.md, "Push notifications"): <see cref="TaskPushNotifier"/>, or
/// <see cref="NoTaskNotifications"/> when the host has no push service.
/// </summary>
public interface ITaskNotifier
{
    /// <summary>
    /// <paramref name="task"/> was just assigned (created assigned, or its assignee changed) to someone other than
    /// <paramref name="assignedById"/>. Called after the change is saved, so it must not throw.
    /// </summary>
    Task TaskAssignedAsync(TaskItem task, Guid assignedById, CancellationToken cancellationToken);
}

/// <summary>Sends nothing: Firebase isn't configured.</summary>
internal sealed class NoTaskNotifications : ITaskNotifier
{
    public Task TaskAssignedAsync(TaskItem task, Guid assignedById, CancellationToken cancellationToken) =>
        Task.CompletedTask;
}

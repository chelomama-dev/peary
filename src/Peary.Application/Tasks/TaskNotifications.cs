using Peary.Domain.Tasks;

namespace Peary.Application.Tasks;

/// <summary>
/// Tells people about tasks (docs/api.md, "Push notifications"). The seam for the push notifications item: until it
/// is built, <see cref="NoTaskNotifications"/> sends nothing.
/// </summary>
public interface ITaskNotifier
{
    /// <summary>
    /// <paramref name="task"/> was just assigned (created assigned, or its assignee changed) to someone other than
    /// <paramref name="assignedById"/>. Called after the change is saved.
    /// </summary>
    Task TaskAssignedAsync(TaskItem task, Guid assignedById, CancellationToken cancellationToken);
}

/// <summary>Sends nothing. TODO(push): replace with FCM in Infrastructure ("taskAssigned" in docs/api.md).</summary>
internal sealed class NoTaskNotifications : ITaskNotifier
{
    public Task TaskAssignedAsync(TaskItem task, Guid assignedById, CancellationToken cancellationToken) =>
        Task.CompletedTask;
}

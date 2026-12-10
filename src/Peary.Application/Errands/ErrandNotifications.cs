using Peary.Domain.Errands;

namespace Peary.Application.Errands;

/// <summary>
/// Tells people about errands (docs/api.md, "Push notifications"): <see cref="ErrandPushNotifier"/>, or
/// <see cref="NoErrandNotifications"/> when the host has no push service.
/// </summary>
public interface IErrandNotifier
{
    /// <summary>
    /// <paramref name="errand"/> was just assigned (created assigned, or its assignee changed) to someone other than
    /// <paramref name="assignedById"/>. Called after the change is saved, so it must not throw.
    /// </summary>
    Task ErrandAssignedAsync(Errand errand, Guid assignedById, CancellationToken cancellationToken);
}

/// <summary>Sends nothing: Firebase isn't configured.</summary>
internal sealed class NoErrandNotifications : IErrandNotifier
{
    public Task ErrandAssignedAsync(Errand errand, Guid assignedById, CancellationToken cancellationToken) =>
        Task.CompletedTask;
}

using Microsoft.Extensions.Logging;
using Peary.Application.Notifications;

namespace Peary.Application.Locations;

/// <summary>
/// The <c>locationRequest</c> push (docs/api.md, "Push notifications"): data only, high priority, nothing shown; the
/// phone answers in the background with <c>PUT /api/me/location</c>.
/// </summary>
/// <remarks>Best effort and inline, like <c>ErrandPushNotifier</c>: nothing here may fail the request.</remarks>
public sealed class LocationPushRequester(UserPush push, ILogger<LocationPushRequester> logger) : ILocationRequester
{
    public const string MessageType = "locationRequest";

    /// <summary>The most the pushes can delay the answer, all of them together.</summary>
    public TimeSpan Timeout { get; init; } = TimeSpan.FromSeconds(5);

    public static PushMessage Message { get; } =
        PushMessage.DataOnly(new Dictionary<string, string> { ["type"] = MessageType });

    public async Task RequestAsync(IReadOnlyCollection<Guid> userIds, CancellationToken cancellationToken)
    {
        // Not the request's token alone: the app doesn't wait for the pushes, but the request shouldn't hang on them
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeout.CancelAfter(Timeout);

        // One after the other: they share the request's database context, to forget dead phones
        foreach (var userId in userIds)
        {
            try
            {
                await push.SendAsync(userId, Message, timeout.Token);
            }
            catch (Exception exception)
            {
                // Only the type: a message could echo a push token
                logger.LogWarning(
                    "The location request to user {UserId} failed: {ErrorType}.", userId, exception.GetType().Name);
            }
        }
    }
}

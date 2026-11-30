namespace Peary.Application.Notifications;

/// <summary>A push as the app receives it: what it shows, and the data to open the right screen.</summary>
/// <param name="Title">In Spanish, like <paramref name="Body"/> (docs/api.md, "Push notifications").</param>
public sealed record PushMessage(string Title, string Body, IReadOnlyDictionary<string, string> Data);

/// <summary>The push service (FCM, in Infrastructure). Only knows tokens: who gets what is decided before.</summary>
public interface IPushSender
{
    /// <summary>
    /// Sends the message to every token. Returns the tokens that will never work again, so their devices can be
    /// forgotten. A token that failed for any other reason is not returned.
    /// </summary>
    Task<IReadOnlyCollection<string>> SendAsync(
        IReadOnlyList<string> pushTokens, PushMessage message, CancellationToken cancellationToken);
}

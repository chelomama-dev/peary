namespace Peary.Application.Notifications;

/// <summary>A push as the app receives it: what it shows, and the data to open the right screen.</summary>
/// <param name="Title">In Spanish, like <paramref name="Body"/> (docs/api.md, "Push notifications").</param>
public sealed record PushMessage(string Title, string Body, IReadOnlyDictionary<string, string> Data);

/// <summary>What became of a push to one phone.</summary>
public enum PushOutcome
{
    Accepted,

    /// <summary>Its token will never work again, so its device can be forgotten.</summary>
    Dead,

    /// <summary>Any other refusal, or it never left.</summary>
    Failed,

    /// <summary>It left, and the time ran out before the answer: the phone may have got it.</summary>
    Unanswered,
}

/// <summary>The push service (FCM, in Infrastructure). Only knows tokens: who gets what is decided before.</summary>
public interface IPushSender
{
    /// <summary>
    /// Sends the message to every token, and says what became of each one. Nothing about one of them stops the others,
    /// nor does the end of the time: the ones still on their way are <see cref="PushOutcome.Failed"/> or
    /// <see cref="PushOutcome.Unanswered"/>.
    /// </summary>
    Task<IReadOnlyDictionary<string, PushOutcome>> SendAsync(
        IReadOnlyList<string> pushTokens, PushMessage message, CancellationToken cancellationToken);
}

namespace Peary.Application.Notifications;

/// <summary>
/// A push as the app receives it: what it shows, and the data to open the right screen. A data-only one
/// (<see cref="DataOnly"/>) shows nothing and wakes the app in the background instead.
/// </summary>
/// <param name="Title">In Spanish, like <paramref name="Body"/> (docs/api.md, "Push notifications"). Null only in a
/// data-only message.</param>
public sealed record PushMessage(string? Title, string? Body, IReadOnlyDictionary<string, string> Data)
{
    /// <summary>A message with no notification: no title, no body, nothing shown (e.g. <c>locationRequest</c>).</summary>
    public static PushMessage DataOnly(IReadOnlyDictionary<string, string> data) => new(null, null, data);

    // A title with no body (or the other way round) would be a notification missing half its text
    public bool IsDataOnly { get; } = (Title is null) == (Body is null)
        ? Title is null
        : throw new ArgumentException("A push has both a title and a body, or neither (data-only).");
}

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

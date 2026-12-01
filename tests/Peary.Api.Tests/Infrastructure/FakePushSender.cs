using System.Collections.Concurrent;
using Peary.Application.Notifications;

namespace Peary.Api.Tests.Infrastructure;

/// <summary>
/// Stands in for FCM. Shared by every test, like the factory, so each one looks only for its own tokens.
/// </summary>
public sealed class FakePushSender : IPushSender
{
    private readonly ConcurrentQueue<(IReadOnlyList<string> Tokens, PushMessage Message)> _sent = new();

    /// <summary>
    /// What FCM does with a message to this token, instead of accepting it: throw, or return true to say the token
    /// is dead.
    /// </summary>
    public ConcurrentDictionary<string, Func<Task<bool>>> Behaviours { get; } = new();

    public async Task<IReadOnlyDictionary<string, PushOutcome>> SendAsync(
        IReadOnlyList<string> pushTokens, PushMessage message, CancellationToken cancellationToken)
    {
        _sent.Enqueue((pushTokens, message));
        var outcomes = pushTokens.ToDictionary(t => t, _ => PushOutcome.Accepted);
        foreach (var token in pushTokens)
        {
            if (Behaviours.TryGetValue(token, out var behaviour) && await behaviour())
            {
                outcomes[token] = PushOutcome.Dead;
            }
        }

        return outcomes;
    }

    /// <summary>The sends that included any of these tokens, in order.</summary>
    public IReadOnlyList<(IReadOnlyList<string> Tokens, PushMessage Message)> SentTo(params string[] tokens) =>
        [.. _sent.Where(s => s.Tokens.Intersect(tokens).Any())];
}

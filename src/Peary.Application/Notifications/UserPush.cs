using Microsoft.Extensions.Logging;
using Peary.Application.Common;

namespace Peary.Application.Notifications;

/// <summary>What became of a push to a user: of each of their phones. None: they have no phone.</summary>
public sealed record UserPushResult(IReadOnlyCollection<PushOutcome> Phones)
{
    /// <summary>Some phone got it, or may have: sending it again could repeat it.</summary>
    public bool MayHaveArrived => Phones.Any(p => p is PushOutcome.Accepted or PushOutcome.Unanswered);

    /// <summary>Some phone could still get it.</summary>
    public bool SomeFailed => Phones.Contains(PushOutcome.Failed);
}

/// <summary>
/// Sends a push to every phone of a user, and forgets the phones whose token the push service says is dead. What the
/// message says and whether this user should get it is the caller's business.
/// </summary>
public sealed class UserPush(IDeviceRepository devices, IPushSender sender, ILogger<UserPush> logger)
{
    /// <param name="cancellationToken">The caller's time budget: the send is abandoned when it runs out.</param>
    public async Task<UserPushResult> SendAsync(Guid userId, PushMessage message, CancellationToken cancellationToken)
    {
        var phones = await devices.ListForUserAsync(userId, cancellationToken);
        if (phones.Count == 0)
        {
            return new UserPushResult([]);
        }

        // Taken before sending: a phone may register a new token meanwhile, and only the one sent is dead
        var sent = phones.Select(d => (d.InstallationId, d.PushToken)).ToList();
        IReadOnlyDictionary<string, PushOutcome> outcomes;
        try
        {
            // WaitAsync too: the limit holds even if the sender doesn't watch the token
            outcomes = await sender
                .SendAsync([.. sent.Select(d => d.PushToken).Distinct()], message, cancellationToken)
                .WaitAsync(cancellationToken);
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
        {
            return new UserPushResult([.. sent.Select(_ => PushOutcome.Unanswered)]);
        }

        foreach (var (installationId, pushToken) in sent.Where(d => outcomes[d.PushToken] == PushOutcome.Dead))
        {
            await ForgetAsync(installationId, pushToken, cancellationToken);
        }

        return new UserPushResult([.. outcomes.Values]);
    }

    // No failure: it can't undo what the other phones got, and the token will be dead next time too
    private async Task ForgetAsync(Guid installationId, string pushToken, CancellationToken cancellationToken)
    {
        try
        {
            await devices.RemoveIfTokenIsAsync(installationId, pushToken, cancellationToken);
        }
        catch (Exception exception)
        {
            logger.LogWarning(
                "Forgetting the dead phone {InstallationId} failed: {ErrorType}.",
                installationId, exception.GetType().Name);
        }
    }
}

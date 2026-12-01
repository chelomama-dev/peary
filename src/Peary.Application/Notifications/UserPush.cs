using Peary.Application.Common;

namespace Peary.Application.Notifications;

/// <summary>
/// Sends a push to every phone of a user, and forgets the phones whose token the push service says is dead. What the
/// message says and whether this user should get it is the caller's business.
/// </summary>
public sealed class UserPush(IDeviceRepository devices, IPushSender sender)
{
    /// <returns>Whether there was a phone to send it to.</returns>
    /// <param name="cancellationToken">The caller's time budget: the send is abandoned when it runs out.</param>
    public async Task<bool> SendAsync(Guid userId, PushMessage message, CancellationToken cancellationToken)
    {
        var phones = await devices.ListForUserAsync(userId, cancellationToken);
        if (phones.Count == 0)
        {
            return false;
        }

        // Taken before sending: a phone may register a new token meanwhile, and only the one sent is dead
        var sent = phones.Select(d => (d.InstallationId, d.PushToken)).ToList();

        // WaitAsync too: the limit holds even if the sender doesn't watch the token
        var dead = await sender
            .SendAsync([.. sent.Select(d => d.PushToken).Distinct()], message, cancellationToken)
            .WaitAsync(cancellationToken);

        foreach (var (installationId, pushToken) in sent.Where(d => dead.Contains(d.PushToken)))
        {
            await devices.RemoveIfTokenIsAsync(installationId, pushToken, cancellationToken);
        }

        return true;
    }
}

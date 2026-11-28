using Peary.Application.Common;

namespace Peary.Application.Invitations;

/// <summary>
/// Deletes invitations that expired more than a day ago (GDPR: an expired invitation is an email address kept for
/// nothing). Run in the background, not by a request.
/// </summary>
/// <remarks>
/// Nobody sees an expired invitation (it's a <c>404</c> and is left out of every list), so the day of grace only
/// keeps the purge clear of requests that check expiry against a clock a few seconds off.
/// </remarks>
public sealed class PurgeExpiredInvitationsHandler(IInvitationRepository invitations)
{
    public static readonly TimeSpan GracePeriod = TimeSpan.FromDays(1);

    /// <returns>How many were deleted.</returns>
    public Task<int> HandleAsync(DateTime now, CancellationToken cancellationToken) =>
        invitations.DeleteExpiredBeforeAsync(now - GracePeriod, cancellationToken);
}

namespace Peary.Infrastructure.Notifications;

/// <summary>
/// Knows whether a message to FCM is on the wire, under the SDK's retries. When the time runs out the SDK only says it
/// was cancelled: while waiting for an answer, when the phone may get it, or between two refusals, when it can't.
/// </summary>
public sealed class FcmAttemptHandler(HttpMessageHandler inner) : DelegatingHandler(inner)
{
    private static readonly AsyncLocal<Attempt?> Current = new();

    /// <summary>Follows the message that the caller is about to send.</summary>
    internal static Attempt Begin() => Current.Value = new Attempt();

    protected override async Task<HttpResponseMessage> SendAsync(
        HttpRequestMessage request, CancellationToken cancellationToken)
    {
        var attempt = Current.Value;
        if (attempt is null)
        {
            return await base.SendAsync(request, cancellationToken);
        }

        attempt.Unanswered = true;
        try
        {
            var response = await base.SendAsync(request, cancellationToken);
            attempt.Unanswered = response.IsSuccessStatusCode;
            return response;
        }
        catch (Exception exception) when (exception is not OperationCanceledException)
        {
            attempt.Unanswered = false;
            throw;
        }
    }

    internal sealed class Attempt
    {
        public volatile bool Unanswered;
    }
}

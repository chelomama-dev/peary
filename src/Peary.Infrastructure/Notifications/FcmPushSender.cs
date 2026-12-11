using FirebaseAdmin.Messaging;
using Microsoft.Extensions.Logging;
using Peary.Application.Notifications;

namespace Peary.Infrastructure.Notifications;

/// <summary>
/// Pushes through Firebase Cloud Messaging, as a notification the phone shows by itself plus the data the app opens
/// the right screen with (docs/api.md, "Push notifications"). A data-only message (<see cref="PushMessage.IsDataOnly"/>)
/// has no notification at all, so Android shows nothing and hands it to the app in the background.
/// </summary>
/// <param name="messaging">Of a Firebase app whose HTTP goes through <see cref="FcmAttemptHandler"/>.</param>
public sealed class FcmPushSender(FirebaseMessaging messaging, ILogger<FcmPushSender> logger) : IPushSender
{
    /// <summary>The app creates this notification channel; Android shows the notification on it.</summary>
    public const string AndroidChannelId = "peary_default";

    /// <summary>How long FCM keeps a data-only message for a phone it can't reach.</summary>
    public static readonly TimeSpan DataOnlyTimeToLive = TimeSpan.FromMinutes(5);

    public async Task<IReadOnlyDictionary<string, PushOutcome>> SendAsync(
        IReadOnlyList<string> pushTokens, PushMessage message, CancellationToken cancellationToken)
    {
        // One by one, as the SDK's own multicast does: that one doesn't tell a phone that may have got it, when the
        // time runs out, from one that didn't
        var results = await Task.WhenAll(pushTokens.Select(t => SendAsync(t, message, cancellationToken)));

        var errors = results.Select(r => r.Error).OfType<string>().ToList();
        if (errors.Count > 0)
        {
            logger.LogWarning(
                "FCM did not accept {Failed} of {Total} messages: {Errors}.",
                errors.Count, pushTokens.Count, string.Join(", ", errors.Distinct()));
        }

        return pushTokens.Zip(results).ToDictionary(p => p.First, p => p.Second.Outcome);
    }

    /// <returns>The outcome, and an error to log: the codes only, as FCM's messages can echo what was sent.</returns>
    private async Task<(PushOutcome Outcome, string? Error)> SendAsync(
        string pushToken, PushMessage message, CancellationToken cancellationToken)
    {
        var attempt = FcmAttemptHandler.Begin();
        try
        {
            await messaging.SendAsync(ToFcm(pushToken, message), cancellationToken).WaitAsync(cancellationToken);
            return (PushOutcome.Accepted, null);
        }
        catch (OperationCanceledException)
        {
            return attempt.Unanswered
                ? (PushOutcome.Unanswered, nameof(PushOutcome.Unanswered))
                : (PushOutcome.Failed, "TimedOut");
        }
        // Only this one. A bad message gets InvalidArgument, and a credential of another project gets
        // SenderIdMismatch: our own mistake would forget every phone
        catch (FirebaseMessagingException exception)
            when (exception.MessagingErrorCode is MessagingErrorCode.Unregistered)
        {
            return (PushOutcome.Dead, null);
        }
        catch (FirebaseMessagingException exception)
        {
            return (
                PushOutcome.Failed, exception.MessagingErrorCode?.ToString() ?? exception.ErrorCode.ToString());
        }
        catch (Exception exception)
        {
            return (PushOutcome.Failed, exception.GetType().Name);
        }
    }

    private static Message ToFcm(string pushToken, PushMessage message) => new()
    {
        // The app registers Firebase Installation IDs (docs/api.md), not the deprecated registration tokens
        Fid = pushToken,
        Notification = message.IsDataOnly ? null : new Notification { Title = message.Title, Body = message.Body },
        Data = message.Data,
        Android = new AndroidConfig
        {
            // High priority for data-only too: it is what lets the app run in Doze (locationRequest, ADR 0011)
            Priority = Priority.High,
            // A wake-up is only worth anything now: one held for a phone that's off would arrive stale, and spend
            // its high-priority quota (FCM keeps messages 4 weeks by default)
            TimeToLive = message.IsDataOnly ? DataOnlyTimeToLive : null,
            Notification = message.IsDataOnly ? null : new AndroidNotification { ChannelId = AndroidChannelId },
        },
    };
}

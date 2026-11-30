using FirebaseAdmin.Messaging;
using Microsoft.Extensions.Logging;
using Peary.Application.Notifications;

namespace Peary.Infrastructure.Notifications;

/// <summary>
/// Pushes through Firebase Cloud Messaging, as a notification the phone shows by itself plus the data the app opens
/// the right screen with (docs/api.md, "Push notifications").
/// </summary>
public sealed class FcmPushSender(FirebaseMessaging messaging, ILogger<FcmPushSender> logger) : IPushSender
{
    /// <summary>The app creates this notification channel; Android shows the notification on it.</summary>
    public const string AndroidChannelId = "peary_default";

    /// <summary>The most FCM takes in one multicast.</summary>
    private const int MaxTokensPerCall = 500;

    public async Task<IReadOnlyCollection<string>> SendAsync(
        IReadOnlyList<string> pushTokens, PushMessage message, CancellationToken cancellationToken)
    {
        List<string> dead = [];
        List<string> errors = [];
        foreach (var tokens in pushTokens.Chunk(MaxTokensPerCall))
        {
            var batch = await messaging.SendEachForMulticastAsync(ToFcm(tokens, message), cancellationToken);

            // One response per token, in the order sent
            foreach (var (token, response) in tokens.Zip(batch.Responses))
            {
                if (response.IsSuccess)
                {
                    continue;
                }

                // Only this one. A bad message gets InvalidArgument, and a credential of another project gets
                // SenderIdMismatch: our own mistake would forget every phone
                if (response.Exception?.MessagingErrorCode is MessagingErrorCode.Unregistered)
                {
                    dead.Add(token);
                }
                else
                {
                    // The codes only: FCM's messages can echo what was sent
                    errors.Add(response.Exception?.MessagingErrorCode?.ToString()
                        ?? response.Exception?.ErrorCode.ToString()
                        ?? "Unknown");
                }
            }
        }

        if (errors.Count > 0)
        {
            logger.LogWarning(
                "FCM did not accept {Failed} of {Total} messages: {Errors}.",
                errors.Count, pushTokens.Count, string.Join(", ", errors.Distinct()));
        }

        return dead;
    }

    private static MulticastMessage ToFcm(IReadOnlyList<string> tokens, PushMessage message) => new()
    {
        // The app registers Firebase Installation IDs (docs/api.md), not the deprecated registration tokens
        Fids = tokens,
        Notification = new Notification { Title = message.Title, Body = message.Body },
        Data = message.Data,
        Android = new AndroidConfig
        {
            Priority = Priority.High,
            Notification = new AndroidNotification { ChannelId = AndroidChannelId },
        },
    };
}

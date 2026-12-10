using Microsoft.Extensions.Logging;
using Peary.Application.Common;
using Peary.Application.Notifications;
using Peary.Domain.Errands;
using Peary.Domain.Groups;

namespace Peary.Application.Reminders;

/// <summary>What became of a reminder's message. Whatever it was, the message is done with.</summary>
public enum ReminderOutcome
{
    /// <summary>Some phone got it, or may have.</summary>
    Sent,

    /// <summary>More than <see cref="SendReminderHandler.MaxDelay"/> late.</summary>
    Late,

    /// <summary>The errand or the group isn't there, or the errand isn't of that group.</summary>
    Gone,

    /// <summary>The reminder was moved or removed, or the errand is done.</summary>
    Stale,

    /// <summary>The message came again.</summary>
    AlreadySent,

    /// <summary>No member to tell, or none of them has a phone that works.</summary>
    NoRecipients,

    /// <summary>Firebase isn't configured.</summary>
    PushIsOff,
}

/// <summary>Nobody got it and at least one recipient failed: worth delivering the message again.</summary>
/// <remarks>Without the inner exception: its message isn't ours.</remarks>
public sealed class ReminderNotSentException() : Exception("No recipient could be sent the reminder.");

/// <summary>
/// Sends a reminder whose instant arrived (ADR 0005), after checking against the database that it's still true: the
/// message is only an alarm. Run by the worker, not by a request.
/// </summary>
/// <param name="push">Null when the host has no push service.</param>
public sealed class SendReminderHandler(
    IGroupRepository groups,
    IErrandRepository errands,
    IReminderRepository reminders,
    TimeProvider time,
    ILogger<SendReminderHandler> logger,
    UserPush? push = null)
{
    /// <summary>A later one isn't sent: a reminder for something long gone is noise.</summary>
    public static readonly TimeSpan MaxDelay = TimeSpan.FromHours(1);

    /// <summary>The most one recipient can hold up the others.</summary>
    public TimeSpan RecipientTimeout { get; init; } = TimeSpan.FromSeconds(15);

    /// <summary>The most one message takes, all its recipients together. Shorter than the worker keeps its lock.</summary>
    public TimeSpan MessageTimeout { get; init; } = TimeSpan.FromMinutes(3);

    /// <summary>The most that marking it takes, once sent and whatever the rest took.</summary>
    public TimeSpan MarkTimeout { get; init; } = TimeSpan.FromSeconds(10);

    /// <exception cref="ReminderNotSentException">It must be tried again.</exception>
    public async Task<ReminderOutcome> HandleAsync(Reminder reminder, CancellationToken stoppingToken)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(stoppingToken);
        timeout.CancelAfter(MessageTimeout);
        var cancellationToken = timeout.Token;

        var now = time.UtcNow();
        if (now - reminder.At > MaxDelay)
        {
            return ReminderOutcome.Late;
        }

        // Group-scoped (ADR 0002): an errand of another group isn't found
        var errand = await errands.ReadAsync(reminder.GroupId, reminder.ErrandId, cancellationToken);
        var group = errand is null ? null : await groups.ReadAsync(reminder.GroupId, cancellationToken);
        if (errand is null || group is null)
        {
            return ReminderOutcome.Gone;
        }

        // A done errand has no instant
        if (errand.IsDone || errand.ReminderAt != reminder.At)
        {
            return ReminderOutcome.Stale;
        }

        if (errand.ReminderSentFor == reminder.At)
        {
            return ReminderOutcome.AlreadySent;
        }

        if (push is null)
        {
            return ReminderOutcome.PushIsOff;
        }

        var message = new PushMessage(
            group.Name,
            ReminderText.Body(errand.Title, errand.Date, errand.StartTime, group.TimeZone, now),
            new Dictionary<string, string>
            {
                ["type"] = "errandReminder",
                ["groupId"] = reminder.GroupId.ToString(),
                ["errandId"] = reminder.ErrandId.ToString(),
            });

        var (sent, failed) = (false, false);
        foreach (var userId in Recipients(errand, group))
        {
            if (cancellationToken.IsCancellationRequested)
            {
                failed = true;
                break;
            }

            var result = await SendAsync(push, userId, message, reminder, cancellationToken);
            sent |= result.MayHaveArrived;
            failed |= result.SomeFailed;
        }

        if (!sent)
        {
            return failed ? throw new ReminderNotSentException() : ReminderOutcome.NoRecipients;
        }

        // Someone got it, or may have, even if the host is stopping or the time ran out: trying again for the ones who
        // failed would send it to everyone again
        await MarkSentAsync(reminder);
        return ReminderOutcome.Sent;
    }

    // Members of now. If it was for someone, and they left, it's for nobody: not for everyone
    private static IEnumerable<Guid> Recipients(Errand errand, Group group) =>
        errand.AssigneeId is { } assigneeId
            ? group.IsMember(assigneeId) ? [assigneeId] : []
            : group.Members.Select(m => m.UserId);

    private async Task<UserPushResult> SendAsync(
        UserPush push, Guid userId, PushMessage message, Reminder reminder, CancellationToken cancellationToken)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeout.CancelAfter(RecipientTimeout);
        try
        {
            return await push.SendAsync(userId, message, timeout.Token);
        }
        catch (Exception exception)
        {
            // Only the type: a message could echo a push token, a title or a name
            logger.LogWarning(
                "Sending the reminder of errand {ErrandId} of group {GroupId} to user {UserId} failed: {ErrorType}.",
                reminder.ErrandId, reminder.GroupId, userId, exception.GetType().Name);
            return new UserPushResult([PushOutcome.Failed]);
        }
    }

    // Not the message's time, nor the host's, and no failure: the push is sent, so delivering the message again would send it again
    private async Task MarkSentAsync(Reminder reminder)
    {
        try
        {
            using var timeout = new CancellationTokenSource(MarkTimeout);
            await reminders.MarkSentAsync(reminder, timeout.Token).WaitAsync(timeout.Token);
        }
        catch (Exception exception)
        {
            logger.LogWarning(
                "Marking the reminder of errand {ErrandId} of group {GroupId} as sent failed: {ErrorType}.",
                reminder.ErrandId, reminder.GroupId, exception.GetType().Name);
        }
    }
}

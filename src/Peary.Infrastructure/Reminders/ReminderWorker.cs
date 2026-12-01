using Azure.Messaging.ServiceBus;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Peary.Application.Reminders;

namespace Peary.Infrastructure.Reminders;

/// <summary>
/// Takes the reminders that are due from the queue, one at a time, and has <see cref="SendReminderHandler"/> send
/// them. A message is completed once it is done with, so one that was being handled when the API died comes again.
/// </summary>
/// <remarks>Only ids and error types are logged: never what a message says, nor an error's own message.</remarks>
public sealed partial class ReminderWorker(
    ServiceBusClient client, IServiceScopeFactory scopes, TimeProvider time, ILogger<ReminderWorker> logger)
    : BackgroundService
{
    public const string MalformedReason = "Malformed";

    /// <summary>
    /// Before a message that failed goes back to the queue, which delivers it again at once: 10 times in a row would
    /// be over before whatever failed recovers. Shorter than the lock, which is also renewed meanwhile.
    /// </summary>
    public TimeSpan RetryDelay { get; init; } = TimeSpan.FromSeconds(10);

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        await using var processor = client.CreateProcessor(
            ServiceBusReminderQueue.QueueName,
            new ServiceBusProcessorOptions
            {
                ReceiveMode = ServiceBusReceiveMode.PeekLock,
                AutoCompleteMessages = false,
                MaxConcurrentCalls = 1,
                // More than a message takes (SendReminderHandler) and waits to be retried
                MaxAutoLockRenewalDuration = TimeSpan.FromMinutes(5),
            });
        processor.ProcessMessageAsync += HandleAsync;
        processor.ProcessErrorAsync += args =>
        {
            // It keeps trying by itself
            LogQueueError(args.ErrorSource, args.Exception.GetType().Name);
            return Task.CompletedTask;
        };

        await processor.StartProcessingAsync(stoppingToken);
        try
        {
            await Task.Delay(Timeout.Infinite, stoppingToken);
        }
        catch (OperationCanceledException)
        {
            // Waits for the message being handled
            await processor.StopProcessingAsync(CancellationToken.None);
        }
    }

    /// <summary>One message. Never throws because of it.</summary>
    public async Task HandleAsync(ProcessMessageEventArgs args)
    {
        Reminder? reminder;
        try
        {
            reminder = ReminderMessage.TryParse(args.Message.Body);
        }
        catch (NotSupportedException)
        {
            // Its body isn't bytes
            reminder = null;
        }

        if (reminder is null)
        {
            LogMalformed(args.Message.SequenceNumber);
            await args.DeadLetterMessageAsync(
                args.Message, MalformedReason, cancellationToken: CancellationToken.None);
            return;
        }

        ReminderOutcome outcome;
        try
        {
            await using var scope = scopes.CreateAsyncScope();
            outcome = await scope.ServiceProvider.GetRequiredService<SendReminderHandler>()
                .HandleAsync(reminder, args.CancellationToken);
        }
        catch (Exception exception)
        {
            LogFailed(
                reminder.Kind, reminder.ItemId, reminder.GroupId, exception.GetType().Name, args.Message.DeliveryCount);
            await WaitToRetryAsync(args.CancellationToken);
            await args.AbandonMessageAsync(args.Message, cancellationToken: CancellationToken.None);
            return;
        }

        LogHandled(reminder.Kind, reminder.ItemId, reminder.GroupId, outcome);
        await args.CompleteMessageAsync(args.Message, CancellationToken.None);
    }

    private async Task WaitToRetryAsync(CancellationToken stoppingToken)
    {
        try
        {
            await Task.Delay(RetryDelay, time, stoppingToken);
        }
        catch (OperationCanceledException)
        {
            // Another replica, or this one's next life, takes it now
        }
    }

    [LoggerMessage(LogLevel.Information, "The reminder of {Kind} {ItemId} of group {GroupId}: {Outcome}.")]
    private partial void LogHandled(ReminderKind kind, Guid itemId, Guid groupId, ReminderOutcome outcome);

    [LoggerMessage(
        LogLevel.Warning,
        "The reminder of {Kind} {ItemId} of group {GroupId} failed: {ErrorType} (delivery {DeliveryCount}).")]
    private partial void LogFailed(
        ReminderKind kind, Guid itemId, Guid groupId, string errorType, int deliveryCount);

    [LoggerMessage(LogLevel.Error, "Message {SequenceNumber} isn't a reminder: moved to the dead-letter queue.")]
    private partial void LogMalformed(long sequenceNumber);

    [LoggerMessage(LogLevel.Warning, "The queue of reminders failed ({Source}): {ErrorType}.")]
    private partial void LogQueueError(ServiceBusErrorSource source, string errorType);
}

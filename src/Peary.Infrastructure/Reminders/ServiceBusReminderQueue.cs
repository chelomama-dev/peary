using Azure.Messaging.ServiceBus;
using Peary.Application.Reminders;

namespace Peary.Infrastructure.Reminders;

/// <summary>The Service Bus queue of reminders: each one is a message scheduled for its instant (ADR 0005).</summary>
public sealed class ServiceBusReminderQueue(ServiceBusClient client) : IReminderQueue, IAsyncDisposable
{
    public const string QueueName = "reminders";

    // Opens its link on the first message and keeps it
    private readonly ServiceBusSender _sender = client.CreateSender(QueueName);

    public Task ScheduleAsync(Reminder reminder, CancellationToken cancellationToken) =>
        _sender.ScheduleMessageAsync(
            new ServiceBusMessage(ReminderMessage.Serialize(reminder)) { ContentType = "application/json" },
            new DateTimeOffset(reminder.At),
            cancellationToken);

    public ValueTask DisposeAsync() => _sender.DisposeAsync();
}

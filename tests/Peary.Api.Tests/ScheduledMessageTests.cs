using Azure.Messaging.ServiceBus;
using Peary.Api.Tests.Infrastructure;

namespace Peary.Api.Tests;

/// <summary>
/// What ADR 0005 rests on, and the emulator's documentation doesn't say: a message scheduled ahead is not delivered
/// until its time, and then it is.
/// </summary>
[Collection(ServiceBusCollection.Name)]
public class ScheduledMessageTests(ServiceBusEmulator emulator)
{
    [Fact]
    public async Task TheEmulator_DeliversAScheduledMessage_AtItsTimeAndNotBefore()
    {
        await using var client = new ServiceBusClient(emulator.ConnectionString);
        await using var sender = client.CreateSender(ServiceBusEmulator.QueueName);
        await using var receiver = client.CreateReceiver(ServiceBusEmulator.QueueName);
        var dueAt = DateTimeOffset.UtcNow.AddSeconds(8);

        await sender.ScheduleMessageAsync(new ServiceBusMessage("alarm"), dueAt);

        var early = await receiver.ReceiveMessageAsync(TimeSpan.FromSeconds(3));
        Assert.Null(early);
        var message = await receiver.ReceiveMessageAsync(TimeSpan.FromSeconds(40));
        Assert.NotNull(message);
        Assert.Equal("alarm", message.Body.ToString());
        // A little slack: the container's clock
        Assert.True(DateTimeOffset.UtcNow >= dueAt.AddSeconds(-1), "It came before its time.");
        await receiver.CompleteMessageAsync(message);
    }
}

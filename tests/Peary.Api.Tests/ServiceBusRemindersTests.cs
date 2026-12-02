using System.Net.Http.Json;
using Azure.Messaging.ServiceBus;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Peary.Api.Tests.Infrastructure;
using Peary.Application.Groups;
using Peary.Application.Reminders;
using Peary.Infrastructure.Reminders;

namespace Peary.Api.Tests;

/// <summary>The only tests with the Service Bus emulator: what it does, and a reminder end to end.</summary>
[Collection(ApiCollection.Name)]
public class ServiceBusRemindersTests(PearyApiFactory factory, ServiceBusEmulator emulator)
    : IClassFixture<ServiceBusEmulator>
{
    private static readonly TimeSpan Patience = TimeSpan.FromSeconds(60);

    // What ADR 0005 rests on, and the emulator's documentation doesn't say. Through the class the API uses
    [Fact]
    public async Task TheQueue_DeliversAReminder_AtItsTimeAndNotBefore()
    {
        await using var client = new ServiceBusClient(emulator.ConnectionString);
        await using var receiver = client.CreateReceiver(ServiceBusReminderQueue.QueueName);
        var reminder = new Reminder(
            ReminderKind.Event, Guid.NewGuid(), Guid.NewGuid(), DateTime.UtcNow.AddSeconds(8));

        await new ServiceBusReminderQueue(client).ScheduleAsync(reminder, default);

        Assert.Null(await receiver.ReceiveMessageAsync(TimeSpan.FromSeconds(3)));
        var message = await receiver.ReceiveMessageAsync(Patience);
        Assert.NotNull(message);
        Assert.Equal(reminder, ReminderMessage.TryParse(message.Body));
        // A little slack: the container's clock
        Assert.True(DateTime.UtcNow >= reminder.At.AddSeconds(-1), "It came before its time.");
        await receiver.CompleteMessageAsync(message);
    }

    [Fact]
    public async Task AReminder_IsScheduledByTheApi_DeliveredAndPushed_Once()
    {
        await using var api = NewApi();
        var ana = NewUser(api);
        var group = await ana.CreateGroupAsync();
        var token = $"token-{Guid.NewGuid():N}";
        var registered = await ana.Client.PutAsJsonAsync(
            $"/api/me/devices/{Guid.NewGuid()}", new { platform = "android", pushToken = token });
        registered.EnsureSuccessStatusCode();

        // Through the request: the real queue took it
        var task = await ana.CreateTaskAsync(
            group, new { title = "Dentista", dueDate = "2090-06-01", dueTime = "17:30", reminderMinutesBefore = 60 });
        var saved = await TaskAsync(task.TaskId);
        Assert.NotNull(saved.ReminderAt);
        Assert.Equal(saved.ReminderAt, saved.ReminderScheduledFor);

        // Nobody waits until 2090, nor for the next whole minute
        var soon = DateTime.UtcNow.AddSeconds(5);
        await SetInstantAsync(task.TaskId, soon);
        var queue = api.Services.GetRequiredService<IReminderQueue>();
        var reminder = new Reminder(ReminderKind.Task, group.GroupId, task.TaskId, soon);
        await queue.ScheduleAsync(reminder, default);
        await queue.ScheduleAsync(reminder, default);

        await factory.EventuallyAsync(
            db => db.Tasks.AnyAsync(t => t.Id == task.TaskId && t.ReminderSentFor == soon),
            "the reminder is sent and marked", Patience);
        await AssertNothingLeftAsync();

        var sent = Assert.Single(factory.Push.SentTo(token));
        Assert.Equal(("Casa", "Dentista, el 01/06 a las 17:30"), (sent.Message.Title, sent.Message.Body));
        Assert.Equal(("taskReminder", task.TaskId.ToString()), (sent.Message.Data["type"], sent.Message.Data["taskId"]));
    }

    [Fact]
    public async Task AMalformedMessage_IsDeadLettered_AndTheNextOneIsHandled()
    {
        await using var api = NewApi();
        api.CreateClient().Dispose();
        await using var client = new ServiceBusClient(emulator.ConnectionString);
        await using var sender = client.CreateSender(ServiceBusReminderQueue.QueueName);

        await sender.SendMessageAsync(new ServiceBusMessage("not a reminder"));
        await sender.SendMessageAsync(
            new ServiceBusMessage(ReminderMessage.Serialize(
                new Reminder(ReminderKind.Task, Guid.NewGuid(), Guid.NewGuid(), DateTime.UtcNow))));

        await using var deadLetters = client.CreateReceiver(
            ServiceBusReminderQueue.QueueName,
            new ServiceBusReceiverOptions
            {
                SubQueue = SubQueue.DeadLetter,
                // Now and then the emulator refuses to complete one, with its lock just taken (MessageLockLost)
                ReceiveMode = ServiceBusReceiveMode.ReceiveAndDelete,
            });
        var dead = await ReceiveWithinPatienceAsync(deadLetters);
        Assert.Equal(("not a reminder", "Malformed"), (dead.Body.ToString(), dead.DeadLetterReason));
        await AssertNothingLeftAsync();
    }

    /// <summary>
    /// The next message, asking again until <see cref="Patience"/> runs out. The emulator (2.0.1) can answer its very
    /// first dead-letter receive empty at once, whatever the wait asked for, while that message is still being
    /// dead-lettered.
    /// </summary>
    private static async Task<ServiceBusReceivedMessage> ReceiveWithinPatienceAsync(ServiceBusReceiver receiver)
    {
        var deadline = DateTime.UtcNow + Patience;
        while (true)
        {
            if (await receiver.ReceiveMessageAsync(TimeSpan.FromSeconds(5)) is { } message)
            {
                return message;
            }

            Assert.True(DateTime.UtcNow < deadline, "No message came.");
            await Task.Delay(200);
        }
    }

    /// <summary>The API with the emulator's queue, its worker included.</summary>
    private WebApplicationFactory<Program> NewApi() => factory.WithWebHostBuilder(builder =>
        builder.UseSetting("ConnectionStrings:reminders", emulator.ConnectionString));

    private static TestUser NewUser(WebApplicationFactory<Program> api)
    {
        var id = Guid.NewGuid();
        var client = api.CreateClient();
        client.DefaultRequestHeaders.Authorization = new(
            "Bearer", TestTokens.Create(PearyApiFactory.ValidToken() with { ObjectId = id }));
        return new TestUser(id, "Ana", $"user-{id:N}@example.com", client);
    }

    /// <summary>The worker completed, or dead-lettered, everything that was due.</summary>
    private async Task AssertNothingLeftAsync()
    {
        await using var client = new ServiceBusClient(emulator.ConnectionString);
        await using var receiver = client.CreateReceiver(ServiceBusReminderQueue.QueueName);
        var deadline = DateTime.UtcNow + Patience;
        // Peeking also sees the ones still scheduled (State)
        while ((await receiver.PeekMessagesAsync(100, fromSequenceNumber: 0))
            .Any(m => m.State == ServiceBusMessageState.Active))
        {
            Assert.True(DateTime.UtcNow < deadline, "The worker left messages in the queue.");
            await Task.Delay(200);
        }
    }

    private Task<Domain.Tasks.TaskItem> TaskAsync(Guid id) =>
        factory.WithDbAsync(db => db.Tasks.SingleAsync(t => t.Id == id));

    private Task SetInstantAsync(Guid taskId, DateTime at) => factory.WithDbAsync(db => db.Tasks
        .Where(t => t.Id == taskId)
        .ExecuteUpdateAsync(s => s.SetProperty(t => t.ReminderAt, at)));
}

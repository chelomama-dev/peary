using System.Net.Http.Json;
using Azure.Messaging.ServiceBus;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using Peary.Api.Tests.Infrastructure;
using Peary.Application.Reminders;
using Peary.Infrastructure.Reminders;

namespace Peary.Api.Tests;

/// <summary>What the worker does with each message, without a queue: the rules themselves are in SendReminderTests.</summary>
[Collection(ApiCollection.Name)]
public class ReminderWorkerTests(PearyApiFactory factory)
{
    private readonly FakeReceiver _receiver = new();
    private readonly ListLogger _logger = new();

    [Fact]
    public async Task AReminderThatIsDue_IsPushed_Marked_AndThenCompleted()
    {
        var (token, reminder) = await NewDueReminderAsync();
        DateTime? markedBefore = null;
        _receiver.OnCompleting = async () => markedBefore = await SentForAsync(reminder);

        await DeliverAsync(ReminderMessage.Serialize(reminder));

        Assert.Equal(["complete"], _receiver.Settled);
        Assert.Equal(reminder.At, markedBefore);
        Assert.Single(factory.Push.SentTo(token));
    }

    [Fact]
    public async Task ARedelivery_OrAStaleOne_IsCompletedWithoutSending()
    {
        var (token, reminder) = await NewDueReminderAsync();

        await DeliverAsync(ReminderMessage.Serialize(reminder));
        await DeliverAsync(ReminderMessage.Serialize(reminder));
        await DeliverAsync(ReminderMessage.Serialize(reminder with { At = reminder.At.AddMinutes(-5) }));
        await DeliverAsync(ReminderMessage.Serialize(reminder with { GroupId = Guid.NewGuid() }));

        Assert.Equal(["complete", "complete", "complete", "complete"], _receiver.Settled);
        Assert.Single(factory.Push.SentTo(token));
    }

    [Fact]
    public async Task AMalformedMessage_IsDeadLettered_WithoutLoggingIt()
    {
        await DeliverAsync(BinaryData.FromString("Dentista de Pablo"));

        Assert.Equal(["dead-letter Malformed "], _receiver.Settled);
        Assert.NotEmpty(_logger.Lines);
        Assert.All(_logger.Lines, line => Assert.DoesNotContain("Dentista", line));
    }

    [Fact]
    public async Task AFailure_AbandonsTheMessage_AndTheNextDeliverySendsIt()
    {
        var (token, reminder) = await NewDueReminderAsync();
        factory.Push.Behaviours[token] = () => throw new HttpRequestException($"{token} Dentista");

        await DeliverAsync(ReminderMessage.Serialize(reminder));
        Assert.Equal(["abandon"], _receiver.Settled);
        Assert.Null(await SentForAsync(reminder));
        Assert.All(_logger.Lines, line => Assert.DoesNotContain(token, line));

        factory.Push.Behaviours.TryRemove(token, out _);
        await DeliverAsync(ReminderMessage.Serialize(reminder));
        Assert.Equal(["abandon", "complete"], _receiver.Settled);
        Assert.Equal(reminder.At, await SentForAsync(reminder));
    }

    private async Task DeliverAsync(BinaryData body)
    {
        await using var client = new ServiceBusClient(
            "Endpoint=sb://localhost;SharedAccessKeyName=none;SharedAccessKey=none;UseDevelopmentEmulator=true;");
        using var worker = new ReminderWorker(
            client, factory.Services.GetRequiredService<IServiceScopeFactory>(), TimeProvider.System, _logger)
        {
            RetryDelay = TimeSpan.Zero,
        };
        await worker.HandleAsync(new ProcessMessageEventArgs(
            ServiceBusModelFactory.ServiceBusReceivedMessage(body), _receiver, CancellationToken.None));
    }

    /// <summary>A task of a new group, with a phone, whose reminder was due a moment ago.</summary>
    private async Task<(string Token, Reminder Reminder)> NewDueReminderAsync()
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();
        var token = $"token-{Guid.NewGuid():N}";
        (await ana.Client.PutAsJsonAsync(
            $"/api/me/devices/{Guid.NewGuid()}", new { platform = "android", pushToken = token }))
            .EnsureSuccessStatusCode();
        var task = await ana.CreateTaskAsync(
            group, new { title = "Dentista", dueDate = "2090-06-01", dueTime = "17:30", reminderMinutesBefore = 60 });
        var at = DateTime.UtcNow.AddSeconds(-20);
        await factory.WithDbAsync(db => db.Tasks.Where(t => t.Id == task.TaskId)
            .ExecuteUpdateAsync(s => s.SetProperty(t => t.ReminderAt, at)));
        return (token, new Reminder(ReminderKind.Task, group.GroupId, task.TaskId, at));
    }

    private Task<DateTime?> SentForAsync(Reminder reminder) => factory.WithDbAsync(db =>
        db.Tasks.Where(t => t.Id == reminder.ItemId).Select(t => t.ReminderSentFor).SingleAsync());

    private sealed class FakeReceiver : ServiceBusReceiver
    {
        public List<string> Settled { get; } = [];

        public Func<Task> OnCompleting { get; set; } = () => Task.CompletedTask;

        public override async Task CompleteMessageAsync(
            ServiceBusReceivedMessage message, CancellationToken cancellationToken = default)
        {
            await OnCompleting();
            Settled.Add("complete");
        }

        public override Task AbandonMessageAsync(
            ServiceBusReceivedMessage message,
            IDictionary<string, object>? propertiesToModify = null,
            CancellationToken cancellationToken = default)
        {
            Settled.Add("abandon");
            return Task.CompletedTask;
        }

        public override Task DeadLetterMessageAsync(
            ServiceBusReceivedMessage message,
            string deadLetterReason,
            string? deadLetterErrorDescription = null,
            CancellationToken cancellationToken = default)
        {
            Settled.Add($"dead-letter {deadLetterReason} {deadLetterErrorDescription}");
            return Task.CompletedTask;
        }
    }

    private sealed class ListLogger : ILogger<ReminderWorker>
    {
        public List<string> Lines { get; } = [];

        public IDisposable? BeginScope<TState>(TState state)
            where TState : notnull => null;

        public bool IsEnabled(LogLevel logLevel) => true;

        public void Log<TState>(
            LogLevel logLevel, EventId eventId, TState state, Exception? exception,
            Func<TState, Exception?, string> formatter) => Lines.Add(formatter(state, exception) + exception);
    }
}

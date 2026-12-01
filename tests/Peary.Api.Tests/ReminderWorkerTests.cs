using System.Net.Http.Json;
using Azure.Core.Amqp;
using Azure.Messaging.ServiceBus;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Time.Testing;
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

    // A body that isn't bytes, such as a text written with another client
    [Fact]
    public async Task AMessageWhoseBodyIsNotData_IsDeadLetteredToo()
    {
        var message = ServiceBusReceivedMessage.FromAmqpMessage(
            new AmqpAnnotatedMessage(AmqpMessageBody.FromValue("Dentista de Pablo")),
            BinaryData.FromBytes(Guid.NewGuid().ToByteArray()));

        await NewWorker().HandleAsync(new ProcessMessageEventArgs(message, _receiver, CancellationToken.None));

        Assert.Equal(["dead-letter Malformed "], _receiver.Settled);
        Assert.All(_logger.Lines, line => Assert.DoesNotContain("Dentista", line));
    }

    [Fact]
    public async Task AnUnexpectedError_IsLoggedByItsTypeOnly()
    {
        var services = new ServiceCollection()
            .AddScoped<SendReminderHandler>(_ => throw new InvalidOperationException("Dentista"))
            .BuildServiceProvider();
        using var worker = NewWorker(scopes: services.GetRequiredService<IServiceScopeFactory>());

        await worker.HandleAsync(ArgsFor(ReminderMessage.Serialize(SomeReminder())));

        Assert.Equal(["abandon"], _receiver.Settled);
        var line = Assert.Single(_logger.Lines);
        Assert.Contains(nameof(InvalidOperationException), line);
        Assert.DoesNotContain("Dentista", line);
    }

    [Fact]
    public async Task AFailure_WaitsTenSeconds_BeforeTheQueueDeliversItAgain()
    {
        var (token, reminder) = await NewDueReminderAsync();
        factory.Push.Behaviours[token] = () => throw new HttpRequestException();
        var time = new FakeTimeProvider();
        using var worker = new ReminderWorker(new FakeClient(), Scopes, time, _logger);

        var handling = worker.HandleAsync(ArgsFor(ReminderMessage.Serialize(reminder)));
        await UntilAsync(() => _logger.Lines.Count > 0);
        await Task.Delay(100);
        time.Advance(TimeSpan.FromSeconds(9));
        await Task.Delay(100);
        Assert.Empty(_receiver.Settled);

        time.Advance(TimeSpan.FromSeconds(1));
        await handling.WaitAsync(TimeSpan.FromSeconds(10));
        Assert.Equal(["abandon"], _receiver.Settled);
    }

    // With the host's token neither would reach the queue: it would come again after its lock, sent or not
    [Fact]
    public async Task AHostThatStops_SendsNothingNew_AndGivesTheMessageBackAtOnce()
    {
        var (token, reminder) = await NewDueReminderAsync();
        using var worker = new ReminderWorker(new FakeClient(), Scopes, new FakeTimeProvider(), _logger);

        await worker.HandleAsync(ArgsFor(ReminderMessage.Serialize(reminder), new CancellationToken(canceled: true)))
            .WaitAsync(TimeSpan.FromSeconds(10));

        Assert.Equal(["abandon"], _receiver.Settled);
        Assert.False(_receiver.SettledWith.IsCancellationRequested);
        Assert.Empty(factory.Push.SentTo(token));
    }

    [Fact]
    public async Task AHostThatStopsWhileSending_StillMarksAndCompletes()
    {
        var (token, reminder) = await NewDueReminderAsync();
        using var stopping = new CancellationTokenSource();
        factory.Push.Behaviours[token] = () =>
        {
            stopping.Cancel();
            return Task.FromResult(false);
        };

        await NewWorker().HandleAsync(ArgsFor(ReminderMessage.Serialize(reminder), stopping.Token));

        Assert.Equal(["complete"], _receiver.Settled);
        Assert.False(_receiver.SettledWith.IsCancellationRequested);
        Assert.Equal(reminder.At, await SentForAsync(reminder));
    }

    [Fact]
    public async Task TheProcessor_LocksOneMessageAtATime_ForLongerThanItTakes()
    {
        var client = new FakeClient();
        using var worker = new ReminderWorker(client, Scopes, TimeProvider.System, _logger);

        await worker.StartAsync(default);
        await UntilAsync(() => client.Processor.Calls.Count > 0);

        var options = client.Options!;
        Assert.Equal(ServiceBusReceiveMode.PeekLock, options.ReceiveMode);
        Assert.False(options.AutoCompleteMessages);
        Assert.Equal(1, options.MaxConcurrentCalls);
        await using var scope = factory.Services.CreateAsyncScope();
        var handler = scope.ServiceProvider.GetRequiredService<SendReminderHandler>();
        Assert.Equal(TimeSpan.FromMinutes(5), options.MaxAutoLockRenewalDuration);
        Assert.True(
            handler.MessageTimeout + handler.MarkTimeout + worker.RetryDelay + TimeSpan.FromMinutes(1)
                < options.MaxAutoLockRenewalDuration);

        await worker.StopAsync(default);
        Assert.Equal(["start", "stop", "close"], client.Processor.Calls);
        // Stopping waits for the message being handled
        Assert.False(client.Processor.StoppedWith.CanBeCanceled);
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

    private IServiceScopeFactory Scopes => factory.Services.GetRequiredService<IServiceScopeFactory>();

    private ReminderWorker NewWorker(IServiceScopeFactory? scopes = null) =>
        new(new FakeClient(), scopes ?? Scopes, TimeProvider.System, _logger) { RetryDelay = TimeSpan.Zero };

    private ProcessMessageEventArgs ArgsFor(BinaryData body, CancellationToken stoppingToken = default) =>
        new(ServiceBusModelFactory.ServiceBusReceivedMessage(body), _receiver, stoppingToken);

    private async Task DeliverAsync(BinaryData body)
    {
        using var worker = NewWorker();
        await worker.HandleAsync(ArgsFor(body));
    }

    private static Reminder SomeReminder() =>
        new(ReminderKind.Task, Guid.NewGuid(), Guid.NewGuid(), DateTime.UtcNow);

    private static async Task UntilAsync(Func<bool> condition)
    {
        var deadline = DateTime.UtcNow.AddSeconds(10);
        while (!condition())
        {
            Assert.True(DateTime.UtcNow < deadline);
            await Task.Delay(20);
        }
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

    private sealed class FakeClient : ServiceBusClient
    {
        public ServiceBusProcessorOptions? Options { get; private set; }

        public FakeProcessor Processor { get; } = new();

        public override ServiceBusProcessor CreateProcessor(string queueName, ServiceBusProcessorOptions options)
        {
            Options = options;
            return Processor;
        }
    }

    private sealed class FakeProcessor : ServiceBusProcessor
    {
        public List<string> Calls { get; } = [];

        public CancellationToken StoppedWith { get; private set; }

        public override Task StartProcessingAsync(CancellationToken cancellationToken = default)
        {
            Calls.Add("start");
            return Task.CompletedTask;
        }

        public override Task StopProcessingAsync(CancellationToken cancellationToken = default)
        {
            StoppedWith = cancellationToken;
            Calls.Add("stop");
            return Task.CompletedTask;
        }

        public override Task CloseAsync(CancellationToken cancellationToken = default)
        {
            Calls.Add("close");
            return Task.CompletedTask;
        }
    }

    private sealed class FakeReceiver : ServiceBusReceiver
    {
        public List<string> Settled { get; } = [];

        public CancellationToken SettledWith { get; private set; }

        public Func<Task> OnCompleting { get; set; } = () => Task.CompletedTask;

        public override async Task CompleteMessageAsync(
            ServiceBusReceivedMessage message, CancellationToken cancellationToken = default)
        {
            await OnCompleting();
            SettledWith = cancellationToken;
            Settled.Add("complete");
        }

        public override Task AbandonMessageAsync(
            ServiceBusReceivedMessage message,
            IDictionary<string, object>? propertiesToModify = null,
            CancellationToken cancellationToken = default)
        {
            SettledWith = cancellationToken;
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

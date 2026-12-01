using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Time.Testing;
using Peary.Application.Reminders;
using Peary.Infrastructure.BackgroundJobs;

namespace Peary.Api.Tests;

/// <summary>When the repair runs. What it does is in RepairRemindersTests. Needs no database.</summary>
public sealed class RemindersRepairerTests : IAsyncLifetime, IReminderRepository, IReminderQueue
{
    private static readonly TimeSpan Step = TimeSpan.FromSeconds(10);

    private readonly FakeTimeProvider _time = new(DateTimeOffset.UtcNow);
    private readonly RepairSignal _signal = new();
    private readonly RemindersRepairer _repairer;
    private volatile bool _queueIsDown;
    private volatile bool _databaseIsDown;
    private int _runs;

    public RemindersRepairerTests() => _repairer = new RemindersRepairer(
        new ServiceCollection()
            .AddScoped(_ => new RepairRemindersHandler(this, this, NullLogger<RepairRemindersHandler>.Instance))
            .BuildServiceProvider()
            .GetRequiredService<IServiceScopeFactory>(),
        _signal,
        _time,
        NullLogger<RemindersRepairer>.Instance);

    public Task InitializeAsync() => Task.CompletedTask;

    public async Task DisposeAsync()
    {
        await _repairer.StopAsync(default);
        _repairer.Dispose();
    }

    [Fact]
    public async Task WithNothingLeft_ItRunsTheNextDay() =>
        Assert.InRange(await StartAndMeasureAsync(), RemindersRepairer.Interval, RemindersRepairer.Interval * 1.2);

    [Fact]
    public async Task ARequest_RunsItAboutAMinuteLater_Once()
    {
        await StartAsync();

        _signal.Request();
        _signal.Request();
        Assert.InRange(await UntilNextRunAsync(), TimeSpan.FromSeconds(50), TimeSpan.FromSeconds(90));

        Assert.True(await UntilNextRunAsync(TimeSpan.FromMinutes(10)) >= RemindersRepairer.Interval);
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public async Task WhenARunFails_ItRunsAgain_TwiceAsLateEachTime_UpToAQuarterOfAnHour(bool queue)
    {
        (_queueIsDown, _databaseIsDown) = (queue, !queue);
        await StartAsync();

        foreach (var minutes in new[] { 1, 2, 4, 8, 15, 15 })
        {
            // Requests that fail meanwhile don't hurry it
            _signal.Request();
            var waited = await UntilNextRunAsync();
            Assert.InRange(waited, TimeSpan.FromMinutes(minutes) - Step, TimeSpan.FromMinutes(minutes) * 1.5);
        }

        // It's back: one more, and then from a minute again
        (_queueIsDown, _databaseIsDown) = (false, false);
        await UntilNextRunAsync();
        _signal.Request();
        Assert.InRange(await UntilNextRunAsync(), TimeSpan.FromSeconds(50), TimeSpan.FromSeconds(90));
    }

    private async Task<TimeSpan> StartAndMeasureAsync()
    {
        await StartAsync();
        return await UntilNextRunAsync(TimeSpan.FromMinutes(10));
    }

    private async Task StartAsync()
    {
        await _repairer.StartAsync(default);
        await WaitForRunsAsync(1);
    }

    /// <summary>Lets the time pass, a step at a time, until the next run.</summary>
    private async Task<TimeSpan> UntilNextRunAsync(TimeSpan? step = null)
    {
        var runs = Volatile.Read(ref _runs);
        var waited = TimeSpan.Zero;
        // For the run to end and wait: if it's late, only the measure is longer
        await Task.Delay(50);
        while (Volatile.Read(ref _runs) == runs)
        {
            Assert.True(waited < TimeSpan.FromDays(2), "It never ran.");
            _time.Advance(step ?? Step);
            waited += step ?? Step;
            await Task.Delay(5);
        }

        return waited;
    }

    private async Task WaitForRunsAsync(int runs)
    {
        var deadline = DateTime.UtcNow.AddSeconds(10);
        while (Volatile.Read(ref _runs) < runs)
        {
            Assert.True(DateTime.UtcNow < deadline, "It didn't run.");
            await Task.Delay(5);
        }
    }

    Task<IReadOnlyList<UncomputedReminder>> IReminderRepository.ListUncomputedAsync(
        ReminderKind kind, DateOnly from, Guid? afterId, int take, CancellationToken cancellationToken)
    {
        // The first thing of a run
        if (kind == ReminderKind.Task)
        {
            Interlocked.Increment(ref _runs);
        }

        return _databaseIsDown
            ? throw new TimeoutException()
            : Task.FromResult<IReadOnlyList<UncomputedReminder>>([]);
    }

    Task<IReadOnlyList<Reminder>> IReminderRepository.ListUnscheduledAsync(
        ReminderKind kind, DateTime now, Reminder? after, int take, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyList<Reminder>>(
            _queueIsDown ? [new Reminder(kind, Guid.NewGuid(), Guid.NewGuid(), now.AddHours(1))] : []);

    Task IReminderQueue.ScheduleAsync(Reminder reminder, CancellationToken cancellationToken) =>
        throw new TimeoutException();

    Task IReminderRepository.MarkScheduledAsync(Reminder reminder, CancellationToken cancellationToken) =>
        Task.CompletedTask;

    Task IReminderRepository.MarkSentAsync(Reminder reminder, CancellationToken cancellationToken) =>
        Task.CompletedTask;

    Task IReminderRepository.SetComputedAsync(
        UncomputedReminder reminder, DateTime at, CancellationToken cancellationToken) => Task.CompletedTask;
}

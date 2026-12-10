using Peary.Application.Common;
using Peary.Application.Groups;
using Peary.Application.Reminders;
using Peary.Application.Errands;
using Peary.Domain.Groups;
using Peary.Domain.Errands;
using Peary.Domain.Users;

namespace Peary.UnitTests.Application;

/// <summary>Which reminders each change puts in the queue, once it is saved.</summary>
public class ReminderHandlerTests
{
    private const string Madrid = "Europe/Madrid";
    private static readonly DateTime Now = new(2026, 11, 25, 10, 0, 0, DateTimeKind.Utc);
    private static readonly DateOnly Friday = new(2026, 11, 27);

    private readonly FakeStore _store = new();
    private readonly FakeCurrentUser _caller = new();
    private readonly FixedTime _time = new(Now);
    private readonly GroupContext _context = new();
    private readonly RecordingScheduler _scheduler = new();
    private readonly RecordingNotifier _notifier;

    public ReminderHandlerTests() => _notifier = new RecordingNotifier(_scheduler);

    [Fact]
    public async Task CreatingAnErrand_SchedulesItsReminder()
    {
        await EnterGroupAsync();

        var created = await CreateErrand().HandleAsync(Create(reminder: "hour1"), default);

        Assert.Equal([new Reminder(_context.GroupId, created.ErrandId, Utc(27, 15, 30))], _scheduler.Scheduled);
    }

    [Fact]
    public async Task CreatingAWholeDayErrand_SchedulesItAt20TheDayBefore()
    {
        await EnterGroupAsync();

        var created = await CreateErrand().HandleAsync(Create(startTime: null, reminder: "dayBefore"), default);

        Assert.Equal([new Reminder(_context.GroupId, created.ErrandId, Utc(26, 19, 0))], _scheduler.Scheduled);
    }

    [Fact]
    public async Task ASlowQueue_DoesNotDelayThePushOfTheAssignment()
    {
        await EnterGroupAsync();
        var luis = Guid.NewGuid();
        _store.Groups[0].AddMember(luis, Now);
        var assignee = luis.ToString();

        var created = await CreateErrand().HandleAsync(Create(assigneeId: assignee, reminder: "hour1"), default);
        Assert.Equal(0, Assert.Single(_notifier.ScheduledBefore));

        _scheduler.Scheduled.Clear();
        await ChangeErrand().HandleAsync(
            created.ErrandId,
            Change(assigneeId: new Optional<string?>(null), startTime: new Optional<string?>("18:00")),
            default);
        _scheduler.Scheduled.Clear();
        await ChangeErrand().HandleAsync(
            created.ErrandId, Change(assigneeId: new Optional<string?>(assignee)), default);
        Assert.Equal([0, 0], _notifier.ScheduledBefore);
        Assert.Single(_scheduler.Scheduled);
    }

    [Fact]
    public async Task AnErrandWithoutReminder_SchedulesNothing()
    {
        await EnterGroupAsync();

        await CreateErrand().HandleAsync(Create(), default);

        Assert.Empty(_scheduler.Scheduled);
    }

    [Fact]
    public async Task NothingIsScheduled_WhenTheSaveFails()
    {
        await EnterGroupAsync();
        _store.ConflictsToThrow = 1;

        await Assert.ThrowsAsync<SaveConflictException>(
            () => CreateErrand().HandleAsync(Create(reminder: "hour1"), default));

        Assert.Empty(_scheduler.Scheduled);
    }

    [Fact]
    public async Task NothingIsScheduled_WhenTheSaveOfAnyOtherChangeFails()
    {
        await EnterGroupAsync();
        var errand = AddErrand(ErrandReminder.Hour1);
        var weekly = AddErrand(ErrandReminder.Hour1, ErrandRecurrence.Weekly);
        var done = AddErrand(ErrandReminder.Hour1);
        done.Complete(_caller.ObjectId, Now, null);
        Func<Task>[] changes =
        [
            () => ChangeErrand().HandleAsync(errand.Id, Change(startTime: new Optional<string?>("18:00")), default),
            () => CompleteErrand().HandleAsync(weekly.Id, default),
            () => ReopenErrand().HandleAsync(done.Id, default),
            () => ChangeGroup().HandleAsync(new ChangeGroupRequest(null, "Atlantic/Canary"), default),
        ];

        foreach (var change in changes)
        {
            _store.ConflictsToThrow = 1;
            await Assert.ThrowsAsync<SaveConflictException>(change);
        }

        Assert.Empty(_scheduler.Scheduled);
    }

    // Yesterday's here is still to come somewhere: 24 hours between the farthest zones, and more
    [Fact]
    public async Task ChangingTheGroupsZone_MovesWhatWasYesterdays()
    {
        await EnterGroupAsync();
        var yesterday = DateOnly.FromDateTime(Now).AddDays(-1);
        var errand = AddErrand(ErrandReminder.AtStart, on: yesterday);
        var old = AddErrand(ErrandReminder.AtStart, on: yesterday.AddDays(-1));

        await ChangeGroup().HandleAsync(new ChangeGroupRequest(null, "Pacific/Pago_Pago"), default);

        Assert.Equal(Utc(25, 4, 30), errand.ReminderAt);
        Assert.Equal(Utc(23, 16, 30), old.ReminderAt);
    }

    [Fact]
    public async Task ChangingAnErrand_SchedulesTheNewInstant_WithAnyFieldOfIt()
    {
        await EnterGroupAsync();
        var errand = AddErrand(ErrandReminder.Hour1);

        await ChangeErrand().HandleAsync(errand.Id, Change(startTime: new Optional<string?>("18:00")), default);
        Assert.Equal(Utc(27, 16, 0), Assert.Single(_scheduler.Scheduled).At);

        _scheduler.Scheduled.Clear();
        await ChangeErrand().HandleAsync(errand.Id, Change(reminder: new Optional<string?>("atStart")), default);
        Assert.Equal(Utc(27, 17, 0), Assert.Single(_scheduler.Scheduled).At);

        _scheduler.Scheduled.Clear();
        await ChangeErrand().HandleAsync(
            errand.Id,
            Change(startTime: new Optional<string?>(null), reminder: new Optional<string?>("dayBefore")),
            default);
        Assert.Equal(Utc(26, 19, 0), Assert.Single(_scheduler.Scheduled).At);

        _scheduler.Scheduled.Clear();
        await ChangeErrand().HandleAsync(errand.Id, Change(reminder: new Optional<string?>("none")), default);
        Assert.Empty(_scheduler.Scheduled);
    }

    [Fact]
    public async Task CompletingARepeatingErrand_SchedulesTheNextOnes_AndReopeningItsOwn()
    {
        await EnterGroupAsync();
        var errand = AddErrand(ErrandReminder.Hour1, ErrandRecurrence.Weekly);

        var completed = await CompleteErrand().HandleAsync(errand.Id, default);

        Assert.Equal(
            [
                new Reminder(
                    _context.GroupId, completed.Next!.ErrandId, new DateTime(2026, 12, 4, 15, 30, 0, DateTimeKind.Utc)),
            ],
            _scheduler.Scheduled);

        _scheduler.Scheduled.Clear();
        await ReopenErrand().HandleAsync(errand.Id, default);
        Assert.Equal([new Reminder(_context.GroupId, errand.Id, Utc(27, 15, 30))], _scheduler.Scheduled);
    }

    [Fact]
    public async Task ChangingTheGroupsZone_MovesTheRemindersOfItsOpenErrands_Only()
    {
        await EnterGroupAsync();
        var open = AddErrand(ErrandReminder.Hour1);
        var wholeDay = AddErrand(ErrandReminder.DayBefore);
        var done = AddErrand(ErrandReminder.Hour1);
        done.Complete(_caller.ObjectId, Now, null);
        var without = AddErrand(ErrandReminder.None);
        var old = AddErrand(ErrandReminder.Hour1, on: Friday.AddDays(-30));
        var elsewhere = Errand.Create(Guid.NewGuid(), open.Details, _caller.ObjectId, Now, Madrid);
        _store.Errands.Add(elsewhere);

        await ChangeGroup().HandleAsync(new ChangeGroupRequest(null, "Atlantic/Canary"), default);

        Assert.Equal((Utc(27, 16, 30), Utc(26, 20, 0)), (open.ReminderAt, wholeDay.ReminderAt));
        Assert.Equal((null, null), (done.ReminderAt, without.ReminderAt));
        Assert.Equal(Utc(27, 15, 30), elsewhere.ReminderAt);
        Assert.Equal(new[] { open.Id, wholeDay.Id }.Order(), _scheduler.Scheduled.Select(r => r.ErrandId).Order());
        // Long gone: nothing can ring
        Assert.Equal(new DateTime(2026, 10, 28, 15, 30, 0, DateTimeKind.Utc), old.ReminderAt);
    }

    [Fact]
    public async Task RenamingTheGroup_OrTheSameZone_SchedulesNothing()
    {
        await EnterGroupAsync();
        AddErrand(ErrandReminder.Hour1);

        await ChangeGroup().HandleAsync(new ChangeGroupRequest("Otra", Madrid), default);

        Assert.Empty(_scheduler.Scheduled);
    }

    private static DateTime Utc(int day, int hour, int minute) =>
        new(2026, 11, day, hour, minute, 0, DateTimeKind.Utc);

    private static CreateErrandRequest Create(
        string? assigneeId = null, string? startTime = "17:30", string? reminder = null) =>
        new("Dentista", null, null, assigneeId, "2026-11-27", startTime, null, null, null, reminder);

    private static ChangeErrandRequest Change(
        Optional<string?> assigneeId = default,
        Optional<string?> startTime = default,
        Optional<string?> reminder = default) =>
        new(default, default, default, assigneeId, default, startTime, default, default, default, reminder);

    private async Task EnterGroupAsync()
    {
        _store.Users.Add(User.Create(_caller.ObjectId, "Ana", "ana@example.com", Now));
        var group = Group.Create("Casa", Madrid, _caller.ObjectId, Now);
        _store.Groups.Add(group);
        await new GroupAccess(_caller, _store, _context).EnterAsync(group.Id, false, default);
    }

    private Errand AddErrand(
        ErrandReminder reminder,
        ErrandRecurrence recurrence = ErrandRecurrence.None,
        DateOnly? on = null)
    {
        var errand = Errand.Create(
            _context.GroupId,
            new ErrandDetails(
                "Dentista",
                ErrandCategory.Health,
                null,
                null,
                on ?? Friday,
                reminder == ErrandReminder.DayBefore ? null : new TimeOnly(17, 30),
                null,
                null,
                recurrence,
                reminder),
            _caller.ObjectId,
            Now,
            Madrid);
        _store.Errands.Add(errand);
        return errand;
    }

    private CreateErrandHandler CreateErrand() =>
        new(_context, _store, _store, new(_store, _store), _notifier, _scheduler, _store, _time);

    private ChangeErrandHandler ChangeErrand() =>
        new(_context, _store, _store, new(_store, _store), _notifier, _scheduler, _store, _time);

    private CompleteErrandHandler CompleteErrand() =>
        new(_context, _store, _store, new(_store, _store), _scheduler, _store, _time);

    private ReopenErrandHandler ReopenErrand() =>
        new(_context, _store, _store, new(_store, _store), _scheduler, _store, _time);

    private ChangeGroupHandler ChangeGroup() =>
        new(_context, _store, _store, new(_store), _scheduler, _store, _time);

    /// <summary>How many reminders were scheduled before each push.</summary>
    private sealed class RecordingNotifier(RecordingScheduler scheduler) : IErrandNotifier
    {
        public List<int> ScheduledBefore { get; } = [];

        public Task ErrandAssignedAsync(Errand errand, Guid assignedById, CancellationToken cancellationToken)
        {
            ScheduledBefore.Add(scheduler.Scheduled.Count);
            return Task.CompletedTask;
        }
    }
}

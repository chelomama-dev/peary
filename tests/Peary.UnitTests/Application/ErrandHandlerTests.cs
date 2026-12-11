using Peary.Application.Common;
using Peary.Application.Groups;
using Peary.Application.Errands;
using Peary.Domain.Common;
using Peary.Domain.Groups;
using Peary.Domain.Errands;
using Peary.Domain.Users;

namespace Peary.UnitTests.Application;

public class ErrandHandlerTests
{
    // 23:30 UTC on Nov 28 is already Nov 29 in Madrid
    private static readonly DateTime Now = new(2026, 11, 28, 23, 30, 0, DateTimeKind.Utc);

    private readonly FakeStore _store = new();
    private readonly FakeCurrentUser _caller = new();
    private readonly FixedTime _time = new(Now);
    private readonly GroupContext _context = new();
    private readonly RecordingNotifier _notifier = new();
    private readonly Guid _luis = Guid.NewGuid();

    private ErrandResponseBuilder Responses => new(_store, _store);

    [Fact]
    public async Task Create_WithOnlyATitleAndADate_DefaultsTheRest()
    {
        await EnterGroupAsync();

        var errand = await NewCreateHandler().HandleAsync(
            Create(" Comprar pan ", date: "2026-12-01"), CancellationToken.None);

        Assert.Equal("Comprar pan", errand.Title);
        Assert.Equal(("other", "none", "none", "open"), (errand.Category, errand.Recurrence, errand.Reminder, errand.Status));
        Assert.Equal(("2026-12-01", null, null, null), (errand.Date, errand.StartTime, errand.EndTime, errand.Location));
        Assert.Null(errand.Assignee);
        Assert.Equal(new ErrandPersonResponse(_caller.ObjectId, "Ana"), errand.CreatedBy);
        Assert.Equal(1, _store.Saves);
    }

    [Fact]
    public async Task Create_ReportsEveryInvalidFieldAtOnce()
    {
        await EnterGroupAsync();

        var error = await Assert.ThrowsAsync<ValidationException>(() => NewCreateHandler().HandleAsync(
            new CreateErrandRequest(
                null, "food", new string('n', 2001), Guid.NewGuid().ToString(), "28/11/2026", "5pm", "6pm",
                new string('l', 201), "hourly", "hours8"),
            CancellationToken.None));

        Assert.Equal(
            [
                "assigneeId", "category", "date", "endTime", "location", "notes", "recurrence", "reminder",
                "startTime", "title",
            ],
            error.Errors.Keys.Order());
        Assert.Empty(_store.Errands);
    }

    [Theory]
    [InlineData(null, null, null, null, "date")]
    [InlineData("2026-12-01", null, "18:00", null, "endTime")]
    [InlineData("2026-12-01", "17:30", "17:30", null, "endTime")]
    [InlineData("2026-12-01", "17:30", "09:00", null, "endTime")]
    [InlineData("2026-12-01", null, null, "atStart", "reminder")]
    [InlineData("2026-12-01", null, null, "minutes30", "reminder")]
    [InlineData("2026-12-01", null, null, "hour1", "reminder")]
    [InlineData("2026-12-01", null, null, "hours2", "reminder")]
    public async Task Create_BreakingARuleBetweenFields_IsAValidationError(
        string? date, string? startTime, string? endTime, string? reminder, string field)
    {
        await EnterGroupAsync();

        var error = await Assert.ThrowsAsync<ValidationException>(() => NewCreateHandler().HandleAsync(
            Create("Tarea", date: date, startTime: startTime, endTime: endTime, reminder: reminder),
            CancellationToken.None));

        Assert.Equal([field], error.Errors.Keys);
    }

    [Fact]
    public async Task Create_WithEverything_KeepsIt()
    {
        await EnterGroupAsync();

        var errand = await NewCreateHandler().HandleAsync(
            new CreateErrandRequest(
                "Pasar la ITV", "vehicle", "Llevar la ficha", _luis.ToString(), "2026-12-15", "09:00", "10:30",
                " ITV Getafe ", "yearly", "dayBefore"),
            CancellationToken.None);

        Assert.Equal(
            ("vehicle", "2026-12-15", "09:00", "10:30", "ITV Getafe", "yearly", "dayBefore"),
            (errand.Category, errand.Date, errand.StartTime, errand.EndTime, errand.Location, errand.Recurrence,
                errand.Reminder));
        Assert.Equal(new ErrandPersonResponse(_luis, "Luis"), errand.Assignee);
    }

    [Fact]
    public async Task Create_AWholeDayErrand_CanBeRemindedTheDayBefore()
    {
        await EnterGroupAsync();

        var errand = await NewCreateHandler().HandleAsync(
            Create("Cumpleaños de la abuela", date: "2026-12-15", reminder: "dayBefore", category: "event"),
            CancellationToken.None);

        Assert.Equal(("event", null, "dayBefore"), (errand.Category, errand.StartTime, errand.Reminder));
    }

    [Fact]
    public async Task Create_AssignedToSomeoneElse_NotifiesThem_ButNotWhenAssigningMyself()
    {
        await EnterGroupAsync();

        var forLuis = await NewCreateHandler().HandleAsync(
            Create("Tarea", assigneeId: _luis.ToString()), CancellationToken.None);
        await NewCreateHandler().HandleAsync(
            Create("Tarea", assigneeId: _caller.ObjectId.ToString()), CancellationToken.None);

        var notified = Assert.Single(_notifier.Assigned);
        Assert.Equal((forLuis.ErrandId, _caller.ObjectId), (notified.Errand.Id, notified.By));
    }

    [Fact]
    public async Task Change_OnlyTheFieldsSent_AndNullClearsANullableOne()
    {
        await EnterGroupAsync();
        var errand = AddErrand(D(
            "Dentista", "Tarjeta", _luis, new DateOnly(2026, 12, 4), new TimeOnly(17, 30), ErrandRecurrence.None,
            ErrandReminder.Hour1) with { Location = "Clínica", EndTime = new TimeOnly(18, 0) });

        var changed = await NewChangeHandler().HandleAsync(
            errand.Id,
            Change(notes: new Optional<string?>(null), location: new Optional<string?>(null)),
            CancellationToken.None);

        Assert.Null(changed.Notes);
        Assert.Null(changed.Location);
        Assert.Equal(
            ("Dentista", "2026-12-04", "17:30", "18:00", "hour1"),
            (changed.Title, changed.Date, changed.StartTime, changed.EndTime, changed.Reminder));
        Assert.Equal(_luis, changed.Assignee?.UserId);
        Assert.Empty(_notifier.Assigned);
    }

    [Fact]
    public async Task Change_NullForAFieldThatIsNotNullable_MeansNotSent()
    {
        await EnterGroupAsync();
        var errand = AddErrand(D(
            "Dentista", null, null, new DateOnly(2026, 12, 4), new TimeOnly(17, 30), ErrandRecurrence.Weekly,
            ErrandReminder.Hour1) with { Category = ErrandCategory.Health });

        var changed = await NewChangeHandler().HandleAsync(
            errand.Id,
            new ChangeErrandRequest(
                new Optional<string?>(null), new Optional<string?>(null), default, default, new Optional<string?>(null),
                default, default, default, new Optional<string?>(null), new Optional<string?>(null)),
            CancellationToken.None);

        Assert.Equal(
            ("Dentista", "health", "2026-12-04", "weekly", "hour1"),
            (changed.Title, changed.Category, changed.Date, changed.Recurrence, changed.Reminder));
    }

    [Fact]
    public async Task Change_ClearingTheStartTime_OfAnErrandWithAnEndTime_IsAValidationErrorOnTheEndTime()
    {
        await EnterGroupAsync();
        var errand = AddErrand(D(
            "Dentista", null, null, new DateOnly(2026, 12, 4), new TimeOnly(17, 30), ErrandRecurrence.None,
            ErrandReminder.None) with { EndTime = new TimeOnly(18, 0) });

        var error = await Assert.ThrowsAsync<ValidationException>(() => NewChangeHandler().HandleAsync(
            errand.Id, Change(startTime: new Optional<string?>(null)), CancellationToken.None));

        Assert.Equal(["endTime"], error.Errors.Keys);
    }

    [Fact]
    public async Task Change_ClearingTheStartTime_LeavingATimedReminder_IsAValidationErrorOnTheReminder()
    {
        await EnterGroupAsync();
        var errand = AddErrand(D(
            "Dentista", null, null, new DateOnly(2026, 12, 4), new TimeOnly(17, 30), ErrandRecurrence.None,
            ErrandReminder.Hour1));

        var error = await Assert.ThrowsAsync<ValidationException>(() => NewChangeHandler().HandleAsync(
            errand.Id, Change(startTime: new Optional<string?>(null)), CancellationToken.None));

        Assert.Equal(["reminder"], error.Errors.Keys);
        Assert.Equal(new TimeOnly(17, 30), errand.StartTime);
    }

    [Fact]
    public async Task Change_TheAssignee_NotifiesTheNewOneOnly()
    {
        await EnterGroupAsync();
        var errand = AddErrand(D("Tarea", null, null, null, null, ErrandRecurrence.None, null));
        var assignLuis = Change(assigneeId: _luis.ToString());

        await NewChangeHandler().HandleAsync(errand.Id, assignLuis, CancellationToken.None);
        await NewChangeHandler().HandleAsync(errand.Id, assignLuis, CancellationToken.None);

        Assert.Single(_notifier.Assigned);
    }

    [Fact]
    public async Task Change_ADoneErrand_IsAConflict_WhateverWasSent()
    {
        await EnterGroupAsync();
        var errand = AddErrand(D("Tarea", null, null, null, null, ErrandRecurrence.None, null));
        errand.Complete(_caller.ObjectId, Now, DateOnly.FromDateTime(Now));

        await Assert.ThrowsAsync<DomainException>(() => NewChangeHandler().HandleAsync(
            errand.Id,
            Change(title: new Optional<string?>("")),
            CancellationToken.None));
    }

    [Fact]
    public async Task Complete_ARepeatingOverdueErrand_SchedulesTheNextFromTodayInTheGroupsTimeZone()
    {
        await EnterGroupAsync("Europe/Madrid");
        var errand = AddErrand(D("Tirar la basura", null, null, new DateOnly(2026, 11, 20), null, ErrandRecurrence.Daily, null));

        var result = await NewCompleteHandler().HandleAsync(errand.Id, CancellationToken.None);

        Assert.Equal("done", result.Completed.Status);
        Assert.Equal(_caller.ObjectId, result.Completed.CompletedBy?.UserId);
        // Already Nov 29 in Madrid, although it's still Nov 28 in UTC
        Assert.Equal("2026-11-29", result.Next?.Date);
        Assert.Equal(2, _store.Errands.Count);
    }

    [Fact]
    public async Task Complete_InAGroupBehindUtc_UsesItsOwnToday()
    {
        await EnterGroupAsync("America/New_York");
        var errand = AddErrand(D("Tirar la basura", null, null, new DateOnly(2026, 11, 20), null, ErrandRecurrence.Daily, null));

        var result = await NewCompleteHandler().HandleAsync(errand.Id, CancellationToken.None);

        Assert.Equal("2026-11-28", result.Next?.Date);
    }

    [Fact]
    public async Task Complete_AgainAfterReopening_ReturnsTheSameNext()
    {
        await EnterGroupAsync();
        var errand = AddErrand(D("Regar", null, null, new DateOnly(2026, 12, 1), null, ErrandRecurrence.Weekly, null));

        var first = await NewCompleteHandler().HandleAsync(errand.Id, CancellationToken.None);
        await new ReopenErrandHandler(_context, _store, _store, Responses, new RecordingScheduler(), _store, _time).HandleAsync(errand.Id, CancellationToken.None);
        var second = await NewCompleteHandler().HandleAsync(errand.Id, CancellationToken.None);

        Assert.Equal(first.Next!.ErrandId, second.Next!.ErrandId);
        Assert.Equal(2, _store.Errands.Count);
    }

    [Fact]
    public async Task Complete_AgainAfterReopeningAndStoppingTheRepeat_HasNoNext()
    {
        await EnterGroupAsync();
        var errand = AddErrand(D("Regar", null, null, new DateOnly(2026, 12, 1), null, ErrandRecurrence.Weekly, null));
        await NewCompleteHandler().HandleAsync(errand.Id, CancellationToken.None);
        await NewReopenHandler().HandleAsync(errand.Id, CancellationToken.None);
        await NewChangeHandler().HandleAsync(
            errand.Id,
            Change(recurrence: "none"),
            CancellationToken.None);

        var again = await NewCompleteHandler().HandleAsync(errand.Id, CancellationToken.None);

        Assert.Null(again.Next);
        Assert.Equal(2, _store.Errands.Count);
    }

    [Fact]
    public async Task Complete_AgainAfterTheNextWasDeleted_HasNoNext_AndCreatesNone()
    {
        await EnterGroupAsync();
        var errand = AddErrand(D("Regar", null, null, new DateOnly(2026, 12, 1), null, ErrandRecurrence.Weekly, null));
        var first = await NewCompleteHandler().HandleAsync(errand.Id, CancellationToken.None);
        await NewReopenHandler().HandleAsync(errand.Id, CancellationToken.None);
        await new DeleteErrandHandler(_context, _store, _store).HandleAsync(first.Next!.ErrandId, CancellationToken.None);

        var again = await NewCompleteHandler().HandleAsync(errand.Id, CancellationToken.None);

        Assert.Null(again.Next);
        Assert.Equal([errand.Id], _store.Errands.Select(t => t.Id));
    }

    [Theory]
    [InlineData("date", "2026-12-08")]
    [InlineData("recurrence", "daily")]
    public async Task Complete_AgainAfterReopeningAndChangingTheSeries_CreatesAFreshNext(string field, string value)
    {
        await EnterGroupAsync();
        var errand = AddErrand(D("Regar", null, null, new DateOnly(2026, 12, 1), null, ErrandRecurrence.Weekly, null));
        var first = await NewCompleteHandler().HandleAsync(errand.Id, CancellationToken.None);
        await NewReopenHandler().HandleAsync(errand.Id, CancellationToken.None);
        await NewChangeHandler().HandleAsync(
            errand.Id,
            field == "date"
                ? Change(date: value)
                : Change(recurrence: value),
            CancellationToken.None);

        var again = await NewCompleteHandler().HandleAsync(errand.Id, CancellationToken.None);

        Assert.NotNull(again.Next);
        Assert.NotEqual(first.Next!.ErrandId, again.Next.ErrandId);
        Assert.Equal(field == "date" ? "2026-12-15" : "2026-12-02", again.Next.Date);
        Assert.Equal(3, _store.Errands.Count);
    }

    [Theory]
    [InlineData("1999-12-31")]
    [InlineData("2101-01-01")]
    [InlineData("0001-01-01")]
    [InlineData("9999-12-31")]
    public async Task Create_OrChange_WithADateOutOfRange_IsAValidationErrorOnTheDate(string date)
    {
        await EnterGroupAsync();
        var errand = AddErrand(D("Regar", null, null, new DateOnly(2026, 12, 1), null, ErrandRecurrence.Weekly, null));

        var create = await Assert.ThrowsAsync<ValidationException>(() => NewCreateHandler().HandleAsync(
            Create("Tarea", date: date, startTime: "10:00", recurrence: "daily", reminder: "atStart"),
            CancellationToken.None));
        var change = await Assert.ThrowsAsync<ValidationException>(() => NewChangeHandler().HandleAsync(
            errand.Id, Change(date: date), CancellationToken.None));

        Assert.Equal(["date"], create.Errors.Keys);
        Assert.Equal(["date"], change.Errors.Keys);
    }

    [Fact]
    public async Task Create_AtTheEdgesOfTheDateRange_Works()
    {
        await EnterGroupAsync();

        var first = await NewCreateHandler().HandleAsync(
            Create("Tarea", date: "2000-01-01"), CancellationToken.None);
        var last = await NewCreateHandler().HandleAsync(
            Create("Tarea", date: "2100-12-31"), CancellationToken.None);

        Assert.Equal(("2000-01-01", "2100-12-31"), (first.Date, last.Date));
    }

    [Fact]
    public async Task Change_AndComplete_WithoutAssigningOrANextErrand_DoNotNeedTheGroup()
    {
        await EnterGroupAsync();
        var errand = AddErrand(D("Tarea", null, _luis, null, null, ErrandRecurrence.None, null));
        _store.Groups.Clear();

        var changed = await NewChangeHandler().HandleAsync(
            errand.Id,
            Change(title: "Otra", assigneeId: new Optional<string?>(null)),
            CancellationToken.None);
        var completed = await NewCompleteHandler().HandleAsync(errand.Id, CancellationToken.None);

        Assert.Equal(("Otra", null), (changed.Title, changed.Assignee));
        Assert.Equal("done", completed.Completed.Status);
    }

    [Fact]
    public async Task List_WithBadParameters_ReportsEachOne()
    {
        await EnterGroupAsync();

        var error = await Assert.ThrowsAsync<ValidationException>(() => new ListErrandsHandler(_context, _store, Responses)
            .HandleAsync(
                new ListErrandsRequest("closed", "someone", "not-a-cursor", "0", Category: "food"),
                CancellationToken.None));

        Assert.Equal(["assignee", "category", "cursor", "limit", "status"], error.Errors.Keys.Order());
    }

    [Fact]
    public async Task List_ACursorOfTheOtherStatus_IsRejected()
    {
        await EnterGroupAsync();
        var errand = AddErrand(D("Tarea", null, null, null, null, ErrandRecurrence.None, null));
        var openCursor = ErrandListPosition.Of(errand).ToCursor();

        var error = await Assert.ThrowsAsync<ValidationException>(() => new ListErrandsHandler(_context, _store, Responses)
            .HandleAsync(new ListErrandsRequest("done", null, openCursor, null), CancellationToken.None));

        Assert.Equal(["cursor"], error.Errors.Keys);
    }

    [Fact]
    public async Task List_WithABadStatus_DoesNotAlsoBlameTheCursor()
    {
        await EnterGroupAsync();
        var errand = AddErrand(D("Tarea", null, null, null, null, ErrandRecurrence.None, null));
        var openCursor = ErrandListPosition.Of(errand).ToCursor();

        var error = await Assert.ThrowsAsync<ValidationException>(() => new ListErrandsHandler(_context, _store, Responses)
            .HandleAsync(new ListErrandsRequest("closed", null, openCursor, null), CancellationToken.None));

        Assert.Equal(["status"], error.Errors.Keys);
    }

    [Theory]
    [InlineData("2026-12-01", "2026-11-30", "to")]
    [InlineData("2026-01-01", "2027-01-03", "to")]
    [InlineData("01/12/2026", null, "from")]
    [InlineData(null, "2026-13-01", "to")]
    public async Task List_ABadRange_IsRejected(string? from, string? to, string field)
    {
        await EnterGroupAsync();

        var error = await Assert.ThrowsAsync<ValidationException>(() => new ListErrandsHandler(_context, _store, Responses)
            .HandleAsync(new ListErrandsRequest("all", null, null, null, from, to), CancellationToken.None));

        Assert.Equal([field], error.Errors.Keys);
    }

    [Fact]
    public async Task List_All_InARange_HasOpenAndDoneErrandsInIt()
    {
        await EnterGroupAsync();
        var open = AddErrand(D("Abierta", null, null, new DateOnly(2026, 12, 2), null, ErrandRecurrence.None, null));
        var done = AddErrand(D("Hecha", null, null, new DateOnly(2026, 12, 3), null, ErrandRecurrence.None, null));
        done.Complete(_luis, Now, null);
        AddErrand(D("Noviembre", null, null, new DateOnly(2026, 11, 30), null, ErrandRecurrence.None, null));
        AddErrand(D("Enero", null, null, new DateOnly(2027, 1, 1), null, ErrandRecurrence.None, null));

        var list = await new ListErrandsHandler(_context, _store, Responses)
            .HandleAsync(new ListErrandsRequest("all", null, null, null, "2026-12-01", "2026-12-31"), CancellationToken.None);

        Assert.Equal(new[] { open.Id, done.Id }.Order(), list.Items.Select(t => t.ErrandId).Order());
    }

    [Fact]
    public void Cursor_OfTheListOfAllErrands_KeepsTheDateOfADoneErrand()
    {
        var errand = Errand.Create(
            Guid.NewGuid(),
            D("Hecha", null, null, new DateOnly(2026, 12, 3), null, ErrandRecurrence.None, null),
            _luis,
            Now);
        errand.Complete(_luis, Now, null);

        var position = ErrandListPosition.Of(errand, status: null);

        Assert.True(ErrandListPosition.TryParse(position.ToCursor(), out var parsed));
        Assert.Equal(position, parsed);
        Assert.Null(parsed.Status);
        Assert.Equal(new DateOnly(2026, 12, 3), parsed.Date);
    }

    [Theory]
    [InlineData(" 5")]
    [InlineData("+5")]
    [InlineData("5.0")]
    [InlineData("1,000")]
    public async Task List_ALimitThatIsNotPlainDigits_IsRejected(string limit)
    {
        await EnterGroupAsync();

        var error = await Assert.ThrowsAsync<ValidationException>(() => new ListErrandsHandler(_context, _store, Responses)
            .HandleAsync(new ListErrandsRequest(null, null, null, limit), CancellationToken.None));

        Assert.Equal(["limit"], error.Errors.Keys);
    }

    [Fact]
    public void Cursor_OfAnOpenErrandWithoutADate_IsRejected()
    {
        // Tampered: ErrandListPosition.Of never makes one, since every errand has a date
        var tampered = new ErrandListPosition(ErrandStatus.Open, null, new TimeOnly(17, 30), Now, Guid.NewGuid());
        var done = new ErrandListPosition(ErrandStatus.Done, new DateOnly(2026, 11, 28), null, Now, Guid.NewGuid());

        Assert.False(ErrandListPosition.TryParse(tampered.ToCursor(), out _));
        Assert.False(ErrandListPosition.TryParse(done.ToCursor(), out _));
    }

    [Fact]
    public void Cursor_RoundTrips()
    {
        var position = new ErrandListPosition(
            ErrandStatus.Open, new DateOnly(2026, 11, 28), new TimeOnly(17, 30), Now.AddTicks(1234567), Guid.NewGuid());

        Assert.True(ErrandListPosition.TryParse(position.ToCursor(), out var parsed));
        Assert.Equal(position, parsed);
    }

    [Fact]
    public async Task RemoveMember_MakesTheirErrandsForEveryone_InThisGroupOnly()
    {
        var group = await EnterGroupAsync();
        var theirs = AddErrand(D("Suya", null, _luis, null, null, ErrandRecurrence.None, null));
        var done = AddErrand(D("Hecha", null, _luis, null, null, ErrandRecurrence.None, null));
        done.Complete(_luis, Now, DateOnly.FromDateTime(Now));
        var mine = AddErrand(D("Mía", null, _caller.ObjectId, null, null, ErrandRecurrence.None, null));
        var elsewhere = Errand.Create(
            Guid.NewGuid(), D("Otra casa", null, _luis, null, null, ErrandRecurrence.None, null), _luis, Now);
        _store.Errands.Add(elsewhere);

        await new RemoveMemberHandler(_context, _store, _store, _store, _store, _time).HandleAsync(_luis, CancellationToken.None);

        Assert.False(group.IsMember(_luis));
        Assert.Null(theirs.AssigneeId);
        Assert.Null(done.AssigneeId);
        Assert.Equal(_luis, done.CompletedById);
        Assert.Equal(_caller.ObjectId, mine.AssigneeId);
        Assert.Equal(_luis, elsewhere.AssigneeId);
        Assert.Equal(1, _store.Saves);
    }

    [Fact]
    public async Task List_FiltersByCategory_AndMeIncludesTheOnesForEveryone()
    {
        await EnterGroupAsync();
        var day = new DateOnly(2026, 12, 2);
        var mine = AddErrand(D("Mía", null, _caller.ObjectId, day, null, ErrandRecurrence.None, null));
        var everyone = AddErrand(
            D("De todos", null, null, day, null, ErrandRecurrence.None, null) with { Category = ErrandCategory.Shopping });
        var luis = AddErrand(
            D("De Luis", null, _luis, day, null, ErrandRecurrence.None, null) with { Category = ErrandCategory.Shopping });
        var list = new ListErrandsHandler(_context, _store, Responses);

        var me = await list.HandleAsync(new ListErrandsRequest(null, "me", null, null), CancellationToken.None);
        var forEveryone = await list.HandleAsync(
            new ListErrandsRequest(null, "everyone", null, null), CancellationToken.None);
        var ofLuis = await list.HandleAsync(
            new ListErrandsRequest(null, _luis.ToString(), null, null), CancellationToken.None);
        var shopping = await list.HandleAsync(
            new ListErrandsRequest(null, null, null, null, Category: "shopping"), CancellationToken.None);

        Assert.Equal(new[] { mine.Id, everyone.Id }.Order(), me.Items.Select(e => e.ErrandId).Order());
        Assert.Equal([everyone.Id], forEveryone.Items.Select(e => e.ErrandId));
        Assert.Equal([luis.Id], ofLuis.Items.Select(e => e.ErrandId));
        Assert.Equal(new[] { everyone.Id, luis.Id }.Order(), shopping.Items.Select(e => e.ErrandId).Order());
    }

    [Fact]
    public async Task RemoveMember_TheLastOne_DeletesTheGroupsErrands()
    {
        var group = Group.Create("Casa", "Europe/Madrid", _caller.ObjectId, Now);
        _store.Groups.Add(group);
        await new GroupAccess(_caller, _store, _context).EnterAsync(group.Id, false, CancellationToken.None);
        AddErrand(D("Tarea", null, _caller.ObjectId, null, null, ErrandRecurrence.None, null));

        await new RemoveMemberHandler(_context, _store, _store, _store, _store, _time)
            .HandleAsync(_caller.ObjectId, CancellationToken.None);

        Assert.Empty(_store.Groups);
        Assert.Empty(_store.Errands);
    }

    // Helpers -----------------------------------------------------------------------------------------------------

    /// <summary>A group with the caller (admin) and Luis (member), entered as the caller.</summary>
    private async Task<Group> EnterGroupAsync(string timeZone = "Europe/Madrid")
    {
        _store.Users.Add(User.Create(_caller.ObjectId, _caller.Name, _caller.Email, Now));
        _store.Users.Add(User.Create(_luis, "Luis", "luis@example.com", Now));
        var group = Group.Create("Casa", timeZone, _caller.ObjectId, Now);
        group.AddMember(_luis, Now);
        _store.Groups.Add(group);

        await new GroupAccess(_caller, _store, _context).EnterAsync(group.Id, false, CancellationToken.None);
        return group;
    }

    /// <summary>Details as tasks had them: no date means a day, and the reminder is optional.</summary>
    private static ErrandDetails D(
        string title,
        string? notes,
        Guid? assigneeId,
        DateOnly? date,
        TimeOnly? startTime,
        ErrandRecurrence recurrence,
        ErrandReminder? reminder) =>
        new(
            title, ErrandCategory.Other, notes, assigneeId, date ?? new DateOnly(2026, 12, 1), startTime, null, null,
            recurrence, reminder ?? ErrandReminder.None);

    private static CreateErrandRequest Create(
        string? title,
        string? date = "2026-12-01",
        string? startTime = null,
        string? endTime = null,
        string? recurrence = null,
        string? reminder = null,
        string? assigneeId = null,
        string? category = null) =>
        new(title, category, null, assigneeId, date, startTime, endTime, null, recurrence, reminder);

    private static ChangeErrandRequest Change(
        Optional<string?> title = default,
        Optional<string?> notes = default,
        Optional<string?> assigneeId = default,
        Optional<string?> date = default,
        Optional<string?> startTime = default,
        Optional<string?> location = default,
        Optional<string?> recurrence = default) =>
        new(title, default, notes, assigneeId, date, startTime, default, location, recurrence, default);

    private Errand AddErrand(ErrandDetails details)
    {
        var errand = Errand.Create(
            _context.GroupId, details, _caller.ObjectId, Now, _store.Groups.Single(g => g.Id == _context.GroupId).TimeZone);
        _store.Errands.Add(errand);
        return errand;
    }

    private CreateErrandHandler NewCreateHandler() =>
        new(_context, _store, _store, Responses, _notifier, new RecordingScheduler(), _store, _time);

    private ChangeErrandHandler NewChangeHandler() =>
        new(_context, _store, _store, Responses, _notifier, new RecordingScheduler(), _store, _time);

    private CompleteErrandHandler NewCompleteHandler() =>
        new(_context, _store, _store, Responses, new RecordingScheduler(), _store, _time);

    private ReopenErrandHandler NewReopenHandler() =>
        new(_context, _store, _store, Responses, new RecordingScheduler(), _store, _time);

    private sealed class RecordingNotifier : IErrandNotifier
    {
        public List<(Errand Errand, Guid By)> Assigned { get; } = [];

        public Task ErrandAssignedAsync(Errand errand, Guid assignedById, CancellationToken cancellationToken)
        {
            Assigned.Add((errand, assignedById));
            return Task.CompletedTask;
        }
    }
}

using Peary.Domain.Common;
using Peary.Domain.Errands;

namespace Peary.UnitTests.Domain;

public class ErrandTests
{
    private static readonly DateTime Now = new(2026, 11, 25, 17, 46, 0, DateTimeKind.Utc);
    private static readonly DateOnly Today = new(2026, 11, 25);
    private static readonly Guid GroupId = Guid.NewGuid();
    private static readonly Guid Ana = Guid.NewGuid();
    private static readonly Guid Luis = Guid.NewGuid();

    private static ErrandDetails Details(
        string title = "Recoger la secadora",
        DateOnly? date = null,
        TimeOnly? startTime = null,
        ErrandRecurrence recurrence = ErrandRecurrence.None,
        ErrandReminder reminder = ErrandReminder.None,
        Guid? assigneeId = null,
        string? notes = null,
        ErrandCategory category = ErrandCategory.Other,
        TimeOnly? endTime = null,
        string? location = null) =>
        new(title, category, notes, assigneeId, date ?? Today, startTime, endTime, location, recurrence, reminder);

    [Fact]
    public void Create_TrimsAndStartsOpen()
    {
        var errand = Errand.Create(
            GroupId, Details(title: "  Dentista  ", notes: "   ", location: "  Clínica  "), Ana, Now);

        Assert.Equal("Dentista", errand.Title);
        Assert.Null(errand.Notes);
        Assert.Equal("Clínica", errand.Location);
        Assert.Equal(Today.Day, errand.DayOfMonth);
        Assert.Equal(ErrandStatus.Open, errand.Status);
        Assert.Equal((Ana, Now, Now), (errand.CreatedById, errand.CreatedAt, errand.UpdatedAt));
    }

    public static TheoryData<ErrandDetails> InvalidDetails => new()
    {
        Details(title: ""),
        Details(title: "   "),
        Details(title: new string('a', Errand.TitleMaxLength + 1)),
        Details(notes: new string('a', Errand.NotesMaxLength + 1)),
        Details(location: new string('a', Errand.LocationMaxLength + 1)),
        Details(date: new DateOnly(1999, 12, 31)),
        Details(date: new DateOnly(2101, 1, 1)),
        Details(endTime: new TimeOnly(18, 0)),
        Details(startTime: new TimeOnly(17, 30), endTime: new TimeOnly(17, 30)),
        Details(startTime: new TimeOnly(17, 30), endTime: new TimeOnly(17, 0)),
        Details(reminder: ErrandReminder.AtStart),
        Details(reminder: ErrandReminder.Minutes30),
        Details(reminder: ErrandReminder.Hour1),
        Details(reminder: ErrandReminder.Hours2),
        Details(startTime: new TimeOnly(17, 30), reminder: (ErrandReminder)99),
        Details(category: (ErrandCategory)99),
        Details(recurrence: (ErrandRecurrence)99),
        Details(assigneeId: Guid.Empty),
    };

    [Theory]
    [MemberData(nameof(InvalidDetails))]
    public void Create_BreakingARule_Throws(ErrandDetails details)
    {
        Assert.Throws<ArgumentException>(() => Errand.Create(GroupId, details, Ana, Now));
    }

    [Fact]
    public void Create_AtTheLimits_Works()
    {
        var errand = Errand.Create(
            GroupId,
            Details(
                title: new string('a', Errand.TitleMaxLength),
                notes: new string('n', Errand.NotesMaxLength),
                location: new string('l', Errand.LocationMaxLength),
                date: Errand.MaxDate,
                startTime: new TimeOnly(0, 0),
                endTime: new TimeOnly(23, 59),
                reminder: ErrandReminder.DayBefore,
                category: ErrandCategory.Health),
            Ana,
            Now,
            "Europe/Madrid");

        Assert.Equal(ErrandReminder.DayBefore, errand.Reminder);
        Assert.Equal(ErrandCategory.Health, errand.Category);
        Assert.Equal(new TimeOnly(23, 59), errand.EndTime);
    }

    [Fact]
    public void Create_AWholeDayErrand_CanBeRemindedTheDayBefore()
    {
        var errand = Errand.Create(GroupId, Details(reminder: ErrandReminder.DayBefore), Ana, Now, "Europe/Madrid");

        Assert.Equal(ErrandReminder.DayBefore, errand.Reminder);
        Assert.NotNull(errand.ReminderAt);
    }

    [Fact]
    public void Complete_AnErrandThatDoesNotRepeat_HasNoNext()
    {
        var errand = Errand.Create(GroupId, Details(), Ana, Now);

        var next = errand.Complete(Luis, Now.AddHours(1), Today);

        Assert.Null(next);
        Assert.Equal((ErrandStatus.Done, Now.AddHours(1), Luis), (errand.Status, errand.CompletedAt, errand.CompletedById));
        Assert.Equal(Now.AddHours(1), errand.UpdatedAt);
    }

    [Fact]
    public void Complete_ARepeatingErrand_CreatesTheNextWithTheSameDetails()
    {
        var details = Details(
            date: new DateOnly(2026, 11, 26),
            startTime: new TimeOnly(17, 30),
            recurrence: ErrandRecurrence.Weekly,
            reminder: ErrandReminder.Minutes30,
            assigneeId: Luis,
            notes: "Bolsa azul",
            category: ErrandCategory.Shopping,
            endTime: new TimeOnly(18, 0),
            location: "Mercadona");
        var errand = Errand.Create(GroupId, details, Ana, Now, "Europe/Madrid");

        var next = errand.Complete(Luis, Now.AddHours(1), Today, "Europe/Madrid")!;

        Assert.Equal(details with { Date = new DateOnly(2026, 12, 3) }, next.Details);
        Assert.Equal(ErrandStatus.Open, next.Status);
        Assert.Equal((GroupId, Ana, Now.AddHours(1)), (next.GroupId, next.CreatedById, next.CreatedAt));
        Assert.Null(next.CompletedAt);
        Assert.NotEqual(errand.Id, next.Id);
        Assert.Equal(next.Id, errand.NextErrandId);
    }

    [Fact]
    public void Complete_AMonthlySeriesOnThe31st_ComesBackToThe31st()
    {
        var errand = Errand.Create(
            GroupId, Details(date: new DateOnly(2027, 1, 31), recurrence: ErrandRecurrence.Monthly), Ana, Now);

        var february = errand.Complete(Ana, Now, Today)!;
        var march = february.Complete(Ana, Now, Today)!;

        Assert.Equal(new DateOnly(2027, 2, 28), february.Date);
        Assert.Equal(new DateOnly(2027, 3, 31), march.Date);
    }

    [Fact]
    public void Change_RecurrenceOnly_StartsTheSeriesFromTheErrandsDay()
    {
        var january = Errand.Create(
            GroupId, Details(date: new DateOnly(2027, 1, 31), recurrence: ErrandRecurrence.Monthly), Ana, Now);
        var february = january.Complete(Ana, Now, Today)!;

        february.Change(Details(date: february.Date, recurrence: ErrandRecurrence.Yearly), Now);
        var next = february.Complete(Ana, Now, Today)!;

        // Not 29 February 2028: the yearly series is on the 28th, the day it had when it became yearly
        Assert.Equal(new DateOnly(2028, 2, 28), next.Date);
    }

    [Fact]
    public void Complete_AYearlySeriesOn29February_FallsOnThe28th_AndComesBackToThe29th()
    {
        var errand = Errand.Create(
            GroupId, Details(date: new DateOnly(2028, 2, 29), recurrence: ErrandRecurrence.Yearly), Ana, Now);

        var dates = new List<DateOnly>();
        var current = errand;
        for (var i = 0; i < 4; i++)
        {
            current = current.Complete(Ana, Now, Today)!;
            dates.Add(current.Date);
        }

        Assert.Equal(
            [new(2029, 2, 28), new(2030, 2, 28), new(2031, 2, 28), new DateOnly(2032, 2, 29)], dates);
    }

    [Fact]
    public void Change_TheDate_StartsTheMonthlySeriesFromTheNewDay()
    {
        var errand = Errand.Create(
            GroupId, Details(date: new DateOnly(2027, 1, 31), recurrence: ErrandRecurrence.Monthly), Ana, Now);
        var february = errand.Complete(Ana, Now, Today)!;

        // Same date: the series keeps its day
        february.Change(february.Details with { Title = "Pagar el alquiler" }, Now);
        Assert.Equal(31, february.DayOfMonth);

        february.Change(february.Details with { Date = new DateOnly(2027, 2, 15) }, Now);
        var march = february.Complete(Ana, Now, Today)!;

        Assert.Equal(new DateOnly(2027, 3, 15), march.Date);
    }

    [Fact]
    public void Complete_AgainAfterReopening_DoesNotCreateASecondNext()
    {
        var errand = Errand.Create(
            GroupId, Details(date: new DateOnly(2026, 11, 26), recurrence: ErrandRecurrence.Daily), Ana, Now);
        var first = errand.Complete(Ana, Now, Today);

        errand.Reopen(Now);
        var second = errand.Complete(Ana, Now, Today);

        Assert.NotNull(first);
        Assert.Null(second);
        Assert.Equal(first.Id, errand.NextErrandId);
    }

    [Fact]
    public void Change_AfterReopening_ToNotRepeat_ForgetsTheNextErrand()
    {
        var errand = Errand.Create(
            GroupId, Details(date: new DateOnly(2026, 11, 26), recurrence: ErrandRecurrence.Daily), Ana, Now);
        errand.Complete(Ana, Now, Today);
        errand.Reopen(Now);

        errand.Change(errand.Details with { Recurrence = ErrandRecurrence.None }, Now);

        Assert.Null(errand.NextErrandId);
        Assert.False(errand.CompletionCreatesNext);
        Assert.Null(errand.Complete(Ana, Now, today: null));
    }

    [Fact]
    public void Change_AfterReopening_TheDateOrRecurrence_StartsAFreshSeries()
    {
        var byDate = Errand.Create(
            GroupId, Details(date: new DateOnly(2026, 11, 26), recurrence: ErrandRecurrence.Daily), Ana, Now);
        var oldNext = byDate.Complete(Ana, Now, Today)!;
        byDate.Reopen(Now);
        byDate.Change(byDate.Details with { Date = new DateOnly(2026, 12, 10) }, Now);

        var byRecurrence = Errand.Create(
            GroupId, Details(date: new DateOnly(2026, 11, 26), recurrence: ErrandRecurrence.Daily), Ana, Now);
        byRecurrence.Complete(Ana, Now, Today);
        byRecurrence.Reopen(Now);
        byRecurrence.Change(byRecurrence.Details with { Recurrence = ErrandRecurrence.Weekly }, Now);

        var freshByDate = byDate.Complete(Ana, Now, Today);
        var freshByRecurrence = byRecurrence.Complete(Ana, Now, Today);

        Assert.NotNull(freshByDate);
        Assert.NotEqual(oldNext.Id, freshByDate.Id);
        Assert.Equal(new DateOnly(2026, 12, 11), freshByDate.Date);
        Assert.Equal(new DateOnly(2026, 12, 3), freshByRecurrence?.Date);
    }

    [Fact]
    public void Change_AfterReopening_SomethingElse_KeepsTheNextErrand()
    {
        var errand = Errand.Create(
            GroupId, Details(date: new DateOnly(2026, 11, 26), recurrence: ErrandRecurrence.Daily), Ana, Now);
        var next = errand.Complete(Ana, Now, Today)!;
        errand.Reopen(Now);

        errand.Change(errand.Details with { Title = "Otra cosa", Notes = "Notas", StartTime = new TimeOnly(9, 0) }, Now);

        Assert.Equal(next.Id, errand.NextErrandId);
        Assert.Null(errand.Complete(Ana, Now, today: null));
    }

    [Fact]
    public void Complete_CreatingTheNext_NeedsToday()
    {
        var errand = Errand.Create(
            GroupId, Details(date: new DateOnly(2026, 11, 26), recurrence: ErrandRecurrence.Daily), Ana, Now);

        Assert.True(errand.CompletionCreatesNext);
        Assert.Throws<ArgumentNullException>(() => errand.Complete(Ana, Now, today: null));
        Assert.False(errand.IsDone);
    }

    [Fact]
    public void Complete_TwiceOrReopen_AnOpenErrand_IsABusinessRuleError()
    {
        var errand = Errand.Create(GroupId, Details(), Ana, Now);
        Assert.Throws<DomainException>(() => errand.Reopen(Now));

        errand.Complete(Ana, Now, Today);

        Assert.Throws<DomainException>(() => errand.Complete(Ana, Now, Today));
    }

    [Fact]
    public void Reopen_ClearsTheCompletion()
    {
        var errand = Errand.Create(GroupId, Details(), Ana, Now);
        errand.Complete(Luis, Now, Today);

        errand.Reopen(Now.AddMinutes(5));

        Assert.Equal(ErrandStatus.Open, errand.Status);
        Assert.Null(errand.CompletedAt);
        Assert.Null(errand.CompletedById);
        Assert.Equal(Now.AddMinutes(5), errand.UpdatedAt);
    }

    [Fact]
    public void Change_ADoneErrand_IsABusinessRuleError()
    {
        var errand = Errand.Create(GroupId, Details(), Ana, Now);
        errand.Complete(Ana, Now, Today);

        Assert.Throws<DomainException>(() => errand.Change(Details(title: "Otra cosa"), Now));
    }

    [Fact]
    public void Unassign_ClearsTheAssignee_EvenOnADoneErrand()
    {
        var errand = Errand.Create(GroupId, Details(assigneeId: Luis), Ana, Now);
        errand.Complete(Luis, Now, Today);

        errand.Unassign(Now.AddDays(1));

        Assert.Null(errand.AssigneeId);
        Assert.Equal(Luis, errand.CompletedById);
    }
}

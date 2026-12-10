using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Peary.Api.Tests.Infrastructure;
using Peary.Application.Common;
using Peary.Application.Groups;
using Peary.Application.Reminders;
using Peary.Domain.Errands;
using Peary.Infrastructure.Persistence;

namespace Peary.Api.Tests;

/// <summary>The reminders' columns, marks and lists against a real SQL Server (ADR 0005).</summary>
[Collection(ApiCollection.Name)]
public class ReminderPersistenceTests(PearyApiFactory factory)
{
    private static readonly DateTime At = new(2090, 6, 1, 14, 30, 0, DateTimeKind.Utc);

    [Fact]
    public async Task TheApi_KeepsTheInstant_AndMovesItWithTheGroupsZone()
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();
        var errand = await CreateErrandAsync(ana, group);
        var wholeDay = await ana.CreateErrandAsync(
            group, new { title = "Cumpleaños", date = "2090-06-02", reminder = "dayBefore" });
        Assert.Equal(At, (await ErrandAsync(errand.Id)).ReminderAt);
        // 20:00 the day before, in Madrid's summer (+2)
        var evening = new DateTime(2090, 6, 1, 18, 0, 0, DateTimeKind.Utc);
        Assert.Equal(evening, (await ErrandAsync(wholeDay.ErrandId)).ReminderAt);
        // ADR 0002: not another group's, even of the same person
        var other = await ana.CreateGroupAsync("Otra");
        var otherErrand = await CreateErrandAsync(ana, other);

        var response = await ana.Client.PatchAsJsonAsync(
            $"/api/groups/{group.GroupId}", new { timeZone = "Atlantic/Canary" });

        response.EnsureSuccessStatusCode();
        Assert.Equal(At.AddHours(1), (await ErrandAsync(errand.Id)).ReminderAt);
        Assert.Equal(evening.AddHours(1), (await ErrandAsync(wholeDay.ErrandId)).ReminderAt);
        Assert.Equal(At, (await ErrandAsync(otherErrand.Id)).ReminderAt);
    }

    [Fact]
    public async Task WhatAChangeOfZoneMoves_IsTheGroups_Open_WithReminder_FromADateOn()
    {
        var ana = factory.CreateUser();
        var (group, other) = (await ana.CreateGroupAsync(), await ana.CreateGroupAsync("Otra"));
        var errand = await CreateErrandAsync(ana, group);
        await CreateErrandAsync(ana, other);
        await ana.CompleteErrandAsync(group, (await CreateErrandAsync(ana, group)).Id);
        await ana.CreateErrandAsync(group, new { title = "Sin aviso", date = "2090-06-01" });
        var day = new DateOnly(2090, 6, 1);
        await using var scope = factory.Services.CreateAsyncScope();
        var errands = scope.ServiceProvider.GetRequiredService<IErrandRepository>();

        Assert.Equal(
            [errand.Id], (await errands.ListOpenWithReminderAsync(group.GroupId, day, default)).Select(t => t.Id));
        Assert.Empty(await errands.ListOpenWithReminderAsync(group.GroupId, day.AddDays(1), default));
    }

    // With the group saved too, the zone can't change between reading it and saving (PearyDbContext)
    [Theory]
    [InlineData("create")]
    [InlineData("change")]
    [InlineData("complete")]
    [InlineData("reopen")]
    public async Task EverySaveThatSetsAReminder_SavesTheGroupsVersion(string change)
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();
        var errand = await ana.CreateErrandAsync(group, new
        {
            title = "Dentista", date = "2090-06-01", startTime = "17:30", reminder = "hour1", recurrence = "weekly",
        });
        if (change == "reopen")
        {
            await ana.CompleteErrandAsync(group, errand.ErrandId);
        }

        var before = await GroupVersionAsync(group);
        var path = $"/api/groups/{group.GroupId}";
        switch (change)
        {
            case "create":
                await CreateErrandAsync(ana, group);
                break;
            case "change":
                await MoveAsync(ana, group, new Reminder(group.GroupId, errand.ErrandId, At), "startTime");
                break;
            case "complete":
                await ana.CompleteErrandAsync(group, errand.ErrandId);
                break;
            default:
                (await ana.Client.PostAsync($"{path}/errands/{errand.ErrandId}/reopen", null)).EnsureSuccessStatusCode();
                break;
        }

        Assert.NotEqual(before, await GroupVersionAsync(group));
    }

    [Fact]
    public async Task AMark_DoesNotMakeTheSaveOfSomeoneWhoReadTheRowBeforeFail()
    {
        var (_, _, reminder) = await NewReminderAsync();
        await using var scope = factory.Services.CreateAsyncScope();
        var db = scope.ServiceProvider.GetRequiredService<PearyDbContext>();
        var errand = await db.Errands.SingleAsync(t => t.Id == reminder.ErrandId);

        await WithRemindersAsync(r => r.MarkScheduledAsync(reminder, default));
        await WithRemindersAsync(r => r.MarkSentAsync(reminder, default));
        errand.Change(errand.Details with { Title = "Otra" }, DateTime.UtcNow, "Europe/Madrid");
        await db.SaveChangesAsync();

        // And the save didn't undo them
        Assert.Equal(("Otra", At, At, At), await RowAsync(reminder));
    }

    [Fact]
    public async Task AMarkOfAnOldInstant_OrOfAnotherGroup_DoesNothing()
    {
        var (ana, group, reminder) = await NewReminderAsync();
        var old = reminder with { At = At.AddHours(-1) };
        var elsewhere = reminder with { GroupId = (await ana.CreateGroupAsync("Otra")).GroupId };

        foreach (var wrong in new[] { old, elsewhere })
        {
            await WithRemindersAsync(r => r.MarkScheduledAsync(wrong, default));
            await WithRemindersAsync(r => r.MarkSentAsync(wrong, default));
        }

        var row = await RowAsync(reminder);
        Assert.Equal((At, null, null), (row.At, row.ScheduledFor, row.SentFor));
        Assert.NotEqual(elsewhere.GroupId, group.GroupId);
    }

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public async Task TwoMembersChangingTheSameRow_DoNotSaveAMix(bool synchronously)
    {
        var (_, _, reminder) = await NewReminderAsync();
        await using var first = factory.Services.CreateAsyncScope();
        await using var second = factory.Services.CreateAsyncScope();
        var (db1, db2) = (
            first.ServiceProvider.GetRequiredService<PearyDbContext>(),
            second.ServiceProvider.GetRequiredService<PearyDbContext>());
        var errand1 = await db1.Errands.SingleAsync(t => t.Id == reminder.ErrandId);
        var errand2 = await db2.Errands.SingleAsync(t => t.Id == reminder.ErrandId);

        errand1.Change(errand1.Details with { StartTime = new TimeOnly(17, 0) }, DateTime.UtcNow, "Europe/Madrid");
        if (synchronously)
        {
            db1.SaveChanges();
        }
        else
        {
            await db1.SaveChangesAsync();
        }

        errand2.Change(errand2.Details with { Reminder = ErrandReminder.AtStart }, DateTime.UtcNow, "Europe/Madrid");

        await Assert.ThrowsAsync<SaveConflictException>(() => ((IUnitOfWork)db2).SaveChangesAsync(default));
    }

    // The changed ones get their first reminder, so the change of zone didn't touch them: it's the group that conflicts
    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public async Task AReminderSavedWhileTheGroupsZoneChanges_Conflicts(bool added)
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();
        var errand = Errand.Create(group.GroupId, Dentist(ErrandReminder.None), ana.Id, DateTime.UtcNow);
        await factory.WithDbAsync(async other =>
        {
            other.Add(errand);
            await other.SaveChangesAsync();
        });
        await using var scope = factory.Services.CreateAsyncScope();
        var db = scope.ServiceProvider.GetRequiredService<PearyDbContext>();
        var loaded = await db.Groups.SingleAsync(g => g.Id == group.GroupId);

        var response = await ana.Client.PatchAsJsonAsync(
            $"/api/groups/{group.GroupId}", new { timeZone = "Atlantic/Canary" });
        response.EnsureSuccessStatusCode();
        if (added)
        {
            db.Add(Errand.Create(group.GroupId, Dentist(ErrandReminder.Hour1), ana.Id, DateTime.UtcNow, loaded.TimeZone));
        }
        else
        {
            (await db.Errands.SingleAsync(t => t.Id == errand.Id))
                .Change(Dentist(ErrandReminder.Hour1), DateTime.UtcNow, loaded.TimeZone);
        }

        await Assert.ThrowsAsync<SaveConflictException>(() => ((IUnitOfWork)db).SaveChangesAsync(default));
    }

    [Fact]
    public async Task TheUnscheduled_AreTheFutureOnesNotInTheQueue_ByPages()
    {
        var (ana, group, first) = await NewReminderAsync();
        var second = await CreateErrandAsync(ana, group);
        var ids = new[] { first.ErrandId, second.Id };

        Assert.Equal(ids.Order(), (await UnscheduledAsync(At.AddMinutes(-1))).Where(ids.Contains).Order());
        // It isn't in the future anymore
        Assert.DoesNotContain(first.ErrandId, await UnscheduledAsync(At));

        await WithRemindersAsync(r => r.MarkScheduledAsync(first, default));
        Assert.Equal([second.Id], (await UnscheduledAsync(At.AddMinutes(-1))).Where(ids.Contains));

        // Moved: the one in the queue is an old one
        await MoveAsync(ana, group, first);
        Assert.Equal(ids.Order(), (await UnscheduledAsync(At.AddMinutes(-1))).Where(ids.Contains).Order());
    }

    [Fact]
    public async Task ADoneErrand_IsNotListed()
    {
        var (ana, group, reminder) = await NewReminderAsync();

        await ana.CompleteErrandAsync(group, reminder.ErrandId);

        Assert.DoesNotContain(reminder.ErrandId, await UnscheduledAsync(At.AddMinutes(-1)));
        Assert.DoesNotContain(await UncomputedAsync(), r => r.ErrandId == reminder.ErrandId);
    }

    [Fact]
    public async Task AConvertedRow_GetsItsInstant_OnlyIfItIsStillTheSame()
    {
        var (_, _, reminder) = await NewReminderAsync();
        await ForgetInstantAsync(reminder);

        var row = Assert.Single(await UncomputedAsync(), r => r.ErrandId == reminder.ErrandId);
        Assert.Equal(
            new UncomputedReminder(
                reminder.GroupId, reminder.ErrandId, new DateOnly(2090, 6, 1), new TimeOnly(17, 30),
                ErrandReminder.Hour1, "Europe/Madrid"),
            row);

        await WithRemindersAsync(r => r.SetComputedAsync(row with { Reminder = ErrandReminder.AtStart }, At, default));
        await WithRemindersAsync(r => r.SetComputedAsync(row with { TimeZone = "Atlantic/Canary" }, At, default));
        await WithRemindersAsync(r => r.SetComputedAsync(row with { GroupId = Guid.NewGuid() }, At, default));
        await WithRemindersAsync(r => r.SetComputedAsync(row with { Date = row.Date.AddDays(1) }, At, default));
        await WithRemindersAsync(
            r => r.SetComputedAsync(row with { StartTime = row.StartTime!.Value.AddHours(1) }, At, default));
        await WithRemindersAsync(r => r.SetComputedAsync(row with { StartTime = null }, At, default));
        Assert.Null((await RowAsync(reminder)).At);

        await WithRemindersAsync(r => r.SetComputedAsync(row, At, default));
        Assert.Equal(At, (await RowAsync(reminder)).At);

        await WithRemindersAsync(r => r.SetComputedAsync(row, At.AddHours(1), default));
        Assert.Equal(At, (await RowAsync(reminder)).At);
    }

    [Fact]
    public async Task AWholeDayConvertedRow_IsListedWithoutATime()
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();
        factory.Reminders.Behaviours[group.GroupId] = () => throw new TimeoutException();
        var created = await ana.CreateErrandAsync(
            group, new { title = "Cumpleaños", date = "2090-06-01", reminder = "dayBefore" });
        var reminder = new Reminder(group.GroupId, created.ErrandId, At);
        await ForgetInstantAsync(reminder);

        var row = Assert.Single(await UncomputedAsync(), r => r.ErrandId == reminder.ErrandId);
        await WithRemindersAsync(r => r.SetComputedAsync(row, At, default));

        Assert.Equal((null, ErrandReminder.DayBefore), (row.StartTime, row.Reminder));
        Assert.Equal(At, (await RowAsync(reminder)).At);
    }

    [Fact]
    public async Task AnErrandDoneSinceItWasRead_GetsNoInstant()
    {
        var (ana, group, reminder) = await NewReminderAsync();
        await ForgetInstantAsync(reminder);
        var row = Assert.Single(await UncomputedAsync(), r => r.ErrandId == reminder.ErrandId);

        await ana.CompleteErrandAsync(group, reminder.ErrandId);
        await WithRemindersAsync(r => r.SetComputedAsync(row, At, default));

        Assert.Null((await RowAsync(reminder)).At);
    }

    [Fact]
    public async Task TheUncomputed_AreFromADateOn()
    {
        var (_, _, reminder) = await NewReminderAsync();
        await ForgetInstantAsync(reminder);

        Assert.Contains(await UncomputedAsync(new DateOnly(2090, 6, 1)), r => r.ErrandId == reminder.ErrandId);
        Assert.DoesNotContain(await UncomputedAsync(new DateOnly(2090, 6, 2)), r => r.ErrandId == reminder.ErrandId);
    }

    // It would save the row with its reminder removed and the instant kept
    [Fact]
    public async Task SettingTheInstant_MakesTheSaveOfSomeoneWhoReadItWithoutOneConflict()
    {
        var (_, _, reminder) = await NewReminderAsync();
        await ForgetInstantAsync(reminder);
        var row = Assert.Single(await UncomputedAsync(), r => r.ErrandId == reminder.ErrandId);
        await using var scope = factory.Services.CreateAsyncScope();
        var db = scope.ServiceProvider.GetRequiredService<PearyDbContext>();
        var errand = await db.Errands.SingleAsync(t => t.Id == reminder.ErrandId);

        await WithRemindersAsync(r => r.SetComputedAsync(row, At, default));
        errand.Change(errand.Details with { Reminder = ErrandReminder.None }, DateTime.UtcNow);

        await Assert.ThrowsAsync<SaveConflictException>(() => ((IUnitOfWork)db).SaveChangesAsync(default));
    }

    private static ErrandDetails Dentist(ErrandReminder reminder) => new(
        "Dentista", ErrandCategory.Health, null, null, new DateOnly(2090, 6, 1), new TimeOnly(17, 30), null, null,
        ErrandRecurrence.None, reminder);

    private async Task<(TestUser Ana, GroupResponse Group, Reminder Reminder)> NewReminderAsync()
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();
        // Nothing but the test marks its rows
        factory.Reminders.Behaviours[group.GroupId] = () => throw new TimeoutException();
        var created = await CreateErrandAsync(ana, group);
        return (ana, group, new Reminder(group.GroupId, created.Id, At));
    }

    private static async Task<(Guid Id, string Title)> CreateErrandAsync(TestUser user, GroupResponse group)
    {
        var errand = await user.CreateErrandAsync(
            group, new { title = "Dentista", date = "2090-06-01", startTime = "17:30", reminder = "hour1" });
        return (errand.ErrandId, errand.Title);
    }

    private Task<byte[]> GroupVersionAsync(GroupResponse group) => factory.WithDbAsync(async db =>
        (byte[])db.Entry(await db.Groups.SingleAsync(g => g.Id == group.GroupId))
            .Properties.Single(p => p.Metadata.IsConcurrencyToken).CurrentValue!);

    private static async Task MoveAsync(
        TestUser user, GroupResponse group, Reminder reminder, string field = "reminder")
    {
        var response = await user.Client.PatchAsJsonAsync(
            $"/api/groups/{group.GroupId}/errands/{reminder.ErrandId}",
            new Dictionary<string, object> { [field] = field == "reminder" ? "minutes30" : "17:00" });
        response.EnsureSuccessStatusCode();
    }

    private Task ForgetInstantAsync(Reminder reminder) => factory.WithDbAsync(db =>
        db.Errands.Where(t => t.Id == reminder.ErrandId)
            .ExecuteUpdateAsync(s => s.SetProperty(t => t.ReminderAt, (DateTime?)null)));

    private async Task<(string Title, DateTime? At, DateTime? ScheduledFor, DateTime? SentFor)> RowAsync(Reminder reminder)
    {
        var errand = await ErrandAsync(reminder.ErrandId);
        return (errand.Title, errand.ReminderAt, errand.ReminderScheduledFor, errand.ReminderSentFor);
    }

    private Task<Errand> ErrandAsync(Guid id) => factory.WithDbAsync(db => db.Errands.SingleAsync(t => t.Id == id));

    private async Task WithRemindersAsync(Func<IReminderRepository, Task> action)
    {
        await using var scope = factory.Services.CreateAsyncScope();
        await action(scope.ServiceProvider.GetRequiredService<IReminderRepository>());
    }

    // Two at a time, to go through the pages: every test shares the database
    private async Task<List<Guid>> UnscheduledAsync(DateTime now)
    {
        await using var scope = factory.Services.CreateAsyncScope();
        var reminders = scope.ServiceProvider.GetRequiredService<IReminderRepository>();
        List<Reminder> all = [];
        while (true)
        {
            var page = await reminders.ListUnscheduledAsync(now, all.LastOrDefault(), 2, default);
            all.AddRange(page);
            if (page.Count < 2)
            {
                Assert.Equal(all.Count, all.Distinct().Count());
                return [.. all.Select(r => r.ErrandId)];
            }
        }
    }

    private async Task<List<UncomputedReminder>> UncomputedAsync(DateOnly? from = null)
    {
        await using var scope = factory.Services.CreateAsyncScope();
        var reminders = scope.ServiceProvider.GetRequiredService<IReminderRepository>();
        List<UncomputedReminder> all = [];
        while (true)
        {
            var page = await reminders.ListUncomputedAsync(
                from ?? new DateOnly(2090, 5, 31), all.LastOrDefault()?.ErrandId, 2, default);
            all.AddRange(page);
            if (page.Count < 2)
            {
                Assert.Equal(all.Count, all.Distinct().Count());
                return all;
            }
        }
    }
}

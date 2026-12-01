using System.Net.Http.Json;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;
using Microsoft.Extensions.DependencyInjection;
using Peary.Api.Tests.Infrastructure;
using Peary.Application.Common;
using Peary.Application.Events;
using Peary.Application.Groups;
using Peary.Application.Reminders;
using Peary.Domain.Events;
using Peary.Domain.Tasks;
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
        var task = await CreateTaskAsync(ana, group);
        var calendarEvent = await CreateEventAsync(ana, group);
        Assert.Equal(At, (await TaskAsync(task.Id)).ReminderAt);
        Assert.Equal(At, (await EventAsync(calendarEvent.Id)).ReminderAt);

        var response = await ana.Client.PatchAsJsonAsync(
            $"/api/groups/{group.GroupId}", new { timeZone = "Atlantic/Canary" });

        response.EnsureSuccessStatusCode();
        Assert.Equal(At.AddHours(1), (await TaskAsync(task.Id)).ReminderAt);
        Assert.Equal(At.AddHours(1), (await EventAsync(calendarEvent.Id)).ReminderAt);
    }

    [Theory]
    [InlineData(ReminderKind.Task)]
    [InlineData(ReminderKind.Event)]
    public async Task AMark_DoesNotMakeTheSaveOfSomeoneWhoReadTheRowBeforeFail(ReminderKind kind)
    {
        var (_, _, reminder) = await NewReminderAsync(kind);
        await using var scope = factory.Services.CreateAsyncScope();
        var db = scope.ServiceProvider.GetRequiredService<PearyDbContext>();
        var task = await db.Tasks.FirstOrDefaultAsync(t => t.Id == reminder.ItemId);
        var calendarEvent = await db.Events.FirstOrDefaultAsync(e => e.Id == reminder.ItemId);

        await WithRemindersAsync(r => r.MarkScheduledAsync(reminder, default));
        await WithRemindersAsync(r => r.MarkSentAsync(reminder, default));
        task?.Change(task.Details with { Title = "Otra" }, DateTime.UtcNow, "Europe/Madrid");
        calendarEvent?.Change(calendarEvent.Details with { Title = "Otra" }, DateTime.UtcNow, "Europe/Madrid");
        await db.SaveChangesAsync();

        // And the save didn't undo them
        Assert.Equal(("Otra", At, At, At), await RowAsync(reminder));
    }

    [Theory]
    [InlineData(ReminderKind.Task)]
    [InlineData(ReminderKind.Event)]
    public async Task AMarkOfAnOldInstant_OrOfAnotherGroup_DoesNothing(ReminderKind kind)
    {
        var (ana, group, reminder) = await NewReminderAsync(kind);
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

    [Fact]
    public async Task TwoMembersChangingTheSameEvent_DoNotSaveAMix()
    {
        var (_, _, reminder) = await NewReminderAsync(ReminderKind.Event);
        await using var first = factory.Services.CreateAsyncScope();
        await using var second = factory.Services.CreateAsyncScope();
        var (db1, db2) = (
            first.ServiceProvider.GetRequiredService<PearyDbContext>(),
            second.ServiceProvider.GetRequiredService<PearyDbContext>());
        var one = await db1.Events.SingleAsync(e => e.Id == reminder.ItemId);
        var two = await db2.Events.SingleAsync(e => e.Id == reminder.ItemId);

        one.Change(one.Details with { StartTime = new TimeOnly(17, 0) }, DateTime.UtcNow, "Europe/Madrid");
        await db1.SaveChangesAsync();
        two.Change(two.Details with { ReminderMinutesBefore = 0 }, DateTime.UtcNow, "Europe/Madrid");

        await Assert.ThrowsAsync<SaveConflictException>(() => ((IUnitOfWork)db2).SaveChangesAsync(default));
    }

    [Fact]
    public async Task AReminderSavedWhileTheGroupsZoneChanges_Conflicts()
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();
        await using var scope = factory.Services.CreateAsyncScope();
        var db = scope.ServiceProvider.GetRequiredService<PearyDbContext>();
        var loaded = await db.Groups.SingleAsync(g => g.Id == group.GroupId);

        var response = await ana.Client.PatchAsJsonAsync(
            $"/api/groups/{group.GroupId}", new { timeZone = "Atlantic/Canary" });
        response.EnsureSuccessStatusCode();
        db.Add(TaskItem.Create(group.GroupId, Dentist(60), ana.Id, DateTime.UtcNow, loaded.TimeZone));

        await Assert.ThrowsAsync<SaveConflictException>(() => ((IUnitOfWork)db).SaveChangesAsync(default));
    }

    [Theory]
    [InlineData(ReminderKind.Task)]
    [InlineData(ReminderKind.Event)]
    public async Task TheUnscheduled_AreTheFutureOnesNotInTheQueue_ByPages(ReminderKind kind)
    {
        var (ana, group, first) = await NewReminderAsync(kind);
        var second = kind == ReminderKind.Task
            ? await CreateTaskAsync(ana, group)
            : await CreateEventAsync(ana, group);
        var ids = new[] { first.ItemId, second.Id };

        Assert.Equal(ids.Order(), (await UnscheduledAsync(kind, At.AddMinutes(-1))).Where(ids.Contains).Order());
        // It isn't in the future anymore
        Assert.DoesNotContain(first.ItemId, await UnscheduledAsync(kind, At));

        await WithRemindersAsync(r => r.MarkScheduledAsync(first, default));
        Assert.Equal([second.Id], (await UnscheduledAsync(kind, At.AddMinutes(-1))).Where(ids.Contains));

        // Moved: the one in the queue is an old one
        await MoveAsync(ana, group, first);
        Assert.Equal(ids.Order(), (await UnscheduledAsync(kind, At.AddMinutes(-1))).Where(ids.Contains).Order());
    }

    [Fact]
    public async Task ADoneTask_IsNotListed()
    {
        var (ana, group, reminder) = await NewReminderAsync(ReminderKind.Task);

        await ana.CompleteTaskAsync(group, reminder.ItemId);

        Assert.DoesNotContain(reminder.ItemId, await UnscheduledAsync(ReminderKind.Task, At.AddMinutes(-1)));
        Assert.DoesNotContain(await UncomputedAsync(ReminderKind.Task), r => r.ItemId == reminder.ItemId);
    }

    [Theory]
    [InlineData(ReminderKind.Task)]
    [InlineData(ReminderKind.Event)]
    public async Task ARowFromBeforeReminders_GetsItsInstant_OnlyIfItIsStillTheSame(ReminderKind kind)
    {
        var (_, _, reminder) = await NewReminderAsync(kind);
        await ForgetInstantAsync(reminder);

        var row = Assert.Single(await UncomputedAsync(kind), r => r.ItemId == reminder.ItemId);
        Assert.Equal(
            new UncomputedReminder(
                kind, reminder.GroupId, reminder.ItemId, new DateOnly(2090, 6, 1), new TimeOnly(17, 30), 60,
                "Europe/Madrid"),
            row);

        await WithRemindersAsync(r => r.SetComputedAsync(row with { MinutesBefore = 0 }, At, default));
        await WithRemindersAsync(r => r.SetComputedAsync(row with { TimeZone = "Atlantic/Canary" }, At, default));
        await WithRemindersAsync(r => r.SetComputedAsync(row with { GroupId = Guid.NewGuid() }, At, default));
        Assert.Null((await RowAsync(reminder)).At);

        await WithRemindersAsync(r => r.SetComputedAsync(row, At, default));
        Assert.Equal(At, (await RowAsync(reminder)).At);

        await WithRemindersAsync(r => r.SetComputedAsync(row, At.AddHours(1), default));
        Assert.Equal(At, (await RowAsync(reminder)).At);
    }

    // It would save the row with its reminder removed and the instant kept
    [Theory]
    [InlineData(ReminderKind.Task)]
    [InlineData(ReminderKind.Event)]
    public async Task SettingTheInstant_MakesTheSaveOfSomeoneWhoReadItWithoutOneConflict(ReminderKind kind)
    {
        var (_, _, reminder) = await NewReminderAsync(kind);
        await ForgetInstantAsync(reminder);
        var row = Assert.Single(await UncomputedAsync(kind), r => r.ItemId == reminder.ItemId);
        await using var scope = factory.Services.CreateAsyncScope();
        var db = scope.ServiceProvider.GetRequiredService<PearyDbContext>();
        var task = await db.Tasks.FirstOrDefaultAsync(t => t.Id == reminder.ItemId);
        var calendarEvent = await db.Events.FirstOrDefaultAsync(e => e.Id == reminder.ItemId);

        await WithRemindersAsync(r => r.SetComputedAsync(row, At, default));
        task?.Change(task.Details with { ReminderMinutesBefore = null }, DateTime.UtcNow);
        calendarEvent?.Change(calendarEvent.Details with { ReminderMinutesBefore = null }, DateTime.UtcNow);

        await Assert.ThrowsAsync<SaveConflictException>(() => ((IUnitOfWork)db).SaveChangesAsync(default));
    }

    [Fact]
    public async Task TheMigration_KeepsTheTasksThereWere_AndTheyCanBeSaved()
    {
        var connection = await factory.WithDbAsync(db => Task.FromResult(db.Database.GetConnectionString()!));
        connection = new Microsoft.Data.SqlClient.SqlConnectionStringBuilder(connection)
        {
            InitialCatalog = $"migration-{Guid.NewGuid():N}",
        }.ConnectionString;
        await using var db = new PearyDbContext(
            new DbContextOptionsBuilder<PearyDbContext>().UseSqlServer(connection).Options);
        var migrator = db.GetService<IMigrator>();
        await migrator.MigrateAsync("AddCalendar");
        var (user, group, id) = (Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid());
        await db.Database.ExecuteSqlAsync($"""
            INSERT Users (Id, Name, Email, CreatedAt) VALUES ({user}, 'Ana', 'ana@example.com', SYSUTCDATETIME());
            INSERT Groups (Id, Name, TimeZone, CreatedAt) VALUES ({group}, 'Casa', 'Europe/Madrid', SYSUTCDATETIME());
            INSERT Tasks (Id, GroupId, Title, DueDate, DueTime, Recurrence, ReminderMinutesBefore, Status, CreatedById, CreatedAt, UpdatedAt)
            VALUES ({id}, {group}, 'Dentista', '2090-06-01', '17:30', 'None', 60, 'Open', {user}, SYSUTCDATETIME(), SYSUTCDATETIME());
            """);

        await migrator.MigrateAsync();

        var task = await db.Tasks.SingleAsync();
        Assert.Null(task.ReminderAt);
        task.Change(task.Details with { Title = "Otra" }, DateTime.UtcNow, "Europe/Madrid");
        await db.SaveChangesAsync();
        Assert.Equal(At, (await db.Tasks.AsNoTracking().SingleAsync()).ReminderAt);

        await migrator.MigrateAsync("AddCalendar");
        await db.Database.EnsureDeletedAsync();
    }

    private static TaskDetails Dentist(int? reminder) => new(
        "Dentista", null, null, new DateOnly(2090, 6, 1), new TimeOnly(17, 30), TaskRecurrence.None, reminder);

    private async Task<(TestUser Ana, GroupResponse Group, Reminder Reminder)> NewReminderAsync(ReminderKind kind)
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();
        // Nothing but the test marks its rows
        factory.Reminders.Behaviours[group.GroupId] = () => throw new TimeoutException();
        var created = kind == ReminderKind.Task ? await CreateTaskAsync(ana, group) : await CreateEventAsync(ana, group);
        return (ana, group, new Reminder(kind, group.GroupId, created.Id, At));
    }

    private static async Task<(Guid Id, string Title)> CreateTaskAsync(TestUser user, GroupResponse group)
    {
        var task = await user.CreateTaskAsync(
            group, new { title = "Dentista", dueDate = "2090-06-01", dueTime = "17:30", reminderMinutesBefore = 60 });
        return (task.TaskId, task.Title);
    }

    private static async Task<(Guid Id, string Title)> CreateEventAsync(TestUser user, GroupResponse group)
    {
        var response = await user.Client.PostAsJsonAsync(
            $"/api/groups/{group.GroupId}/events",
            new
            {
                title = "Tutoría",
                startDate = "2090-06-01",
                startTime = "17:30",
                endTime = "18:00",
                reminderMinutesBefore = 60,
            });
        response.EnsureSuccessStatusCode();
        var created = (await response.Content.ReadFromJsonAsync<EventResponse>())!;
        return (created.EventId, created.Title);
    }

    private static async Task MoveAsync(TestUser user, GroupResponse group, Reminder reminder)
    {
        var path = reminder.Kind == ReminderKind.Task ? "tasks" : "events";
        var response = await user.Client.PatchAsJsonAsync(
            $"/api/groups/{group.GroupId}/{path}/{reminder.ItemId}", new { reminderMinutesBefore = 30 });
        response.EnsureSuccessStatusCode();
    }

    private Task ForgetInstantAsync(Reminder reminder) => factory.WithDbAsync(async db =>
    {
        await db.Tasks.Where(t => t.Id == reminder.ItemId)
            .ExecuteUpdateAsync(s => s.SetProperty(t => t.ReminderAt, (DateTime?)null));
        await db.Events.Where(e => e.Id == reminder.ItemId)
            .ExecuteUpdateAsync(s => s.SetProperty(e => e.ReminderAt, (DateTime?)null));
    });

    private async Task<(string Title, DateTime? At, DateTime? ScheduledFor, DateTime? SentFor)> RowAsync(Reminder reminder)
    {
        if (reminder.Kind == ReminderKind.Task)
        {
            var task = await TaskAsync(reminder.ItemId);
            return (task.Title, task.ReminderAt, task.ReminderScheduledFor, task.ReminderSentFor);
        }

        var calendarEvent = await EventAsync(reminder.ItemId);
        return (
            calendarEvent.Title, calendarEvent.ReminderAt, calendarEvent.ReminderScheduledFor,
            calendarEvent.ReminderSentFor);
    }

    private Task<TaskItem> TaskAsync(Guid id) => factory.WithDbAsync(db => db.Tasks.SingleAsync(t => t.Id == id));

    private Task<CalendarEvent> EventAsync(Guid id) =>
        factory.WithDbAsync(db => db.Events.SingleAsync(e => e.Id == id));

    private async Task WithRemindersAsync(Func<IReminderRepository, Task> action)
    {
        await using var scope = factory.Services.CreateAsyncScope();
        await action(scope.ServiceProvider.GetRequiredService<IReminderRepository>());
    }

    // Two at a time, to go through the pages: every test shares the database
    private async Task<List<Guid>> UnscheduledAsync(ReminderKind kind, DateTime now)
    {
        await using var scope = factory.Services.CreateAsyncScope();
        var reminders = scope.ServiceProvider.GetRequiredService<IReminderRepository>();
        List<Reminder> all = [];
        while (true)
        {
            var page = await reminders.ListUnscheduledAsync(kind, now, all.LastOrDefault(), 2, default);
            all.AddRange(page);
            if (page.Count < 2)
            {
                Assert.Equal(all.Count, all.Distinct().Count());
                return [.. all.Select(r => r.ItemId)];
            }
        }
    }

    private async Task<List<UncomputedReminder>> UncomputedAsync(ReminderKind kind)
    {
        await using var scope = factory.Services.CreateAsyncScope();
        var reminders = scope.ServiceProvider.GetRequiredService<IReminderRepository>();
        List<UncomputedReminder> all = [];
        while (true)
        {
            var page = await reminders.ListUncomputedAsync(
                kind, new DateOnly(2090, 5, 31), all.LastOrDefault()?.ItemId, 2, default);
            all.AddRange(page);
            if (page.Count < 2)
            {
                Assert.Equal(all.Count, all.Distinct().Count());
                return all;
            }
        }
    }
}

using System.Net;
using System.Net.Http.Json;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Time.Testing;
using Peary.Api.Tests.Infrastructure;
using Peary.Application.Reminders;
using Peary.Application.Tasks;
using Peary.Infrastructure.BackgroundJobs;

namespace Peary.Api.Tests;

[Collection(ApiCollection.Name)]
public class RemindersRepairTests(PearyApiFactory factory)
{
    private static readonly object Dentist = new
    {
        title = "Dentista", dueDate = "2090-06-01", dueTime = "17:30", reminderMinutesBefore = 60,
    };

    [Fact]
    public async Task ARequest_SchedulesItsReminder_AndMarksIt()
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();

        var task = await ana.CreateTaskAsync(group, Dentist);

        var reminder = Assert.Single(factory.Reminders.ScheduledFor(task.TaskId));
        Assert.Equal((group.GroupId, reminder.At), (reminder.GroupId, await ScheduledForAsync(task.TaskId)));
    }

    [Fact]
    public async Task AQueueThatIsDown_StillAnswers201_AndSavesTheTaskOnce()
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();
        factory.Reminders.Behaviours[group.GroupId] = () => throw new TimeoutException();

        var response = await ana.Client.PostAsJsonAsync($"/api/groups/{group.GroupId}/tasks", Dentist);

        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        var task = Assert.Single((await ana.ListTasksAsync(group)).Items);
        Assert.Null(await ScheduledForAsync(task.TaskId));
    }

    [Fact]
    public async Task Repairer_RunsAtStartup_AndThenEveryDay()
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();
        var old = await ana.CreateTaskAsync(group, Dentist);
        var second = await ana.CreateTaskAsync(group, Dentist);
        // The first is from before reminders were sent
        await ForgetAsync(old, instantToo: true);
        var time = new FakeTimeProvider(DateTimeOffset.UtcNow);
        using var repairer = new RemindersRepairer(
            factory.Services.GetRequiredService<IServiceScopeFactory>(), new RepairSignal(), time,
            NullLogger<RemindersRepairer>.Instance);

        await repairer.StartAsync(default);
        try
        {
            await ScheduledAsync(old, times: 2, "the first run computes it and schedules it");
            Assert.Single(factory.Reminders.ScheduledFor(second.TaskId));

            // The queue was lost
            await ForgetAsync(second, instantToo: false);
            await ScheduledAsync(
                second, times: 2, "the next day's run schedules it again", () => time.Advance(RemindersRepairer.Interval));
            Assert.Equal(2, factory.Reminders.ScheduledFor(old.TaskId).Count);
        }
        finally
        {
            await repairer.StopAsync(default);
        }
    }

    private async Task ScheduledAsync(TaskResponse task, int times, string because, Action? meanwhile = null)
    {
        await factory.EventuallyAsync(
            db =>
            {
                // Each time: the timer may not be there yet the first one
                meanwhile?.Invoke();
                return db.Tasks.AnyAsync(t =>
                    t.Id == task.TaskId && t.ReminderAt != null && t.ReminderScheduledFor == t.ReminderAt);
            },
            because);
        Assert.Equal(times, factory.Reminders.ScheduledFor(task.TaskId).Count);
    }

    private Task ForgetAsync(TaskResponse task, bool instantToo) => factory.WithDbAsync(db => db.Tasks
        .Where(t => t.Id == task.TaskId)
        .ExecuteUpdateAsync(s => s
            .SetProperty(t => t.ReminderScheduledFor, (DateTime?)null)
            .SetProperty(t => t.ReminderAt, t => instantToo ? null : t.ReminderAt)));

    private Task<DateTime?> ScheduledForAsync(Guid taskId) => factory.WithDbAsync(db =>
        db.Tasks.Where(t => t.Id == taskId).Select(t => t.ReminderScheduledFor).SingleAsync());
}

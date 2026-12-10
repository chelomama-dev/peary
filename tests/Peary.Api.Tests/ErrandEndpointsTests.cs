using System.Net;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Peary.Api.Tests.Infrastructure;
using Peary.Application.Groups;
using Peary.Application.Tasks;
using Peary.Domain.Groups;

namespace Peary.Api.Tests;

[Collection(ApiCollection.Name)]
public class TaskEndpointsTests(PearyApiFactory factory)
{
    // Create, get --------------------------------------------------------------------------------------------------

    [Fact]
    public async Task Create_ReturnsTheTaskWithALocation()
    {
        var (ana, luis, group) = await NewFamilyAsync();

        var response = await ana.Client.PostAsJsonAsync(TasksOf(group), new
        {
            title = "Dentista de Pablo",
            notes = "Llevar la tarjeta sanitaria",
            assigneeId = luis.Id,
            dueDate = "2099-11-28",
            dueTime = "17:30",
            recurrence = "none",
            reminderMinutesBefore = 60,
        });

        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        var task = await response.Content.ReadFromJsonAsync<JsonElement>();
        var taskId = task.GetProperty("taskId").GetGuid();
        Assert.Equal($"{TasksOf(group)}/{taskId}", response.Headers.Location?.OriginalString);
        Assert.Equal("Dentista de Pablo", task.GetProperty("title").GetString());
        Assert.Equal("Llevar la tarjeta sanitaria", task.GetProperty("notes").GetString());
        Assert.Equal(luis.Id, task.GetProperty("assignee").GetProperty("userId").GetGuid());
        Assert.Equal("Luis", task.GetProperty("assignee").GetProperty("name").GetString());
        Assert.Equal("2099-11-28", task.GetProperty("dueDate").GetString());
        Assert.Equal("17:30", task.GetProperty("dueTime").GetString());
        Assert.Equal("none", task.GetProperty("recurrence").GetString());
        Assert.Equal(60, task.GetProperty("reminderMinutesBefore").GetInt32());
        Assert.Equal("open", task.GetProperty("status").GetString());
        Assert.Equal(JsonValueKind.Null, task.GetProperty("completedAt").ValueKind);
        Assert.Equal(JsonValueKind.Null, task.GetProperty("completedBy").ValueKind);
        Assert.Equal(ana.Id, task.GetProperty("createdBy").GetProperty("userId").GetGuid());
        Assert.Equal("Ana", task.GetProperty("createdBy").GetProperty("name").GetString());
        Assert.EndsWith("Z", task.GetProperty("createdAt").GetString());
        Assert.EndsWith("Z", task.GetProperty("updatedAt").GetString());

        var fetched = await luis.Client.GetFromJsonAsync<JsonElement>($"{TasksOf(group)}/{taskId}");
        Assert.Equal(task.ToString(), fetched.ToString());
    }

    [Fact]
    public async Task Create_WithOnlyATitle_DefaultsToNullAndNone()
    {
        var (ana, _, group) = await NewFamilyAsync();

        var task = await ana.CreateTaskAsync(group, new { title = "Comprar pan" });

        Assert.Equal(("none", "open"), (task.Recurrence, task.Status));
        Assert.Null(task.Notes);
        Assert.Null(task.Assignee);
        Assert.Null(task.DueDate);
        Assert.Null(task.DueTime);
        Assert.Null(task.ReminderMinutesBefore);
    }

    public static TheoryData<object, string> InvalidTasks => new()
    {
        { new { title = "" }, "title" },
        { new { title = "   " }, "title" },
        { new { notes = "Sin título" }, "title" },
        { new { title = new string('a', 201) }, "title" },
        { new { title = "Tarea", notes = new string('a', 2001) }, "notes" },
        { new { title = "Tarea", dueDate = "28/11/2099" }, "dueDate" },
        { new { title = "Tarea", dueDate = "2099-02-30" }, "dueDate" },
        { new { title = "Tarea", dueDate = "1999-12-31" }, "dueDate" },
        { new { title = "Tarea", dueDate = "2101-01-01" }, "dueDate" },
        { new { title = "Tarea", dueDate = "0001-01-01", recurrence = "daily" }, "dueDate" },
        { new { title = "Tarea", dueDate = "9999-12-31", recurrence = "monthly" }, "dueDate" },
        { new { title = "Tarea", dueDate = "2099-11-28", dueTime = "5pm" }, "dueTime" },
        { new { title = "Tarea", dueDate = "2099-11-28", dueTime = "24:00" }, "dueTime" },
        { new { title = "Tarea", dueTime = "17:30" }, "dueTime" },
        { new { title = "Tarea", recurrence = "weekly" }, "recurrence" },
        { new { title = "Tarea", dueDate = "2099-11-28", recurrence = "yearly" }, "recurrence" },
        { new { title = "Tarea", dueDate = "2099-11-28", reminderMinutesBefore = 10 }, "reminderMinutesBefore" },
        { new { title = "Tarea", dueDate = "2099-11-28", dueTime = "17:30", reminderMinutesBefore = -1 }, "reminderMinutesBefore" },
        { new { title = "Tarea", dueDate = "2099-11-28", dueTime = "17:30", reminderMinutesBefore = 10081 }, "reminderMinutesBefore" },
        { new { title = "Tarea", assigneeId = "not-a-user" }, "assigneeId" },
        { new { title = "Tarea", assigneeId = Guid.NewGuid() }, "assigneeId" },
    };

    [Theory]
    [MemberData(nameof(InvalidTasks))]
    public async Task Create_WithInvalidFields_Returns400(object body, string field)
    {
        var (ana, _, group) = await NewFamilyAsync();

        var response = await ana.Client.PostAsJsonAsync(TasksOf(group), body);

        await response.AssertValidationErrorAsync(field);
    }

    [Fact]
    public async Task Create_AssignedToSomeoneWhoIsNotInThisGroup_Returns400()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var stranger = factory.CreateUser("Extraño");
        await stranger.CreateGroupAsync();

        var response = await ana.Client.PostAsJsonAsync(TasksOf(group), new { title = "Tarea", assigneeId = stranger.Id });

        await response.AssertValidationErrorAsync("assigneeId");
    }

    [Fact]
    public async Task Get_AnUnknownTask_Returns404()
    {
        var (ana, _, group) = await NewFamilyAsync();

        var response = await ana.Client.GetAsync($"{TasksOf(group)}/{Guid.NewGuid()}");

        await response.AssertProblemAsync(HttpStatusCode.NotFound);
    }

    // Isolation (ADR 0002) -----------------------------------------------------------------------------------------

    [Fact]
    public async Task ATaskOfAnotherGroup_IsNotFound_EvenForAMemberOfBoth()
    {
        var (ana, _, casa) = await NewFamilyAsync();
        var piso = await ana.CreateGroupAsync("Piso");
        var task = await ana.CreateTaskAsync(casa, new { title = "De casa" });
        var viaPiso = $"{TasksOf(piso)}/{task.TaskId}";

        await (await ana.Client.GetAsync(viaPiso)).AssertProblemAsync(HttpStatusCode.NotFound);
        await (await ana.Client.PatchAsJsonAsync(viaPiso, new { title = "Robada" }))
            .AssertProblemAsync(HttpStatusCode.NotFound);
        await (await ana.Client.PostAsync($"{viaPiso}/complete", null)).AssertProblemAsync(HttpStatusCode.NotFound);
        await (await ana.Client.PostAsync($"{viaPiso}/reopen", null)).AssertProblemAsync(HttpStatusCode.NotFound);
        await (await ana.Client.DeleteAsync(viaPiso)).AssertProblemAsync(HttpStatusCode.NotFound);
        var pisoList = await ana.ListTasksAsync(piso);
        Assert.Empty(pisoList.Items);

        var unchanged = await ana.GetTaskAsync(casa, task.TaskId);
        Assert.Equal(("De casa", "open"), (unchanged.Title, unchanged.Status));
    }

    [Fact]
    public async Task TaskEndpoints_ForNonMembers_Return404()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateTaskAsync(group, new { title = "Privada" });
        var stranger = factory.CreateUser("Extraño");

        await (await stranger.Client.GetAsync(TasksOf(group))).AssertProblemAsync(HttpStatusCode.NotFound);
        await (await stranger.Client.GetAsync($"{TasksOf(group)}/{task.TaskId}"))
            .AssertProblemAsync(HttpStatusCode.NotFound);
        await (await stranger.Client.PostAsJsonAsync(TasksOf(group), new { title = "Intrusa" }))
            .AssertProblemAsync(HttpStatusCode.NotFound);
        var path = $"{TasksOf(group)}/{task.TaskId}";
        await (await stranger.Client.PatchAsJsonAsync(path, new { title = "Robada" }))
            .AssertProblemAsync(HttpStatusCode.NotFound);
        await (await stranger.Client.PostAsync($"{path}/complete", null)).AssertProblemAsync(HttpStatusCode.NotFound);
        await (await stranger.Client.PostAsync($"{path}/reopen", null)).AssertProblemAsync(HttpStatusCode.NotFound);
        await (await stranger.Client.DeleteAsync(path)).AssertProblemAsync(HttpStatusCode.NotFound);

        var unchanged = await ana.GetTaskAsync(group, task.TaskId);
        Assert.Equal(("Privada", "open"), (unchanged.Title, unchanged.Status));
    }

    // Change, delete -----------------------------------------------------------------------------------------------

    [Fact]
    public async Task Change_OnlyTheFieldsSent_AndNullClears()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var task = await ana.CreateTaskAsync(group, new
        {
            title = "Dentista",
            notes = "Tarjeta",
            assigneeId = luis.Id,
            dueDate = "2099-11-28",
            dueTime = "17:30",
            reminderMinutesBefore = 60,
        });

        var response = await luis.Client.PatchAsync(
            $"{TasksOf(group)}/{task.TaskId}", Json("""{ "notes": null, "reminderMinutesBefore": null, "dueTime": "18:00" }"""));

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var changed = (await response.Content.ReadFromJsonAsync<TaskResponse>())!;
        Assert.Null(changed.Notes);
        Assert.Null(changed.ReminderMinutesBefore);
        Assert.Equal(("Dentista", "2099-11-28", "18:00"), (changed.Title, changed.DueDate, changed.DueTime));
        Assert.Equal(luis.Id, changed.Assignee?.UserId);
        Assert.True(changed.UpdatedAt >= task.UpdatedAt);
        Assert.Equal(task.CreatedAt, changed.CreatedAt);
    }

    [Fact]
    public async Task Change_TheAssignee_AndUnassign()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var task = await ana.CreateTaskAsync(group, new { title = "Regar" });
        var path = $"{TasksOf(group)}/{task.TaskId}";

        var assigned = await (await ana.Client.PatchAsJsonAsync(path, new { assigneeId = luis.Id }))
            .Content.ReadFromJsonAsync<TaskResponse>();
        var unassigned = await (await ana.Client.PatchAsync(path, Json("""{ "assigneeId": null }""")))
            .Content.ReadFromJsonAsync<TaskResponse>();

        Assert.Equal(new TaskPersonResponse(luis.Id, "Luis"), assigned!.Assignee);
        Assert.Null(unassigned!.Assignee);
    }

    [Theory]
    [InlineData("""{ "dueDate": null }""", "dueTime")]
    [InlineData("""{ "title": "" }""", "title")]
    [InlineData("""{ "recurrence": "hourly" }""", "recurrence")]
    [InlineData("""{ "dueTime": "7:3" }""", "dueTime")]
    public async Task Change_IntoAnInvalidTask_Returns400(string body, string field)
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateTaskAsync(group, new { title = "Cita", dueDate = "2099-11-28", dueTime = "10:00" });

        var response = await ana.Client.PatchAsync($"{TasksOf(group)}/{task.TaskId}", Json(body));

        await response.AssertValidationErrorAsync(field);
    }

    [Fact]
    public async Task Change_ClearingTheDateOfARepeatingTask_Returns400OnTheRecurrence()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateTaskAsync(group, new { title = "Pastilla", dueDate = "2099-11-28", recurrence = "daily" });

        var response = await ana.Client.PatchAsync($"{TasksOf(group)}/{task.TaskId}", Json("""{ "dueDate": null }"""));

        await AssertOnlyErrorOnAsync(response, "recurrence");
        Assert.Equal(task, await ana.GetTaskAsync(group, task.TaskId));
    }

    [Fact]
    public async Task Change_ClearingTheTimeOfATaskWithAReminder_Returns400OnTheReminder()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateTaskAsync(
            group, new { title = "Dentista", dueDate = "2099-11-28", dueTime = "09:00", reminderMinutesBefore = 10 });

        var response = await ana.Client.PatchAsync($"{TasksOf(group)}/{task.TaskId}", Json("""{ "dueTime": null }"""));

        await AssertOnlyErrorOnAsync(response, "reminderMinutesBefore");
        Assert.Equal(task, await ana.GetTaskAsync(group, task.TaskId));
    }

    [Fact]
    public async Task Change_ClearingTheDependentFieldsTogether_Works()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateTaskAsync(group, new
        {
            title = "Pastilla",
            dueDate = "2099-11-28",
            dueTime = "09:00",
            recurrence = "daily",
            reminderMinutesBefore = 10,
        });

        var response = await ana.Client.PatchAsync(
            $"{TasksOf(group)}/{task.TaskId}",
            Json("""{ "dueDate": null, "dueTime": null, "recurrence": "none", "reminderMinutesBefore": null }"""));

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var changed = (await response.Content.ReadFromJsonAsync<TaskResponse>())!;
        Assert.Equal(
            ((string?)null, (string?)null, "none", (int?)null),
            (changed.DueDate, changed.DueTime, changed.Recurrence, changed.ReminderMinutesBefore));
    }

    [Fact]
    public async Task Change_ADoneTask_Returns409()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateTaskAsync(group, new { title = "Hecha" });
        await ana.CompleteTaskAsync(group, task.TaskId);

        var response = await ana.Client.PatchAsJsonAsync($"{TasksOf(group)}/{task.TaskId}", new { title = "Otra" });

        await response.AssertConflictAsync();
    }

    [Fact]
    public async Task Delete_RemovesTheTask()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var task = await ana.CreateTaskAsync(group, new { title = "Borrar" });
        var path = $"{TasksOf(group)}/{task.TaskId}";

        var response = await luis.Client.DeleteAsync(path);

        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
        await (await ana.Client.GetAsync(path)).AssertProblemAsync(HttpStatusCode.NotFound);
        await (await ana.Client.DeleteAsync(path)).AssertProblemAsync(HttpStatusCode.NotFound);
    }

    // Complete, reopen ---------------------------------------------------------------------------------------------

    [Fact]
    public async Task Complete_ATaskThatDoesNotRepeat_MarksItDoneByTheCaller()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var task = await ana.CreateTaskAsync(group, new { title = "Comprar pan" });

        var response = await luis.Client.PostAsync($"{TasksOf(group)}/{task.TaskId}/complete", null);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var result = await response.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal(JsonValueKind.Null, result.GetProperty("next").ValueKind);
        var completed = result.GetProperty("completed");
        Assert.Equal("done", completed.GetProperty("status").GetString());
        Assert.EndsWith("Z", completed.GetProperty("completedAt").GetString());
        Assert.Equal(luis.Id, completed.GetProperty("completedBy").GetProperty("userId").GetGuid());
        Assert.Equal("Luis", completed.GetProperty("completedBy").GetProperty("name").GetString());

        await (await luis.Client.PostAsync($"{TasksOf(group)}/{task.TaskId}/complete", null)).AssertConflictAsync();
    }

    [Theory]
    [InlineData("daily", "2099-11-28", "2099-11-29")]
    [InlineData("weekly", "2099-11-28", "2099-12-05")]
    [InlineData("monthly", "2099-01-31", "2099-02-28")]
    public async Task Complete_ARepeatingTask_CreatesTheNextOne(string recurrence, string dueDate, string nextDueDate)
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var task = await ana.CreateTaskAsync(group, new
        {
            title = "Sacar la basura",
            notes = "Reciclaje",
            assigneeId = luis.Id,
            dueDate,
            dueTime = "21:00",
            recurrence,
            reminderMinutesBefore = 15,
        });

        var result = await luis.CompleteTaskAsync(group, task.TaskId);

        var next = result.Next!;
        Assert.NotEqual(task.TaskId, next.TaskId);
        Assert.Equal(nextDueDate, next.DueDate);
        Assert.Equal(
            (task.Title, task.Notes, task.Assignee, task.DueTime, task.Recurrence, task.ReminderMinutesBefore, "open"),
            (next.Title, next.Notes, next.Assignee, next.DueTime, next.Recurrence, next.ReminderMinutesBefore, next.Status));
        Assert.Null(next.CompletedAt);
        Assert.Equal(await luis.GetTaskAsync(group, next.TaskId), next);
    }

    [Fact]
    public async Task Complete_AMonthlyTaskOnThe31st_ComesBackToThe31st()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateTaskAsync(
            group, new { title = "Pagar el alquiler", dueDate = "2099-01-31", recurrence = "monthly" });

        var february = (await ana.CompleteTaskAsync(group, task.TaskId)).Next!;
        var march = (await ana.CompleteTaskAsync(group, february.TaskId)).Next!;

        Assert.Equal(("2099-02-28", "2099-03-31"), (february.DueDate, march.DueDate));
    }

    [Fact]
    public async Task Complete_AnOverdueRepeatingTask_SchedulesTheNextFromTodayInTheGroupsTimeZone()
    {
        var (ana, _, group) = await NewFamilyAsync("Pacific/Kiritimati");
        var task = await ana.CreateTaskAsync(group, new { title = "Medicina", dueDate = "2020-01-01", recurrence = "daily" });

        var before = GroupTimeZone.Today("Pacific/Kiritimati", DateTime.UtcNow);
        var next = (await ana.CompleteTaskAsync(group, task.TaskId)).Next!;
        var after = GroupTimeZone.Today("Pacific/Kiritimati", DateTime.UtcNow);

        Assert.Contains(next.DueDate, new[] { before.ToString("yyyy-MM-dd"), after.ToString("yyyy-MM-dd") });
    }

    [Fact]
    public async Task Reopen_UndoesTheCompletion_AndKeepsTheNextTask()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateTaskAsync(group, new { title = "Regar", dueDate = "2099-11-28", recurrence = "weekly" });
        var first = await ana.CompleteTaskAsync(group, task.TaskId);
        var path = $"{TasksOf(group)}/{task.TaskId}";

        var response = await ana.Client.PostAsync($"{path}/reopen", null);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var reopened = (await response.Content.ReadFromJsonAsync<TaskResponse>())!;
        Assert.Equal("open", reopened.Status);
        Assert.Null(reopened.CompletedAt);
        Assert.Null(reopened.CompletedBy);
        await ana.GetTaskAsync(group, first.Next!.TaskId);

        await (await ana.Client.PostAsync($"{path}/reopen", null)).AssertConflictAsync();

        // Completing it again doesn't create a second next task
        var second = await ana.CompleteTaskAsync(group, task.TaskId);
        Assert.Equal(first.Next.TaskId, second.Next?.TaskId);
        var open = await ana.ListTasksAsync(group);
        Assert.Equal([first.Next.TaskId], open.Items.Select(t => t.TaskId));
    }

    [Fact]
    public async Task Complete_AgainAfterReopeningAndStoppingTheRepeat_HasNoNext()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateTaskAsync(group, new { title = "Regar", dueDate = "2099-11-28", recurrence = "weekly" });
        var first = await ana.CompleteTaskAsync(group, task.TaskId);
        var path = $"{TasksOf(group)}/{task.TaskId}";
        (await ana.Client.PostAsync($"{path}/reopen", null)).EnsureSuccessStatusCode();
        (await ana.Client.PatchAsJsonAsync(path, new { recurrence = "none" })).EnsureSuccessStatusCode();

        var again = await ana.CompleteTaskAsync(group, task.TaskId);

        Assert.Null(again.Next);
        // The next task of the first completion stays, as it was
        Assert.Equal([first.Next!.TaskId], (await ana.ListTasksAsync(group)).Items.Select(t => t.TaskId));
    }

    [Fact]
    public async Task Complete_AgainAfterTheNextWasDeleted_HasNoNext_AndCreatesNone()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateTaskAsync(group, new { title = "Regar", dueDate = "2099-11-28", recurrence = "weekly" });
        var first = await ana.CompleteTaskAsync(group, task.TaskId);
        (await ana.Client.PostAsync($"{TasksOf(group)}/{task.TaskId}/reopen", null)).EnsureSuccessStatusCode();
        (await ana.Client.DeleteAsync($"{TasksOf(group)}/{first.Next!.TaskId}")).EnsureSuccessStatusCode();

        var again = await ana.CompleteTaskAsync(group, task.TaskId);

        Assert.Null(again.Next);
        Assert.Empty((await ana.ListTasksAsync(group)).Items);
        Assert.Equal(1, await factory.WithDbAsync(db => db.Tasks.CountAsync(t => t.GroupId == group.GroupId)));
    }

    [Theory]
    [InlineData("""{ "dueDate": "2099-12-05" }""", "2099-12-12")]
    [InlineData("""{ "recurrence": "daily" }""", "2099-11-29")]
    public async Task Complete_AgainAfterReopeningAndChangingTheSeries_CreatesAFreshNext(string change, string nextDueDate)
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateTaskAsync(group, new { title = "Regar", dueDate = "2099-11-28", recurrence = "weekly" });
        var first = await ana.CompleteTaskAsync(group, task.TaskId);
        var path = $"{TasksOf(group)}/{task.TaskId}";
        (await ana.Client.PostAsync($"{path}/reopen", null)).EnsureSuccessStatusCode();
        (await ana.Client.PatchAsync(path, Json(change))).EnsureSuccessStatusCode();

        var again = await ana.CompleteTaskAsync(group, task.TaskId);

        Assert.NotNull(again.Next);
        Assert.NotEqual(first.Next!.TaskId, again.Next.TaskId);
        Assert.Equal(nextDueDate, again.Next.DueDate);
    }

    [Fact]
    public async Task Complete_ATaskDueAtTheStartOfTheRange_SchedulesTheNextFromToday()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateTaskAsync(group, new { title = "Antigua", dueDate = "2000-01-01", recurrence = "monthly" });

        var before = GroupTimeZone.Today("Europe/Madrid", DateTime.UtcNow);
        var next = (await ana.CompleteTaskAsync(group, task.TaskId)).Next!;
        var after = GroupTimeZone.Today("Europe/Madrid", DateTime.UtcNow);

        // The 1st of the month after today (or today, on a 1st)
        var expected = new[] { before, after }
            .Select(d => d.Day == 1 ? d : new DateOnly(d.Year, d.Month, 1).AddMonths(1))
            .Select(d => d.ToString("yyyy-MM-dd"));
        Assert.Contains(next.DueDate, expected);
    }

    [Fact]
    public async Task Complete_TheSameTaskTwiceAtOnce_CreatesOneNextTask()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var task = await ana.CreateTaskAsync(group, new { title = "Perro", dueDate = "2099-11-28", recurrence = "daily" });
        var path = $"{TasksOf(group)}/{task.TaskId}/complete";

        var responses = await Task.WhenAll(ana.Client.PostAsync(path, null), luis.Client.PostAsync(path, null));

        // Whichever order they run in: the second finds it done, or loses the race on the save and then finds it done
        Assert.Single(responses, r => r.StatusCode == HttpStatusCode.OK);
        Assert.Single(responses, r => r.StatusCode == HttpStatusCode.Conflict);
        var open = await ana.ListTasksAsync(group);
        Assert.Single(open.Items);
    }

    // List ---------------------------------------------------------------------------------------------------------

    [Fact]
    public async Task List_OpenTasks_ByDateAndTime_WholeDayFirst_UndatedLast()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var undated1 = await ana.CreateTaskAsync(group, new { title = "Sin fecha 1" });
        var laterDate = await ana.CreateTaskAsync(group, new { title = "Día 2, 09:00", dueDate = "2099-01-02", dueTime = "09:00" });
        var evening = await ana.CreateTaskAsync(group, new { title = "Día 1, 18:00", dueDate = "2099-01-01", dueTime = "18:00" });
        var wholeDay1 = await ana.CreateTaskAsync(group, new { title = "Día 1, todo el día", dueDate = "2099-01-01" });
        var morning = await ana.CreateTaskAsync(group, new { title = "Día 1, 08:00", dueDate = "2099-01-01", dueTime = "08:00" });
        var overdue = await ana.CreateTaskAsync(group, new { title = "Atrasada", dueDate = "2020-05-05", dueTime = "23:00" });
        var wholeDay2 = await ana.CreateTaskAsync(group, new { title = "Día 1, todo el día 2", dueDate = "2099-01-01" });
        var undated2 = await ana.CreateTaskAsync(group, new { title = "Sin fecha 2" });
        var done = await ana.CreateTaskAsync(group, new { title = "Hecha", dueDate = "2000-01-01" });
        await ana.CompleteTaskAsync(group, done.TaskId);

        var list = await ana.ListTasksAsync(group);

        Assert.Equal(
            new[] { overdue, wholeDay1, wholeDay2, morning, evening, laterDate, undated1, undated2 }.Select(t => t.TaskId),
            list.Items.Select(t => t.TaskId));
        Assert.Null(list.NextCursor);
    }

    [Fact]
    public async Task List_Pages_WithTheCursor_CoverEveryTaskOnce()
    {
        var (ana, _, group) = await NewFamilyAsync();
        string?[] dates = ["2099-01-01", null, "2099-01-01", "2098-12-31", null, "2099-01-01", "2099-01-03"];
        string?[] times = [null, null, "10:00", "10:00", null, "10:00", null];
        for (var i = 0; i < dates.Length; i++)
        {
            await ana.CreateTaskAsync(group, new { title = $"Tarea {i}", dueDate = dates[i], dueTime = times[i] });
        }
        var all = await ana.ListTasksAsync(group);

        var paged = new List<Guid>();
        string? cursor = null;
        var pages = 0;
        do
        {
            var page = await ana.ListTasksAsync(group, $"limit=2{(cursor is null ? "" : $"&cursor={cursor}")}");
            Assert.True(page.Items.Count <= 2);
            paged.AddRange(page.Items.Select(t => t.TaskId));
            cursor = page.NextCursor;
            pages++;
        }
        while (cursor is not null);

        Assert.Equal(7, all.Items.Count);
        Assert.Equal(all.Items.Select(t => t.TaskId), paged);
        Assert.Equal(4, pages);
    }

    [Fact]
    public async Task List_Pages_ExactlyFull_EndWithoutACursor()
    {
        var (ana, _, group) = await NewFamilyAsync();
        for (var i = 0; i < 4; i++)
        {
            await ana.CreateTaskAsync(group, new { title = $"Tarea {i}" });
        }

        var first = await ana.ListTasksAsync(group, "limit=2");
        var second = await ana.ListTasksAsync(group, $"limit=2&cursor={first.NextCursor}");

        Assert.NotNull(first.NextCursor);
        Assert.Equal(2, second.Items.Count);
        Assert.Null(second.NextCursor);
        Assert.Equal(4, first.Items.Concat(second.Items).Select(t => t.TaskId).Distinct().Count());
    }

    [Theory]
    [InlineData("open")]
    [InlineData("done")]
    public async Task List_TasksSortedTheSame_ArePagedByIdWithoutGapsOrRepeats(string status)
    {
        var (ana, _, group) = await NewFamilyAsync();
        for (var i = 0; i < 5; i++)
        {
            var task = await ana.CreateTaskAsync(group, new { title = $"Tarea {i}", dueDate = "2099-01-01", dueTime = "10:00" });
            if (status == "done")
            {
                await ana.CompleteTaskAsync(group, task.TaskId);
            }
        }

        // Same date and time, and the same creation and completion instant: only the ID tells them apart
        var at = new DateTime(2026, 11, 28, 12, 0, 0, DateTimeKind.Utc);
        await factory.WithDbAsync(db => db.Tasks.Where(t => t.GroupId == group.GroupId)
            .ExecuteUpdateAsync(u =>
            {
                u.SetProperty(t => t.CreatedAt, at);
                if (status == "done")
                {
                    u.SetProperty(t => t.CompletedAt, at);
                }
            }));
        var all = await ana.ListTasksAsync(group, $"status={status}");

        var paged = new List<Guid>();
        string? cursor = null;
        do
        {
            var page = await ana.ListTasksAsync(group, $"status={status}&limit=2{(cursor is null ? "" : $"&cursor={cursor}")}");
            paged.AddRange(page.Items.Select(t => t.TaskId));
            cursor = page.NextCursor;
        }
        while (cursor is not null);

        Assert.Equal(5, all.Items.Count);
        Assert.Equal(all.Items.Select(t => t.TaskId), paged);
    }

    [Fact]
    public async Task List_DoneTasks_NewestCompletionFirst_AndPaged()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var ids = new List<Guid>();
        for (var i = 0; i < 3; i++)
        {
            var task = await ana.CreateTaskAsync(group, new { title = $"Hecha {i}" });
            await ana.CompleteTaskAsync(group, task.TaskId);
            ids.Add(task.TaskId);
        }
        await ana.CreateTaskAsync(group, new { title = "Pendiente" });

        var first = await ana.ListTasksAsync(group, "status=done&limit=2");
        var second = await ana.ListTasksAsync(group, $"status=done&limit=2&cursor={first.NextCursor}");

        ids.Reverse();
        Assert.Equal(ids, first.Items.Concat(second.Items).Select(t => t.TaskId));
        Assert.All(first.Items, t => Assert.Equal("done", t.Status));
        Assert.Null(second.NextCursor);
    }

    [Fact]
    public async Task List_FiltersByAssignee()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var mine = await ana.CreateTaskAsync(group, new { title = "Mía", assigneeId = ana.Id });
        var his = await ana.CreateTaskAsync(group, new { title = "De Luis", assigneeId = luis.Id });
        var anyone = await ana.CreateTaskAsync(group, new { title = "De cualquiera" });

        Assert.Equal([mine.TaskId], (await ana.ListTasksAsync(group, "assignee=me")).Items.Select(t => t.TaskId));
        Assert.Equal([his.TaskId], (await luis.ListTasksAsync(group, "assignee=me")).Items.Select(t => t.TaskId));
        Assert.Equal([his.TaskId], (await ana.ListTasksAsync(group, $"assignee={luis.Id}")).Items.Select(t => t.TaskId));
        Assert.Equal([anyone.TaskId], (await ana.ListTasksAsync(group, "assignee=unassigned")).Items.Select(t => t.TaskId));
        Assert.Equal(3, (await ana.ListTasksAsync(group)).Items.Count);
    }

    [Fact]
    public async Task List_FromTo_OnlyTasksDueInTheRange_UndatedLeftOut()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var november = await ana.CreateTaskAsync(group, new { title = "Noviembre", dueDate = "2099-11-30" });
        var first = await ana.CreateTaskAsync(group, new { title = "Día 1", dueDate = "2099-12-01", dueTime = "10:00" });
        var last = await ana.CreateTaskAsync(group, new { title = "Día 31", dueDate = "2099-12-31" });
        await ana.CreateTaskAsync(group, new { title = "Enero", dueDate = "2100-01-01" });
        await ana.CreateTaskAsync(group, new { title = "Sin fecha" });

        var december = await ana.ListTasksAsync(group, "from=2099-12-01&to=2099-12-31");
        var fromDecember = await ana.ListTasksAsync(group, "from=2099-12-01");
        var untilDecember = await ana.ListTasksAsync(group, "to=2099-12-31");

        Assert.Equal([first.TaskId, last.TaskId], december.Items.Select(t => t.TaskId));
        Assert.Equal(3, fromDecember.Items.Count);
        Assert.Equal([november.TaskId, first.TaskId, last.TaskId], untilDecember.Items.Select(t => t.TaskId));
    }

    [Fact]
    public async Task List_StatusAll_OpenAndDoneInTheOrderOfOpenTasks_AndPaged()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var third = await ana.CreateTaskAsync(group, new { title = "Día 3", dueDate = "2099-12-03" });
        var firstDone = await ana.CreateTaskAsync(group, new { title = "Día 1, hecha", dueDate = "2099-12-01" });
        var second = await ana.CreateTaskAsync(group, new { title = "Día 2", dueDate = "2099-12-02", dueTime = "08:00" });
        var secondDone = await ana.CreateTaskAsync(group, new { title = "Día 2, todo el día, hecha", dueDate = "2099-12-02" });
        await ana.CompleteTaskAsync(group, firstDone.TaskId);
        await ana.CompleteTaskAsync(group, secondDone.TaskId);
        var undated = await ana.CreateTaskAsync(group, new { title = "Sin fecha" });

        var all = await ana.ListTasksAsync(group, "status=all");
        Assert.Equal(
            new[] { firstDone, secondDone, second, third, undated }.Select(t => t.TaskId),
            all.Items.Select(t => t.TaskId));
        Assert.Equal(["done", "done", "open", "open", "open"], all.Items.Select(t => t.Status));

        var inRange = await ana.ListTasksAsync(group, "status=all&from=2099-12-01&to=2099-12-02");
        Assert.Equal(new[] { firstDone, secondDone, second }.Select(t => t.TaskId), inRange.Items.Select(t => t.TaskId));

        var paged = new List<Guid>();
        string? cursor = null;
        do
        {
            var page = await ana.ListTasksAsync(group, $"status=all&limit=2{(cursor is null ? "" : $"&cursor={cursor}")}");
            paged.AddRange(page.Items.Select(t => t.TaskId));
            cursor = page.NextCursor;
        }
        while (cursor is not null);
        Assert.Equal(all.Items.Select(t => t.TaskId), paged);

        // A cursor of the list of all tasks doesn't continue the list of open ones
        var firstPage = await ana.ListTasksAsync(group, "status=all&limit=1");
        await (await ana.Client.GetAsync($"{TasksOf(group)}?status=open&cursor={firstPage.NextCursor}"))
            .AssertValidationErrorAsync("cursor");
    }

    [Theory]
    [InlineData("status=closed", "status")]
    [InlineData("from=2099-12-31&to=2099-12-01", "to")]
    [InlineData("from=2099-01-01&to=2100-01-03", "to")]
    [InlineData("from=mañana", "from")]
    [InlineData("assignee=someone", "assignee")]
    [InlineData("limit=0", "limit")]
    [InlineData("limit=101", "limit")]
    [InlineData("limit=many", "limit")]
    [InlineData("cursor=not-a-cursor", "cursor")]
    public async Task List_WithBadParameters_Returns400(string query, string field)
    {
        var (ana, _, group) = await NewFamilyAsync();

        var response = await ana.Client.GetAsync($"{TasksOf(group)}?{query}");

        await response.AssertValidationErrorAsync(field);
    }

    // Members who leave ---------------------------------------------------------------------------------------------

    [Fact]
    public async Task LeavingTheGroup_UnassignsTheirTasks_AndKeepsTheirName()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var created = await luis.CreateTaskAsync(group, new { title = "Creada por Luis", assigneeId = luis.Id });
        var done = await ana.CreateTaskAsync(group, new { title = "Hecha por Luis", assigneeId = luis.Id });
        await luis.CompleteTaskAsync(group, done.TaskId);
        var anas = await ana.CreateTaskAsync(group, new { title = "De Ana", assigneeId = ana.Id });

        var response = await luis.Client.DeleteAsync($"/api/groups/{group.GroupId}/members/{luis.Id}");

        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
        var afterCreated = await ana.GetTaskAsync(group, created.TaskId);
        Assert.Null(afterCreated.Assignee);
        Assert.Equal(new TaskPersonResponse(luis.Id, "Luis"), afterCreated.CreatedBy);
        var afterDone = await ana.GetTaskAsync(group, done.TaskId);
        Assert.Null(afterDone.Assignee);
        Assert.Equal(new TaskPersonResponse(luis.Id, "Luis"), afterDone.CompletedBy);
        Assert.Equal(ana.Id, (await ana.GetTaskAsync(group, anas.TaskId)).Assignee?.UserId);

        // And they can't be assigned anymore
        await (await ana.Client.PatchAsJsonAsync($"{TasksOf(group)}/{anas.TaskId}", new { assigneeId = luis.Id }))
            .AssertValidationErrorAsync("assigneeId");
    }

    [Fact]
    public async Task RemovingAMember_UnassignsTheirTasksInThatGroupOnly()
    {
        var (ana, luis, casa) = await NewFamilyAsync();
        var piso = await luis.CreateGroupAsync("Piso de Luis");
        var inCasa = await ana.CreateTaskAsync(casa, new { title = "Casa", assigneeId = luis.Id });
        var inPiso = await luis.CreateTaskAsync(piso, new { title = "Piso", assigneeId = luis.Id });

        var response = await ana.Client.DeleteAsync($"/api/groups/{casa.GroupId}/members/{luis.Id}");

        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
        Assert.Null((await ana.GetTaskAsync(casa, inCasa.TaskId)).Assignee);
        Assert.Equal(luis.Id, (await luis.GetTaskAsync(piso, inPiso.TaskId)).Assignee?.UserId);
    }

    [Fact]
    public async Task TheLastMemberLeaving_DeletesTheGroupsTasks()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync();
        await ana.CreateTaskAsync(group, new { title = "Una" });
        await ana.CreateTaskAsync(group, new { title = "Otra", assigneeId = ana.Id });

        var response = await ana.Client.DeleteAsync($"/api/groups/{group.GroupId}/members/{ana.Id}");

        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
        var left = await factory.WithDbAsync(db => db.Tasks.CountAsync(t => t.GroupId == group.GroupId));
        Assert.Equal(0, left);
    }

    [Fact]
    public async Task OpenApiDocument_DescribesTheTaskEndpoints()
    {
        var document = await factory.CreateClient().GetFromJsonAsync<JsonElement>("/openapi/v1.json");

        Assert.True(document.GetProperty("paths").TryGetProperty("/api/groups/{groupId}/tasks/{taskId}/complete", out _));
        // PATCH fields are described as their values, and none is required
        var schemas = document.GetProperty("components").GetProperty("schemas");
        var change = schemas.GetProperty(nameof(ChangeTaskRequest));
        Assert.False(change.TryGetProperty("required", out _));
        var title = change.GetProperty("properties").GetProperty("title");
        var titleSchema = title.TryGetProperty("$ref", out var reference)
            ? schemas.GetProperty(reference.GetString()!.Split('/')[^1])
            : title;
        Assert.False(titleSchema.TryGetProperty("properties", out _));
        Assert.Contains("string", titleSchema.GetProperty("type").ToString());
    }

    // Helpers ------------------------------------------------------------------------------------------------------

    private static async Task AssertOnlyErrorOnAsync(HttpResponseMessage response, string field)
    {
        var problem = await response.AssertProblemAsync(HttpStatusCode.BadRequest);
        Assert.Equal([field], problem.GetProperty("errors").EnumerateObject().Select(e => e.Name));
    }

    private static string TasksOf(GroupResponse group) => $"/api/groups/{group.GroupId}/tasks";

    private static StringContent Json(string json) => new(json, Encoding.UTF8, "application/json");

    /// <summary>Ana (admin) and Luis (member) in a new group.</summary>
    private async Task<(TestUser Ana, TestUser Luis, GroupResponse Group)> NewFamilyAsync(
        string timeZone = "Europe/Madrid")
    {
        var ana = factory.CreateUser("Ana");
        var luis = factory.CreateUser("Luis");
        var group = await ana.CreateGroupAsync(timeZone: timeZone);
        await luis.JoinAsync(ana, group.GroupId);
        return (ana, luis, group);
    }
}

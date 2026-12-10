using System.Net;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Peary.Api.Tests.Infrastructure;
using Peary.Application.Groups;
using Peary.Application.Errands;
using Peary.Domain.Groups;

namespace Peary.Api.Tests;

[Collection(ApiCollection.Name)]
public class ErrandEndpointsTests(PearyApiFactory factory)
{
    // Create, get --------------------------------------------------------------------------------------------------

    [Fact]
    public async Task Create_ReturnsTheErrandWithALocation()
    {
        var (ana, luis, group) = await NewFamilyAsync();

        var response = await ana.Client.PostAsJsonAsync(ErrandsOf(group), new
        {
            title = "Dentista de Pablo",
            category = "health",
            notes = "Llevar la tarjeta sanitaria",
            assigneeId = luis.Id,
            date = "2099-11-28",
            startTime = "17:30",
            endTime = "18:00",
            location = "Clínica Dental Sonrisas",
            recurrence = "none",
            reminder = "hour1",
        });

        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        var task = await response.Content.ReadFromJsonAsync<JsonElement>();
        var errandId = task.GetProperty("errandId").GetGuid();
        Assert.Equal($"{ErrandsOf(group)}/{errandId}", response.Headers.Location?.OriginalString);
        Assert.Equal("Dentista de Pablo", task.GetProperty("title").GetString());
        Assert.Equal("health", task.GetProperty("category").GetString());
        Assert.Equal("Llevar la tarjeta sanitaria", task.GetProperty("notes").GetString());
        Assert.Equal(luis.Id, task.GetProperty("assignee").GetProperty("userId").GetGuid());
        Assert.Equal("Luis", task.GetProperty("assignee").GetProperty("name").GetString());
        Assert.Equal("2099-11-28", task.GetProperty("date").GetString());
        Assert.Equal("17:30", task.GetProperty("startTime").GetString());
        Assert.Equal("18:00", task.GetProperty("endTime").GetString());
        Assert.Equal("Clínica Dental Sonrisas", task.GetProperty("location").GetString());
        Assert.Equal("none", task.GetProperty("recurrence").GetString());
        Assert.Equal("hour1", task.GetProperty("reminder").GetString());
        Assert.Equal(0, task.GetProperty("attachmentCount").GetInt32());
        Assert.Equal("open", task.GetProperty("status").GetString());
        Assert.Equal(JsonValueKind.Null, task.GetProperty("completedAt").ValueKind);
        Assert.Equal(JsonValueKind.Null, task.GetProperty("completedBy").ValueKind);
        Assert.Equal(ana.Id, task.GetProperty("createdBy").GetProperty("userId").GetGuid());
        Assert.Equal("Ana", task.GetProperty("createdBy").GetProperty("name").GetString());
        Assert.EndsWith("Z", task.GetProperty("createdAt").GetString());
        Assert.EndsWith("Z", task.GetProperty("updatedAt").GetString());

        var fetched = await luis.Client.GetFromJsonAsync<JsonElement>($"{ErrandsOf(group)}/{errandId}");
        Assert.Equal(task.ToString(), fetched.ToString());
    }

    [Fact]
    public async Task Create_WithOnlyATitleAndADate_DefaultsToOtherNullAndNone()
    {
        var (ana, _, group) = await NewFamilyAsync();

        var task = await ana.CreateErrandAsync(group, new { title = "Comprar pan", date = "2099-11-28" });

        Assert.Equal(("other", "none", "none", "open"), (task.Category, task.Recurrence, task.Reminder, task.Status));
        Assert.Equal("2099-11-28", task.Date);
        Assert.Null(task.Notes);
        Assert.Null(task.Assignee);
        Assert.Null(task.StartTime);
        Assert.Null(task.EndTime);
        Assert.Null(task.Location);
    }

    public static TheoryData<object, string> InvalidTasks => new()
    {
        { new { title = "", date = "2099-11-28" }, "title" },
        { new { title = "   ", date = "2099-11-28" }, "title" },
        { new { notes = "Sin título", date = "2099-11-28" }, "title" },
        { new { title = new string('a', 201), date = "2099-11-28" }, "title" },
        { new { title = "Recado" }, "date" },
        { new { title = "Recado", date = (string?)null }, "date" },
        { new { title = "Recado", date = "2099-11-28", category = "work" }, "category" },
        { new { title = "Recado", date = "2099-11-28", notes = new string('a', 2001) }, "notes" },
        { new { title = "Recado", date = "2099-11-28", location = new string('a', 201) }, "location" },
        { new { title = "Recado", date = "28/11/2099" }, "date" },
        { new { title = "Recado", date = "2099-02-30" }, "date" },
        { new { title = "Recado", date = "1999-12-31" }, "date" },
        { new { title = "Recado", date = "2101-01-01" }, "date" },
        { new { title = "Recado", date = "0001-01-01", recurrence = "daily" }, "date" },
        { new { title = "Recado", date = "9999-12-31", recurrence = "monthly" }, "date" },
        { new { title = "Recado", date = "2099-11-28", startTime = "5pm" }, "startTime" },
        { new { title = "Recado", date = "2099-11-28", startTime = "24:00" }, "startTime" },
        { new { title = "Recado", date = "2099-11-28", endTime = "18:00" }, "endTime" },
        { new { title = "Recado", date = "2099-11-28", startTime = "17:30", endTime = "17:30" }, "endTime" },
        { new { title = "Recado", date = "2099-11-28", startTime = "17:30", endTime = "09:00" }, "endTime" },
        { new { title = "Recado", date = "2099-11-28", recurrence = "hourly" }, "recurrence" },
        { new { title = "Recado", date = "2099-11-28", reminder = "minutes10" }, "reminder" },
        { new { title = "Recado", date = "2099-11-28", reminder = "hour1" }, "reminder" },
        { new { title = "Recado", date = "2099-11-28", reminder = "atStart" }, "reminder" },
        { new { title = "Recado", date = "2099-11-28", assigneeId = "not-a-user" }, "assigneeId" },
        { new { title = "Recado", date = "2099-11-28", assigneeId = Guid.NewGuid() }, "assigneeId" },
    };

    [Theory]
    [MemberData(nameof(InvalidTasks))]
    public async Task Create_WithInvalidFields_Returns400(object body, string field)
    {
        var (ana, _, group) = await NewFamilyAsync();

        var response = await ana.Client.PostAsJsonAsync(ErrandsOf(group), body);

        await response.AssertValidationErrorAsync(field);
    }

    [Fact]
    public async Task Create_AssignedToSomeoneWhoIsNotInThisGroup_Returns400()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var stranger = factory.CreateUser("Extraño");
        await stranger.CreateGroupAsync();

        var response = await ana.Client.PostAsJsonAsync(ErrandsOf(group), new { title = "Recado", date = "2099-11-28", assigneeId = stranger.Id });

        await response.AssertValidationErrorAsync("assigneeId");
    }

    [Fact]
    public async Task Get_AnUnknownErrand_Returns404()
    {
        var (ana, _, group) = await NewFamilyAsync();

        var response = await ana.Client.GetAsync($"{ErrandsOf(group)}/{Guid.NewGuid()}");

        await response.AssertProblemAsync(HttpStatusCode.NotFound);
    }

    // Isolation (ADR 0002) -----------------------------------------------------------------------------------------

    [Fact]
    public async Task AnErrandOfAnotherGroup_IsNotFound_EvenForAMemberOfBoth()
    {
        var (ana, _, casa) = await NewFamilyAsync();
        var piso = await ana.CreateGroupAsync("Piso");
        var task = await ana.CreateErrandAsync(casa, new { title = "De casa" });
        var viaPiso = $"{ErrandsOf(piso)}/{task.ErrandId}";

        await (await ana.Client.GetAsync(viaPiso)).AssertProblemAsync(HttpStatusCode.NotFound);
        await (await ana.Client.PatchAsJsonAsync(viaPiso, new { title = "Robada" }))
            .AssertProblemAsync(HttpStatusCode.NotFound);
        await (await ana.Client.PostAsync($"{viaPiso}/complete", null)).AssertProblemAsync(HttpStatusCode.NotFound);
        await (await ana.Client.PostAsync($"{viaPiso}/reopen", null)).AssertProblemAsync(HttpStatusCode.NotFound);
        await (await ana.Client.DeleteAsync(viaPiso)).AssertProblemAsync(HttpStatusCode.NotFound);
        var pisoList = await ana.ListErrandsAsync(piso);
        Assert.Empty(pisoList.Items);

        var unchanged = await ana.GetErrandAsync(casa, task.ErrandId);
        Assert.Equal(("De casa", "open"), (unchanged.Title, unchanged.Status));
    }

    [Fact]
    public async Task ErrandEndpoints_ForNonMembers_Return404()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateErrandAsync(group, new { title = "Privada" });
        var stranger = factory.CreateUser("Extraño");

        await (await stranger.Client.GetAsync(ErrandsOf(group))).AssertProblemAsync(HttpStatusCode.NotFound);
        await (await stranger.Client.GetAsync($"{ErrandsOf(group)}/{task.ErrandId}"))
            .AssertProblemAsync(HttpStatusCode.NotFound);
        await (await stranger.Client.PostAsJsonAsync(ErrandsOf(group), new { title = "Intrusa", date = "2099-11-28" }))
            .AssertProblemAsync(HttpStatusCode.NotFound);
        var path = $"{ErrandsOf(group)}/{task.ErrandId}";
        await (await stranger.Client.PatchAsJsonAsync(path, new { title = "Robada" }))
            .AssertProblemAsync(HttpStatusCode.NotFound);
        await (await stranger.Client.PostAsync($"{path}/complete", null)).AssertProblemAsync(HttpStatusCode.NotFound);
        await (await stranger.Client.PostAsync($"{path}/reopen", null)).AssertProblemAsync(HttpStatusCode.NotFound);
        await (await stranger.Client.DeleteAsync(path)).AssertProblemAsync(HttpStatusCode.NotFound);

        var unchanged = await ana.GetErrandAsync(group, task.ErrandId);
        Assert.Equal(("Privada", "open"), (unchanged.Title, unchanged.Status));
    }

    // Change, delete -----------------------------------------------------------------------------------------------

    [Fact]
    public async Task Change_OnlyTheFieldsSent_AndNullClears()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var task = await ana.CreateErrandAsync(group, new
        {
            title = "Dentista",
            notes = "Tarjeta",
            assigneeId = luis.Id,
            date = "2099-11-28",
            startTime = "17:30",
            reminder = "hour1",
        });

        var response = await luis.Client.PatchAsync(
            $"{ErrandsOf(group)}/{task.ErrandId}", Json("""{ "notes": null, "reminder": null, "startTime": "18:00", "location": "Clínica" }"""));

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var changed = (await response.Content.ReadFromJsonAsync<ErrandResponse>())!;
        Assert.Null(changed.Notes);
        // Not nullable: null is "not sent"
        Assert.Equal("hour1", changed.Reminder);
        Assert.Equal(("Dentista", "2099-11-28", "18:00", "Clínica"), (changed.Title, changed.Date, changed.StartTime, changed.Location));
        Assert.Equal(luis.Id, changed.Assignee?.UserId);
        Assert.True(changed.UpdatedAt >= task.UpdatedAt);
        Assert.Equal(task.CreatedAt, changed.CreatedAt);
    }

    [Fact]
    public async Task Change_TheAssignee_AndBackToEveryone()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var task = await ana.CreateErrandAsync(group, new { title = "Regar" });
        var path = $"{ErrandsOf(group)}/{task.ErrandId}";

        var assigned = await (await ana.Client.PatchAsJsonAsync(path, new { assigneeId = luis.Id }))
            .Content.ReadFromJsonAsync<ErrandResponse>();
        var unassigned = await (await ana.Client.PatchAsync(path, Json("""{ "assigneeId": null }""")))
            .Content.ReadFromJsonAsync<ErrandResponse>();

        Assert.Equal(new ErrandPersonResponse(luis.Id, "Luis"), assigned!.Assignee);
        Assert.Null(unassigned!.Assignee);
    }

    [Theory]
    [InlineData("""{ "title": "" }""", "title")]
    [InlineData("""{ "recurrence": "hourly" }""", "recurrence")]
    [InlineData("""{ "category": "work" }""", "category")]
    [InlineData("""{ "startTime": "7:3" }""", "startTime")]
    [InlineData("""{ "endTime": "09:00" }""", "endTime")]
    public async Task Change_IntoAnInvalidErrand_Returns400(string body, string field)
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateErrandAsync(group, new { title = "Cita", date = "2099-11-28", startTime = "10:00" });

        var response = await ana.Client.PatchAsync($"{ErrandsOf(group)}/{task.ErrandId}", Json(body));

        await response.AssertValidationErrorAsync(field);
    }

    [Fact]
    public async Task Change_NullForTheDate_KeepsIt()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateErrandAsync(group, new { title = "Pastilla", date = "2099-11-28", recurrence = "daily" });

        var response = await ana.Client.PatchAsync($"{ErrandsOf(group)}/{task.ErrandId}", Json("""{ "date": null }"""));

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var changed = (await response.Content.ReadFromJsonAsync<ErrandResponse>())!;
        Assert.Equal(("2099-11-28", "daily"), (changed.Date, changed.Recurrence));
    }

    [Fact]
    public async Task Change_ClearingTheStartOfAnErrandWithAnEnd_Returns400OnTheEnd()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateErrandAsync(
            group, new { title = "Dentista", date = "2099-11-28", startTime = "09:00", endTime = "10:00" });

        var response = await ana.Client.PatchAsync($"{ErrandsOf(group)}/{task.ErrandId}", Json("""{ "startTime": null }"""));

        await AssertOnlyErrorOnAsync(response, "endTime");
        Assert.Equal(task, await ana.GetErrandAsync(group, task.ErrandId));
    }

    [Fact]
    public async Task Change_ClearingTheTimeOfAnErrandWithATimedReminder_Returns400OnTheReminder()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateErrandAsync(
            group, new { title = "Dentista", date = "2099-11-28", startTime = "09:00", reminder = "minutes30" });

        var response = await ana.Client.PatchAsync($"{ErrandsOf(group)}/{task.ErrandId}", Json("""{ "startTime": null }"""));

        await AssertOnlyErrorOnAsync(response, "reminder");
        Assert.Equal(task, await ana.GetErrandAsync(group, task.ErrandId));
    }

    [Fact]
    public async Task Change_ClearingTheDependentFieldsTogether_Works()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateErrandAsync(group, new
        {
            title = "Pastilla",
            date = "2099-11-28",
            startTime = "09:00",
            endTime = "09:15",
            recurrence = "daily",
            reminder = "atStart",
        });

        var response = await ana.Client.PatchAsync(
            $"{ErrandsOf(group)}/{task.ErrandId}",
            Json("""{ "startTime": null, "endTime": null, "recurrence": "none", "reminder": "dayBefore" }"""));

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var changed = (await response.Content.ReadFromJsonAsync<ErrandResponse>())!;
        Assert.Equal(
            ("2099-11-28", (string?)null, (string?)null, "none", "dayBefore"),
            (changed.Date, changed.StartTime, changed.EndTime, changed.Recurrence, changed.Reminder));
    }

    [Fact]
    public async Task Change_ADoneErrand_Returns409()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateErrandAsync(group, new { title = "Hecha" });
        await ana.CompleteErrandAsync(group, task.ErrandId);

        var response = await ana.Client.PatchAsJsonAsync($"{ErrandsOf(group)}/{task.ErrandId}", new { title = "Otra" });

        await response.AssertConflictAsync();
    }

    [Fact]
    public async Task Delete_RemovesTheErrand()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var task = await ana.CreateErrandAsync(group, new { title = "Borrar" });
        var path = $"{ErrandsOf(group)}/{task.ErrandId}";

        var response = await luis.Client.DeleteAsync(path);

        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
        await (await ana.Client.GetAsync(path)).AssertProblemAsync(HttpStatusCode.NotFound);
        await (await ana.Client.DeleteAsync(path)).AssertProblemAsync(HttpStatusCode.NotFound);
    }

    // Complete, reopen ---------------------------------------------------------------------------------------------

    [Fact]
    public async Task Complete_AnErrandThatDoesNotRepeat_MarksItDoneByTheCaller()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var task = await ana.CreateErrandAsync(group, new { title = "Comprar pan" });

        var response = await luis.Client.PostAsync($"{ErrandsOf(group)}/{task.ErrandId}/complete", null);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var result = await response.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal(JsonValueKind.Null, result.GetProperty("next").ValueKind);
        var completed = result.GetProperty("completed");
        Assert.Equal("done", completed.GetProperty("status").GetString());
        Assert.EndsWith("Z", completed.GetProperty("completedAt").GetString());
        Assert.Equal(luis.Id, completed.GetProperty("completedBy").GetProperty("userId").GetGuid());
        Assert.Equal("Luis", completed.GetProperty("completedBy").GetProperty("name").GetString());

        await (await luis.Client.PostAsync($"{ErrandsOf(group)}/{task.ErrandId}/complete", null)).AssertConflictAsync();
    }

    [Theory]
    [InlineData("daily", "2099-11-28", "2099-11-29")]
    [InlineData("weekly", "2099-11-28", "2099-12-05")]
    [InlineData("monthly", "2099-01-31", "2099-02-28")]
    [InlineData("yearly", "2096-02-29", "2097-02-28")]
    public async Task Complete_ARepeatingErrand_CreatesTheNextOne(string recurrence, string date, string nextDueDate)
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var task = await ana.CreateErrandAsync(group, new
        {
            title = "Sacar la basura",
            category = "home",
            notes = "Reciclaje",
            assigneeId = luis.Id,
            date,
            startTime = "21:00",
            endTime = "21:15",
            location = "Portal",
            recurrence,
            reminder = "minutes30",
        });

        var result = await luis.CompleteErrandAsync(group, task.ErrandId);

        var next = result.Next!;
        Assert.NotEqual(task.ErrandId, next.ErrandId);
        Assert.Equal(nextDueDate, next.Date);
        Assert.Equal(
            (task.Title, task.Category, task.Notes, task.Assignee, task.StartTime, task.EndTime, task.Location, task.Recurrence, task.Reminder, "open"),
            (next.Title, next.Category, next.Notes, next.Assignee, next.StartTime, next.EndTime, next.Location, next.Recurrence, next.Reminder, next.Status));
        Assert.Null(next.CompletedAt);
        Assert.Equal(await luis.GetErrandAsync(group, next.ErrandId), next);
    }

    [Fact]
    public async Task Complete_AMonthlyErrandOnThe31st_ComesBackToThe31st()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateErrandAsync(
            group, new { title = "Pagar el alquiler", date = "2099-01-31", recurrence = "monthly" });

        var february = (await ana.CompleteErrandAsync(group, task.ErrandId)).Next!;
        var march = (await ana.CompleteErrandAsync(group, february.ErrandId)).Next!;

        Assert.Equal(("2099-02-28", "2099-03-31"), (february.Date, march.Date));
    }

    [Fact]
    public async Task Complete_AnOverdueRepeatingErrand_SchedulesTheNextFromTodayInTheGroupsTimeZone()
    {
        var (ana, _, group) = await NewFamilyAsync("Pacific/Kiritimati");
        var task = await ana.CreateErrandAsync(group, new { title = "Medicina", date = "2020-01-01", recurrence = "daily" });

        var before = GroupTimeZone.Today("Pacific/Kiritimati", DateTime.UtcNow);
        var next = (await ana.CompleteErrandAsync(group, task.ErrandId)).Next!;
        var after = GroupTimeZone.Today("Pacific/Kiritimati", DateTime.UtcNow);

        Assert.Contains(next.Date, new[] { before.ToString("yyyy-MM-dd"), after.ToString("yyyy-MM-dd") });
    }

    [Fact]
    public async Task Reopen_UndoesTheCompletion_AndKeepsTheNextErrand()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateErrandAsync(group, new { title = "Regar", date = "2099-11-28", recurrence = "weekly" });
        var first = await ana.CompleteErrandAsync(group, task.ErrandId);
        var path = $"{ErrandsOf(group)}/{task.ErrandId}";

        var response = await ana.Client.PostAsync($"{path}/reopen", null);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var reopened = (await response.Content.ReadFromJsonAsync<ErrandResponse>())!;
        Assert.Equal("open", reopened.Status);
        Assert.Null(reopened.CompletedAt);
        Assert.Null(reopened.CompletedBy);
        await ana.GetErrandAsync(group, first.Next!.ErrandId);

        await (await ana.Client.PostAsync($"{path}/reopen", null)).AssertConflictAsync();

        // Completing it again doesn't create a second next errand
        var second = await ana.CompleteErrandAsync(group, task.ErrandId);
        Assert.Equal(first.Next.ErrandId, second.Next?.ErrandId);
        var open = await ana.ListErrandsAsync(group);
        Assert.Equal([first.Next.ErrandId], open.Items.Select(t => t.ErrandId));
    }

    [Fact]
    public async Task Complete_AgainAfterReopeningAndStoppingTheRepeat_HasNoNext()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateErrandAsync(group, new { title = "Regar", date = "2099-11-28", recurrence = "weekly" });
        var first = await ana.CompleteErrandAsync(group, task.ErrandId);
        var path = $"{ErrandsOf(group)}/{task.ErrandId}";
        (await ana.Client.PostAsync($"{path}/reopen", null)).EnsureSuccessStatusCode();
        (await ana.Client.PatchAsJsonAsync(path, new { recurrence = "none" })).EnsureSuccessStatusCode();

        var again = await ana.CompleteErrandAsync(group, task.ErrandId);

        Assert.Null(again.Next);
        // The next errand of the first completion stays, as it was
        Assert.Equal([first.Next!.ErrandId], (await ana.ListErrandsAsync(group)).Items.Select(t => t.ErrandId));
    }

    [Fact]
    public async Task Complete_AgainAfterTheNextWasDeleted_HasNoNext_AndCreatesNone()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateErrandAsync(group, new { title = "Regar", date = "2099-11-28", recurrence = "weekly" });
        var first = await ana.CompleteErrandAsync(group, task.ErrandId);
        (await ana.Client.PostAsync($"{ErrandsOf(group)}/{task.ErrandId}/reopen", null)).EnsureSuccessStatusCode();
        (await ana.Client.DeleteAsync($"{ErrandsOf(group)}/{first.Next!.ErrandId}")).EnsureSuccessStatusCode();

        var again = await ana.CompleteErrandAsync(group, task.ErrandId);

        Assert.Null(again.Next);
        Assert.Empty((await ana.ListErrandsAsync(group)).Items);
        Assert.Equal(1, await factory.WithDbAsync(db => db.Errands.CountAsync(t => t.GroupId == group.GroupId)));
    }

    [Theory]
    [InlineData("""{ "date": "2099-12-05" }""", "2099-12-12")]
    [InlineData("""{ "recurrence": "daily" }""", "2099-11-29")]
    public async Task Complete_AgainAfterReopeningAndChangingTheSeries_CreatesAFreshNext(string change, string nextDueDate)
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateErrandAsync(group, new { title = "Regar", date = "2099-11-28", recurrence = "weekly" });
        var first = await ana.CompleteErrandAsync(group, task.ErrandId);
        var path = $"{ErrandsOf(group)}/{task.ErrandId}";
        (await ana.Client.PostAsync($"{path}/reopen", null)).EnsureSuccessStatusCode();
        (await ana.Client.PatchAsync(path, Json(change))).EnsureSuccessStatusCode();

        var again = await ana.CompleteErrandAsync(group, task.ErrandId);

        Assert.NotNull(again.Next);
        Assert.NotEqual(first.Next!.ErrandId, again.Next.ErrandId);
        Assert.Equal(nextDueDate, again.Next.Date);
    }

    [Fact]
    public async Task Complete_AnErrandDueAtTheStartOfTheRange_SchedulesTheNextFromToday()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var task = await ana.CreateErrandAsync(group, new { title = "Antigua", date = "2000-01-01", recurrence = "monthly" });

        var before = GroupTimeZone.Today("Europe/Madrid", DateTime.UtcNow);
        var next = (await ana.CompleteErrandAsync(group, task.ErrandId)).Next!;
        var after = GroupTimeZone.Today("Europe/Madrid", DateTime.UtcNow);

        // The 1st of the month after today (or today, on a 1st)
        var expected = new[] { before, after }
            .Select(d => d.Day == 1 ? d : new DateOnly(d.Year, d.Month, 1).AddMonths(1))
            .Select(d => d.ToString("yyyy-MM-dd"));
        Assert.Contains(next.Date, expected);
    }

    [Fact]
    public async Task Complete_TheSameErrandTwiceAtOnce_CreatesOneNextErrand()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var task = await ana.CreateErrandAsync(group, new { title = "Perro", date = "2099-11-28", recurrence = "daily" });
        var path = $"{ErrandsOf(group)}/{task.ErrandId}/complete";

        var responses = await Task.WhenAll(ana.Client.PostAsync(path, null), luis.Client.PostAsync(path, null));

        // Whichever order they run in: the second finds it done, or loses the race on the save and then finds it done
        Assert.Single(responses, r => r.StatusCode == HttpStatusCode.OK);
        Assert.Single(responses, r => r.StatusCode == HttpStatusCode.Conflict);
        var open = await ana.ListErrandsAsync(group);
        Assert.Single(open.Items);
    }

    // List ---------------------------------------------------------------------------------------------------------

    [Fact]
    public async Task List_OpenErrands_ByDateAndTime_WholeDayFirst()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var laterDate = await ana.CreateErrandAsync(group, new { title = "Día 2, 09:00", date = "2099-01-02", startTime = "09:00" });
        var evening = await ana.CreateErrandAsync(group, new { title = "Día 1, 18:00", date = "2099-01-01", startTime = "18:00" });
        var wholeDay1 = await ana.CreateErrandAsync(group, new { title = "Día 1, todo el día", date = "2099-01-01" });
        var morning = await ana.CreateErrandAsync(group, new { title = "Día 1, 08:00", date = "2099-01-01", startTime = "08:00" });
        var overdue = await ana.CreateErrandAsync(group, new { title = "Atrasado", date = "2020-05-05", startTime = "23:00" });
        var wholeDay2 = await ana.CreateErrandAsync(group, new { title = "Día 1, todo el día 2", date = "2099-01-01" });
        var done = await ana.CreateErrandAsync(group, new { title = "Hecho", date = "2000-01-01" });
        await ana.CompleteErrandAsync(group, done.ErrandId);

        var list = await ana.ListErrandsAsync(group);

        Assert.Equal(
            new[] { overdue, wholeDay1, wholeDay2, morning, evening, laterDate }.Select(t => t.ErrandId),
            list.Items.Select(t => t.ErrandId));
        Assert.Null(list.NextCursor);
    }

    [Fact]
    public async Task List_Pages_WithTheCursor_CoverEveryErrandOnce()
    {
        var (ana, _, group) = await NewFamilyAsync();
        string[] dates = ["2099-01-01", "2099-01-05", "2099-01-01", "2098-12-31", "2099-01-05", "2099-01-01", "2099-01-03"];
        string?[] times = [null, null, "10:00", "10:00", null, "10:00", null];
        for (var i = 0; i < dates.Length; i++)
        {
            await ana.CreateErrandAsync(group, new { title = $"Recado {i}", date = dates[i], startTime = times[i] });
        }
        var all = await ana.ListErrandsAsync(group);

        var paged = new List<Guid>();
        string? cursor = null;
        var pages = 0;
        do
        {
            var page = await ana.ListErrandsAsync(group, $"limit=2{(cursor is null ? "" : $"&cursor={cursor}")}");
            Assert.True(page.Items.Count <= 2);
            paged.AddRange(page.Items.Select(t => t.ErrandId));
            cursor = page.NextCursor;
            pages++;
        }
        while (cursor is not null);

        Assert.Equal(7, all.Items.Count);
        Assert.Equal(all.Items.Select(t => t.ErrandId), paged);
        Assert.Equal(4, pages);
    }

    [Fact]
    public async Task List_Pages_ExactlyFull_EndWithoutACursor()
    {
        var (ana, _, group) = await NewFamilyAsync();
        for (var i = 0; i < 4; i++)
        {
            await ana.CreateErrandAsync(group, new { title = $"Recado {i}" });
        }

        var first = await ana.ListErrandsAsync(group, "limit=2");
        var second = await ana.ListErrandsAsync(group, $"limit=2&cursor={first.NextCursor}");

        Assert.NotNull(first.NextCursor);
        Assert.Equal(2, second.Items.Count);
        Assert.Null(second.NextCursor);
        Assert.Equal(4, first.Items.Concat(second.Items).Select(t => t.ErrandId).Distinct().Count());
    }

    [Theory]
    [InlineData("open")]
    [InlineData("done")]
    public async Task List_ErrandsSortedTheSame_ArePagedByIdWithoutGapsOrRepeats(string status)
    {
        var (ana, _, group) = await NewFamilyAsync();
        for (var i = 0; i < 5; i++)
        {
            var task = await ana.CreateErrandAsync(group, new { title = $"Recado {i}", date = "2099-01-01", startTime = "10:00" });
            if (status == "done")
            {
                await ana.CompleteErrandAsync(group, task.ErrandId);
            }
        }

        // Same date and time, and the same creation and completion instant: only the ID tells them apart
        var at = new DateTime(2026, 11, 28, 12, 0, 0, DateTimeKind.Utc);
        await factory.WithDbAsync(db => db.Errands.Where(t => t.GroupId == group.GroupId)
            .ExecuteUpdateAsync(u =>
            {
                u.SetProperty(t => t.CreatedAt, at);
                if (status == "done")
                {
                    u.SetProperty(t => t.CompletedAt, at);
                }
            }));
        var all = await ana.ListErrandsAsync(group, $"status={status}");

        var paged = new List<Guid>();
        string? cursor = null;
        do
        {
            var page = await ana.ListErrandsAsync(group, $"status={status}&limit=2{(cursor is null ? "" : $"&cursor={cursor}")}");
            paged.AddRange(page.Items.Select(t => t.ErrandId));
            cursor = page.NextCursor;
        }
        while (cursor is not null);

        Assert.Equal(5, all.Items.Count);
        Assert.Equal(all.Items.Select(t => t.ErrandId), paged);
    }

    [Fact]
    public async Task List_DoneErrands_NewestCompletionFirst_AndPaged()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var ids = new List<Guid>();
        for (var i = 0; i < 3; i++)
        {
            var task = await ana.CreateErrandAsync(group, new { title = $"Hecha {i}" });
            await ana.CompleteErrandAsync(group, task.ErrandId);
            ids.Add(task.ErrandId);
        }
        await ana.CreateErrandAsync(group, new { title = "Pendiente" });

        var first = await ana.ListErrandsAsync(group, "status=done&limit=2");
        var second = await ana.ListErrandsAsync(group, $"status=done&limit=2&cursor={first.NextCursor}");

        ids.Reverse();
        Assert.Equal(ids, first.Items.Concat(second.Items).Select(t => t.ErrandId));
        Assert.All(first.Items, t => Assert.Equal("done", t.Status));
        Assert.Null(second.NextCursor);
    }

    [Fact]
    public async Task List_FiltersByAssignee_WithMeIncludingTheOnesForEveryone()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var mine = await ana.CreateErrandAsync(group, new { title = "Mío", date = "2099-01-01", assigneeId = ana.Id });
        var his = await ana.CreateErrandAsync(group, new { title = "De Luis", date = "2099-01-02", assigneeId = luis.Id });
        var everyone = await ana.CreateErrandAsync(group, new { title = "De todos", date = "2099-01-03" });

        Assert.Equal(
            [mine.ErrandId, everyone.ErrandId], (await ana.ListErrandsAsync(group, "assignee=me")).Items.Select(t => t.ErrandId));
        Assert.Equal(
            [his.ErrandId, everyone.ErrandId], (await luis.ListErrandsAsync(group, "assignee=me")).Items.Select(t => t.ErrandId));
        Assert.Equal([his.ErrandId], (await ana.ListErrandsAsync(group, $"assignee={luis.Id}")).Items.Select(t => t.ErrandId));
        Assert.Equal([everyone.ErrandId], (await ana.ListErrandsAsync(group, "assignee=everyone")).Items.Select(t => t.ErrandId));
        Assert.Equal(3, (await ana.ListErrandsAsync(group)).Items.Count);
    }

    [Fact]
    public async Task List_FiltersByCategory()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var dentist = await ana.CreateErrandAsync(group, new { title = "Dentista", category = "health" });
        await ana.CreateErrandAsync(group, new { title = "ITV", category = "vehicle" });
        await ana.CreateErrandAsync(group, new { title = "Otra cosa" });

        var health = await ana.ListErrandsAsync(group, "category=health");

        Assert.Equal([dentist.ErrandId], health.Items.Select(t => t.ErrandId));
        Assert.Single((await ana.ListErrandsAsync(group, "category=other")).Items);
    }

    [Fact]
    public async Task List_FromTo_OnlyErrandsInTheRange()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var november = await ana.CreateErrandAsync(group, new { title = "Noviembre", date = "2099-11-30" });
        var first = await ana.CreateErrandAsync(group, new { title = "Día 1", date = "2099-12-01", startTime = "10:00" });
        var last = await ana.CreateErrandAsync(group, new { title = "Día 31", date = "2099-12-31" });
        await ana.CreateErrandAsync(group, new { title = "Enero", date = "2100-01-01" });

        var december = await ana.ListErrandsAsync(group, "from=2099-12-01&to=2099-12-31");
        var fromDecember = await ana.ListErrandsAsync(group, "from=2099-12-01");
        var untilDecember = await ana.ListErrandsAsync(group, "from=2099-01-01&to=2099-12-31");

        Assert.Equal([first.ErrandId, last.ErrandId], december.Items.Select(t => t.ErrandId));
        Assert.Equal(3, fromDecember.Items.Count);
        Assert.Equal([november.ErrandId, first.ErrandId, last.ErrandId], untilDecember.Items.Select(t => t.ErrandId));
    }

    [Fact]
    public async Task List_StatusAll_OpenAndDoneInTheOrderOfOpenErrands_AndPaged()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var third = await ana.CreateErrandAsync(group, new { title = "Día 3", date = "2099-12-03" });
        var firstDone = await ana.CreateErrandAsync(group, new { title = "Día 1, hecha", date = "2099-12-01" });
        var second = await ana.CreateErrandAsync(group, new { title = "Día 2", date = "2099-12-02", startTime = "08:00" });
        var secondDone = await ana.CreateErrandAsync(group, new { title = "Día 2, todo el día, hecha", date = "2099-12-02" });
        await ana.CompleteErrandAsync(group, firstDone.ErrandId);
        await ana.CompleteErrandAsync(group, secondDone.ErrandId);
        var undated = await ana.CreateErrandAsync(group, new { title = "Día 4", date = "2099-12-04" });

        var all = await ana.ListErrandsAsync(group, "status=all");
        Assert.Equal(
            new[] { firstDone, secondDone, second, third, undated }.Select(t => t.ErrandId),
            all.Items.Select(t => t.ErrandId));
        Assert.Equal(["done", "done", "open", "open", "open"], all.Items.Select(t => t.Status));

        var inRange = await ana.ListErrandsAsync(group, "status=all&from=2099-12-01&to=2099-12-02");
        Assert.Equal(new[] { firstDone, secondDone, second }.Select(t => t.ErrandId), inRange.Items.Select(t => t.ErrandId));

        var paged = new List<Guid>();
        string? cursor = null;
        do
        {
            var page = await ana.ListErrandsAsync(group, $"status=all&limit=2{(cursor is null ? "" : $"&cursor={cursor}")}");
            paged.AddRange(page.Items.Select(t => t.ErrandId));
            cursor = page.NextCursor;
        }
        while (cursor is not null);
        Assert.Equal(all.Items.Select(t => t.ErrandId), paged);

        // A cursor of the list of all errands doesn't continue the list of open ones
        var firstPage = await ana.ListErrandsAsync(group, "status=all&limit=1");
        await (await ana.Client.GetAsync($"{ErrandsOf(group)}?status=open&cursor={firstPage.NextCursor}"))
            .AssertValidationErrorAsync("cursor");
    }

    [Theory]
    [InlineData("status=closed", "status")]
    [InlineData("from=2099-12-31&to=2099-12-01", "to")]
    [InlineData("from=2099-01-01&to=2100-01-03", "to")]
    [InlineData("from=mañana", "from")]
    [InlineData("assignee=someone", "assignee")]
    [InlineData("assignee=unassigned", "assignee")]
    [InlineData("category=work", "category")]
    [InlineData("limit=0", "limit")]
    [InlineData("limit=101", "limit")]
    [InlineData("limit=many", "limit")]
    [InlineData("cursor=not-a-cursor", "cursor")]
    public async Task List_WithBadParameters_Returns400(string query, string field)
    {
        var (ana, _, group) = await NewFamilyAsync();

        var response = await ana.Client.GetAsync($"{ErrandsOf(group)}?{query}");

        await response.AssertValidationErrorAsync(field);
    }

    // Members who leave ---------------------------------------------------------------------------------------------

    [Fact]
    public async Task LeavingTheGroup_MakesTheirErrandsForEveryone_AndKeepsTheirName()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var created = await luis.CreateErrandAsync(group, new { title = "Creada por Luis", assigneeId = luis.Id });
        var done = await ana.CreateErrandAsync(group, new { title = "Hecha por Luis", assigneeId = luis.Id });
        await luis.CompleteErrandAsync(group, done.ErrandId);
        var anas = await ana.CreateErrandAsync(group, new { title = "De Ana", assigneeId = ana.Id });

        var response = await luis.Client.DeleteAsync($"/api/groups/{group.GroupId}/members/{luis.Id}");

        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
        var afterCreated = await ana.GetErrandAsync(group, created.ErrandId);
        Assert.Null(afterCreated.Assignee);
        Assert.Equal(new ErrandPersonResponse(luis.Id, "Luis"), afterCreated.CreatedBy);
        var afterDone = await ana.GetErrandAsync(group, done.ErrandId);
        Assert.Null(afterDone.Assignee);
        Assert.Equal(new ErrandPersonResponse(luis.Id, "Luis"), afterDone.CompletedBy);
        Assert.Equal(ana.Id, (await ana.GetErrandAsync(group, anas.ErrandId)).Assignee?.UserId);

        // And they can't be assigned anymore
        await (await ana.Client.PatchAsJsonAsync($"{ErrandsOf(group)}/{anas.ErrandId}", new { assigneeId = luis.Id }))
            .AssertValidationErrorAsync("assigneeId");
    }

    [Fact]
    public async Task RemovingAMember_MakesTheirErrandsForEveryoneInThatGroupOnly()
    {
        var (ana, luis, casa) = await NewFamilyAsync();
        var piso = await luis.CreateGroupAsync("Piso de Luis");
        var inCasa = await ana.CreateErrandAsync(casa, new { title = "Casa", assigneeId = luis.Id });
        var inPiso = await luis.CreateErrandAsync(piso, new { title = "Piso", assigneeId = luis.Id });

        var response = await ana.Client.DeleteAsync($"/api/groups/{casa.GroupId}/members/{luis.Id}");

        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
        Assert.Null((await ana.GetErrandAsync(casa, inCasa.ErrandId)).Assignee);
        Assert.Equal(luis.Id, (await luis.GetErrandAsync(piso, inPiso.ErrandId)).Assignee?.UserId);
    }

    [Fact]
    public async Task TheLastMemberLeaving_DeletesTheGroupsErrands()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync();
        await ana.CreateErrandAsync(group, new { title = "Una" });
        await ana.CreateErrandAsync(group, new { title = "Otra", assigneeId = ana.Id });

        var response = await ana.Client.DeleteAsync($"/api/groups/{group.GroupId}/members/{ana.Id}");

        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
        var left = await factory.WithDbAsync(db => db.Errands.CountAsync(t => t.GroupId == group.GroupId));
        Assert.Equal(0, left);
    }

    [Fact]
    public async Task OpenApiDocument_DescribesTheErrandEndpoints()
    {
        var document = await factory.CreateClient().GetFromJsonAsync<JsonElement>("/openapi/v1.json");

        Assert.True(document.GetProperty("paths").TryGetProperty("/api/groups/{groupId}/errands/{errandId}/complete", out _));
        // PATCH fields are described as their values, and none is required
        var schemas = document.GetProperty("components").GetProperty("schemas");
        var change = schemas.GetProperty(nameof(ChangeErrandRequest));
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

    private static string ErrandsOf(GroupResponse group) => $"/api/groups/{group.GroupId}/errands";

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

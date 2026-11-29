using System.Net;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Peary.Api.Tests.Infrastructure;
using Peary.Application.Events;
using Peary.Application.Groups;

namespace Peary.Api.Tests;

[Collection(ApiCollection.Name)]
public class EventEndpointsTests(PearyApiFactory factory)
{
    [Fact]
    public async Task Create_ReturnsTheEventWithALocation()
    {
        var (ana, luis, group) = await NewFamilyAsync();

        var response = await ana.Client.PostAsJsonAsync(EventsOf(group), new
        {
            title = "Tutoría de Pablo",
            notes = "Preguntar por la excursión",
            location = "Colegio",
            startDate = "2026-12-03",
            startTime = "17:00",
            endDate = "2026-12-03",
            endTime = "17:45",
            participantIds = new[] { luis.Id },
            reminderMinutesBefore = 60,
        });

        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        var created = await response.Content.ReadFromJsonAsync<JsonElement>();
        var eventId = created.GetProperty("eventId").GetGuid();
        Assert.Equal($"{EventsOf(group)}/{eventId}", response.Headers.Location?.OriginalString);
        Assert.Equal("Tutoría de Pablo", created.GetProperty("title").GetString());
        Assert.Equal("Preguntar por la excursión", created.GetProperty("notes").GetString());
        Assert.Equal("Colegio", created.GetProperty("location").GetString());
        Assert.Equal("2026-12-03", created.GetProperty("startDate").GetString());
        Assert.Equal("17:00", created.GetProperty("startTime").GetString());
        Assert.Equal("2026-12-03", created.GetProperty("endDate").GetString());
        Assert.Equal("17:45", created.GetProperty("endTime").GetString());
        var participant = Assert.Single(created.GetProperty("participants").EnumerateArray());
        Assert.Equal(luis.Id, participant.GetProperty("userId").GetGuid());
        Assert.Equal("Luis", participant.GetProperty("name").GetString());
        Assert.Equal(60, created.GetProperty("reminderMinutesBefore").GetInt32());
        Assert.Equal(ana.Id, created.GetProperty("createdBy").GetProperty("userId").GetGuid());
        Assert.EndsWith("Z", created.GetProperty("createdAt").GetString());
        Assert.EndsWith("Z", created.GetProperty("updatedAt").GetString());

        var fetched = await luis.Client.GetFromJsonAsync<JsonElement>($"{EventsOf(group)}/{eventId}");
        Assert.Equal(created.ToString(), fetched.ToString());
    }

    [Fact]
    public async Task Create_WithOnlyTheRequiredFields_EndsOnItsStartDate()
    {
        var (ana, _, group) = await NewFamilyAsync();

        var created = await CreateEventAsync(ana, group, new { title = "Navidad", startDate = "2026-12-25" });

        Assert.Equal(("2026-12-25", "2026-12-25"), (created.StartDate, created.EndDate));
        Assert.Null(created.StartTime);
        Assert.Null(created.EndTime);
        Assert.Null(created.Notes);
        Assert.Null(created.Location);
        Assert.Null(created.ReminderMinutesBefore);
        Assert.Empty(created.Participants);
    }

    public static TheoryData<object, string> InvalidEvents => new()
    {
        { new { startDate = "2026-12-03" }, "title" },
        { new { title = new string('a', 201), startDate = "2026-12-03" }, "title" },
        { new { title = "Cita" }, "startDate" },
        { new { title = "Cita", startDate = "1999-12-31" }, "startDate" },
        { new { title = "Cita", startDate = "03/12/2026" }, "startDate" },
        { new { title = "Cita", startDate = "2026-12-03", notes = new string('a', 2001) }, "notes" },
        { new { title = "Cita", startDate = "2026-12-03", location = new string('a', 201) }, "location" },
        { new { title = "Cita", startDate = "2026-12-03", endDate = "2026-12-02" }, "endDate" },
        { new { title = "Cita", startDate = "2026-01-01", endDate = "2027-01-03" }, "endDate" },
        { new { title = "Cita", startDate = "2026-12-03", startTime = "17:00" }, "endTime" },
        { new { title = "Cita", startDate = "2026-12-03", endTime = "17:00" }, "startTime" },
        { new { title = "Cita", startDate = "2026-12-03", startTime = "17:00", endTime = "17:00" }, "endTime" },
        { new { title = "Cita", startDate = "2026-12-03", startTime = "5pm", endTime = "18:00" }, "startTime" },
        { new { title = "Cita", startDate = "2026-12-03", reminderMinutesBefore = 10 }, "reminderMinutesBefore" },
        { new { title = "Cita", startDate = "2026-12-03", startTime = "17:00", endTime = "18:00", reminderMinutesBefore = 10081 }, "reminderMinutesBefore" },
        { new { title = "Cita", startDate = "2026-12-03", participantIds = new[] { Guid.NewGuid() } }, "participantIds" },
        { new { title = "Cita", startDate = "2026-12-03", participantIds = new[] { "nadie" } }, "participantIds" },
    };

    [Theory]
    [MemberData(nameof(InvalidEvents))]
    public async Task Create_WithInvalidFields_Returns400(object body, string field)
    {
        var (ana, _, group) = await NewFamilyAsync();

        var response = await ana.Client.PostAsJsonAsync(EventsOf(group), body);

        await response.AssertValidationErrorAsync(field);
    }

    [Fact]
    public async Task Create_WithTheSameParticipantTwice_Returns400()
    {
        var (ana, luis, group) = await NewFamilyAsync();

        var response = await ana.Client.PostAsJsonAsync(EventsOf(group), new
        {
            title = "Cita", startDate = "2026-12-03", participantIds = new[] { luis.Id, luis.Id },
        });

        await response.AssertValidationErrorAsync("participantIds");
    }

    [Fact]
    public async Task Create_OverMidnight_IsFine()
    {
        var (ana, _, group) = await NewFamilyAsync();

        var created = await CreateEventAsync(ana, group, new
        {
            title = "Nochevieja", startDate = "2026-12-31", startTime = "22:00", endDate = "2027-01-01", endTime = "02:00",
        });

        Assert.Equal("2027-01-01", created.EndDate);
    }

    [Fact]
    public async Task Change_OnlyTheFieldsSent_AndNullClears()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var created = await CreateEventAsync(ana, group, new
        {
            title = "Tutoría", notes = "Notas", location = "Colegio", startDate = "2026-12-03", startTime = "17:00",
            endTime = "17:45", participantIds = new[] { luis.Id }, reminderMinutesBefore = 60,
        });

        var response = await luis.Client.PatchAsync($"{EventsOf(group)}/{created.EventId}", Json(
            """{ "title": null, "notes": null, "location": "Instituto", "participantIds": null, "reminderMinutesBefore": null }"""));

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var changed = (await response.Content.ReadFromJsonAsync<EventResponse>())!;
        Assert.Equal(("Tutoría", null, "Instituto", null), (changed.Title, changed.Notes, changed.Location, changed.ReminderMinutesBefore));
        Assert.Equal([luis.Id], changed.Participants.Select(p => p.UserId));

        // [] clears the participants; clearing one time only is an error: nothing is cleared for you
        changed = await (await luis.Client.PatchAsJsonAsync($"{EventsOf(group)}/{created.EventId}",
            new { participantIds = Array.Empty<Guid>() })).Content.ReadFromJsonAsync<EventResponse>();
        Assert.Empty(changed!.Participants);
        await (await ana.Client.PatchAsync($"{EventsOf(group)}/{created.EventId}", Json("""{ "endTime": null }""")))
            .AssertValidationErrorAsync("endTime");
        // Moving the start after the end
        await (await ana.Client.PatchAsJsonAsync($"{EventsOf(group)}/{created.EventId}", new { startDate = "2026-12-04" }))
            .AssertValidationErrorAsync("endDate");
    }

    [Fact]
    public async Task Delete_RemovesIt()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var created = await CreateEventAsync(ana, group, new { title = "Cita", startDate = "2026-12-03" });

        var response = await luis.Client.DeleteAsync($"{EventsOf(group)}/{created.EventId}");

        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
        await (await ana.Client.GetAsync($"{EventsOf(group)}/{created.EventId}")).AssertProblemAsync(HttpStatusCode.NotFound);
    }

    [Fact]
    public async Task List_HasTheEventsThatOverlapTheRange_InOrder()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var bridge = await CreateEventAsync(ana, group, new { title = "Puente", startDate = "2026-11-30", endDate = "2026-12-02" });
        var timed = await CreateEventAsync(ana, group, new { title = "Médico", startDate = "2026-12-03", startTime = "09:00", endTime = "10:00" });
        var early = await CreateEventAsync(ana, group, new { title = "Desayuno", startDate = "2026-12-03", startTime = "08:00", endTime = "08:30" });
        var wholeDay = await CreateEventAsync(ana, group, new { title = "Excursión", startDate = "2026-12-03" });
        var newYear = await CreateEventAsync(ana, group, new { title = "Nochevieja", startDate = "2026-12-31", endDate = "2027-01-01" });
        await CreateEventAsync(ana, group, new { title = "Noviembre", startDate = "2026-11-29" });
        await CreateEventAsync(ana, group, new { title = "Enero", startDate = "2027-01-02" });

        var december = await ListAsync(ana, group, "2026-12-01", "2026-12-31");

        Assert.Equal(
            [bridge.EventId, wholeDay.EventId, early.EventId, timed.EventId, newYear.EventId],
            december.Items.Select(e => e.EventId));
        await (await ana.Client.GetAsync($"{EventsOf(group)}?from=2026-12-01")).AssertValidationErrorAsync("to");
        await (await ana.Client.GetAsync($"{EventsOf(group)}?from=2026-01-01&to=2027-01-03")).AssertValidationErrorAsync("to");
    }

    // Isolation (ADR 0002) -----------------------------------------------------------------------------------------

    [Fact]
    public async Task EventEndpoints_ForNonMembers_Return404()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var created = await CreateEventAsync(ana, group, new { title = "Privada", startDate = "2026-12-03" });
        var stranger = factory.CreateUser("Extraño");
        var path = $"{EventsOf(group)}/{created.EventId}";

        await (await stranger.Client.GetAsync($"{EventsOf(group)}?from=2026-12-01&to=2026-12-31"))
            .AssertProblemAsync(HttpStatusCode.NotFound);
        await (await stranger.Client.PostAsJsonAsync(EventsOf(group), new { title = "Intrusa", startDate = "2026-12-03" }))
            .AssertProblemAsync(HttpStatusCode.NotFound);
        await (await stranger.Client.GetAsync(path)).AssertProblemAsync(HttpStatusCode.NotFound);
        await (await stranger.Client.PatchAsJsonAsync(path, new { title = "Robada" })).AssertProblemAsync(HttpStatusCode.NotFound);
        await (await stranger.Client.DeleteAsync(path)).AssertProblemAsync(HttpStatusCode.NotFound);

        Assert.Equal("Privada", (await ana.Client.GetFromJsonAsync<EventResponse>(path))!.Title);
    }

    [Fact]
    public async Task AMemberOfGroupA_CannotReachTheEventsOfGroupB()
    {
        var (ana, luis, casa) = await NewFamilyAsync();
        var piso = await luis.CreateGroupAsync("Piso");
        var pisos = await CreateEventAsync(luis, piso, new { title = "Del piso", startDate = "2026-12-03" });

        // Ana is in Casa only: Piso's list and its event are not found, even through her own group's path
        await (await ana.Client.GetAsync($"{EventsOf(piso)}?from=2026-12-01&to=2026-12-31"))
            .AssertProblemAsync(HttpStatusCode.NotFound);
        await (await ana.Client.GetAsync($"{EventsOf(piso)}/{pisos.EventId}")).AssertProblemAsync(HttpStatusCode.NotFound);
        await (await ana.Client.GetAsync($"{EventsOf(casa)}/{pisos.EventId}")).AssertProblemAsync(HttpStatusCode.NotFound);
        await (await ana.Client.DeleteAsync($"{EventsOf(casa)}/{pisos.EventId}")).AssertProblemAsync(HttpStatusCode.NotFound);
        Assert.Empty((await ListAsync(ana, casa, "2026-12-01", "2026-12-31")).Items);
    }

    [Fact]
    public async Task LeavingTheGroup_RemovesThemFromItsEvents()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var created = await CreateEventAsync(ana, group, new
        {
            title = "Tutoría", startDate = "2026-12-03", participantIds = new[] { ana.Id, luis.Id },
        });

        (await luis.Client.DeleteAsync($"/api/groups/{group.GroupId}/members/{luis.Id}")).EnsureSuccessStatusCode();

        var after = await ana.Client.GetFromJsonAsync<EventResponse>($"{EventsOf(group)}/{created.EventId}");
        Assert.Equal([ana.Id], after!.Participants.Select(p => p.UserId));
        // And they can't be added back while they're out
        await (await ana.Client.PatchAsJsonAsync($"{EventsOf(group)}/{created.EventId}", new { participantIds = new[] { luis.Id } }))
            .AssertValidationErrorAsync("participantIds");
    }

    // Helpers -----------------------------------------------------------------------------------------------------

    [Fact]
    public async Task TheLastMemberLeaving_DeletesTheGroupsEvents()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync();
        await CreateEventAsync(ana, group, new { title = "Cena", startDate = "2026-12-24", participantIds = new[] { ana.Id } });

        var response = await ana.Client.DeleteAsync($"/api/groups/{group.GroupId}/members/{ana.Id}");

        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
        var events = await factory.WithDbAsync(db => db.Events.CountAsync(e => e.GroupId == group.GroupId));
        Assert.Equal(0, events);
        var participants = await factory.WithDbAsync(db => db.EventParticipants.CountAsync(p => p.GroupId == group.GroupId));
        Assert.Equal(0, participants);
    }

    private static string EventsOf(GroupResponse group) => $"/api/groups/{group.GroupId}/events";

    private static StringContent Json(string json) => new(json, Encoding.UTF8, "application/json");

    private static async Task<EventResponse> CreateEventAsync(TestUser user, GroupResponse group, object body)
    {
        var response = await user.Client.PostAsJsonAsync(EventsOf(group), body);
        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        return (await response.Content.ReadFromJsonAsync<EventResponse>())!;
    }

    private static async Task<EventListResponse> ListAsync(TestUser user, GroupResponse group, string from, string to) =>
        (await user.Client.GetFromJsonAsync<EventListResponse>($"{EventsOf(group)}?from={from}&to={to}"))!;

    private async Task<(TestUser Ana, TestUser Luis, GroupResponse Group)> NewFamilyAsync()
    {
        var ana = factory.CreateUser("Ana");
        var luis = factory.CreateUser("Luis");
        var group = await ana.CreateGroupAsync();
        await luis.JoinAsync(ana, group.GroupId);
        return (ana, luis, group);
    }
}

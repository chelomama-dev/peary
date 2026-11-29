using System.Net;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;
using Peary.Api.Tests.Infrastructure;
using Peary.Application.Groups;
using Peary.Application.Shifts;

namespace Peary.Api.Tests;

[Collection(ApiCollection.Name)]
public class ShiftEndpointsTests(PearyApiFactory factory)
{
    private const string Types = "/api/me/shift-types";
    private const string MyShifts = "/api/me/shifts";

    // Shift types -------------------------------------------------------------------------------------------------

    [Fact]
    public async Task CreateType_ReturnsItWithALocation_AndListsByName()
    {
        var ana = factory.CreateUser("Ana");

        var response = await ana.Client.PostAsJsonAsync(Types, new
        {
            name = "Noche", code = "N", color = "#264653", startTime = "23:00", endTime = "07:00",
        });

        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        var night = await response.Content.ReadFromJsonAsync<JsonElement>();
        var id = night.GetProperty("shiftTypeId").GetGuid();
        Assert.Equal($"{Types}/{id}", response.Headers.Location?.OriginalString);
        Assert.Equal("Noche", night.GetProperty("name").GetString());
        Assert.Equal("N", night.GetProperty("code").GetString());
        Assert.Equal("#264653", night.GetProperty("color").GetString());
        Assert.Equal("23:00", night.GetProperty("startTime").GetString());
        Assert.Equal("07:00", night.GetProperty("endTime").GetString());

        await CreateTypeAsync(ana, "Libre", "L");
        var list = await ana.Client.GetFromJsonAsync<ShiftTypeListResponse>(Types);
        Assert.Equal(["Libre", "Noche"], list!.Items.Select(t => t.Name));
        Assert.Null(list.Items[0].StartTime);
    }

    public static TheoryData<object, string> InvalidTypes => new()
    {
        { new { code = "M", color = "#F4A261" }, "name" },
        { new { name = new string('a', 31), code = "M", color = "#F4A261" }, "name" },
        { new { name = "Mañana", code = "MAÑA", color = "#F4A261" }, "code" },
        { new { name = "Mañana", color = "#F4A261" }, "code" },
        { new { name = "Mañana", code = "M", color = "naranja" }, "color" },
        { new { name = "Mañana", code = "M" }, "color" },
        { new { name = "Mañana", code = "M", color = "#F4A261", startTime = "07:00" }, "endTime" },
        { new { name = "Mañana", code = "M", color = "#F4A261", endTime = "15:00" }, "startTime" },
        { new { name = "Mañana", code = "M", color = "#F4A261", startTime = "7am", endTime = "15:00" }, "startTime" },
    };

    [Theory]
    [MemberData(nameof(InvalidTypes))]
    public async Task CreateType_WithInvalidFields_Returns400(object body, string field)
    {
        var ana = factory.CreateUser("Ana");

        var response = await ana.Client.PostAsJsonAsync(Types, body);

        await response.AssertValidationErrorAsync(field);
    }

    [Fact]
    public async Task CreateType_WithANameAlreadyUsed_IgnoringCase_Returns400()
    {
        var ana = factory.CreateUser("Ana");
        await CreateTypeAsync(ana, "Noche", "N");

        var response = await ana.Client.PostAsJsonAsync(Types, new { name = "NOCHE", code = "N2", color = "#000000" });

        await response.AssertValidationErrorAsync("name");
        // Another user can have the same name
        await CreateTypeAsync(factory.CreateUser("Luis"), "Noche", "N");
    }

    [Fact]
    public async Task CreateType_The21st_Returns409()
    {
        var ana = factory.CreateUser("Ana");
        for (var i = 0; i < 20; i++)
        {
            await CreateTypeAsync(ana, $"Tipo {i}", $"{i}");
        }

        var response = await ana.Client.PostAsJsonAsync(Types, new { name = "Otro", code = "O", color = "#000000" });

        await response.AssertConflictAsync();
    }

    [Fact]
    public async Task ChangeType_OnlyTheFieldsSent_AndBothTimesNullRemoveTheHours()
    {
        var ana = factory.CreateUser("Ana");
        var morning = await CreateTypeAsync(ana, "Mañana", "M", start: "07:00", end: "15:00");

        var response = await ana.Client.PatchAsync($"{Types}/{morning.ShiftTypeId}",
            Json("""{ "name": "Mañanas", "code": null, "startTime": null, "endTime": null }"""));

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var changed = (await response.Content.ReadFromJsonAsync<ShiftTypeResponse>())!;
        Assert.Equal(("Mañanas", "M", null, null), (changed.Name, changed.Code, changed.StartTime, changed.EndTime));

        // Only one of the times: nothing is cleared for you
        await (await ana.Client.PatchAsync($"{Types}/{morning.ShiftTypeId}", Json("""{ "startTime": "07:00" }""")))
            .AssertValidationErrorAsync("endTime");
        // Renaming to its own name in another case is fine
        await (await ana.Client.PatchAsJsonAsync($"{Types}/{morning.ShiftTypeId}", new { name = "MAÑANAS" }))
            .EnsureSuccessStatusCode().Content.ReadAsStringAsync();
    }

    [Fact]
    public async Task ATypeOfAnotherUser_IsNotFound()
    {
        var ana = factory.CreateUser("Ana");
        var luis = factory.CreateUser("Luis");
        var anas = await CreateTypeAsync(ana, "Mañana", "M");

        await (await luis.Client.PatchAsJsonAsync($"{Types}/{anas.ShiftTypeId}", new { name = "Robado" }))
            .AssertProblemAsync(HttpStatusCode.NotFound);
        await (await luis.Client.DeleteAsync($"{Types}/{anas.ShiftTypeId}")).AssertProblemAsync(HttpStatusCode.NotFound);
        var luisTypes = await luis.Client.GetFromJsonAsync<ShiftTypeListResponse>(Types);
        Assert.Empty(luisTypes!.Items);

        // Nor can it be painted with
        await (await luis.Client.PutAsJsonAsync(MyShifts, new
            {
                days = new[] { new { date = "2026-12-01", shiftTypeId = (Guid?)anas.ShiftTypeId } },
            }))
            .AssertValidationErrorAsync("days[0].shiftTypeId");
    }

    [Fact]
    public async Task DeleteType_DeletesItsShifts_AndNoOthers()
    {
        var ana = factory.CreateUser("Ana");
        var morning = await CreateTypeAsync(ana, "Mañana", "M");
        var night = await CreateTypeAsync(ana, "Noche", "N");
        await PaintAsync(ana, ("2026-12-01", morning.ShiftTypeId), ("2026-12-02", night.ShiftTypeId));

        var response = await ana.Client.DeleteAsync($"{Types}/{morning.ShiftTypeId}");

        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
        var left = await ShiftsAsync(ana, "2026-12-01", "2026-12-31");
        Assert.Equal([("2026-12-02", night.ShiftTypeId)], left.Items.Select(s => (s.Date, s.ShiftTypeId)));
    }

    // My shifts ---------------------------------------------------------------------------------------------------

    [Fact]
    public async Task Paint_ThenReadBack_ByDate_OnlyTheRange()
    {
        var ana = factory.CreateUser("Ana");
        var morning = await CreateTypeAsync(ana, "Mañana", "M");
        var night = await CreateTypeAsync(ana, "Noche", "N");

        await PaintAsync(ana,
            ("2026-12-03", night.ShiftTypeId),
            ("2026-12-01", morning.ShiftTypeId),
            ("2026-11-30", morning.ShiftTypeId),
            ("2027-01-01", night.ShiftTypeId));

        var december = await ShiftsAsync(ana, "2026-12-01", "2026-12-31");
        Assert.Equal(
            [("2026-12-01", morning.ShiftTypeId), ("2026-12-03", night.ShiftTypeId)],
            december.Items.Select(s => (s.Date, s.ShiftTypeId)));

        // Repainting a day changes it, and days not sent stay
        await PaintAsync(ana, ("2026-12-01", night.ShiftTypeId));
        december = await ShiftsAsync(ana, "2026-12-01", "2026-12-31");
        Assert.Equal(
            [("2026-12-01", night.ShiftTypeId), ("2026-12-03", night.ShiftTypeId)],
            december.Items.Select(s => (s.Date, s.ShiftTypeId)));
    }

    [Fact]
    public async Task Paint_Null_ClearsTheDay()
    {
        var ana = factory.CreateUser("Ana");
        var morning = await CreateTypeAsync(ana, "Mañana", "M");
        await PaintAsync(ana, ("2026-12-01", morning.ShiftTypeId), ("2026-12-02", morning.ShiftTypeId));

        await PaintAsync(ana, ("2026-12-01", null), ("2026-12-05", null));

        var december = await ShiftsAsync(ana, "2026-12-01", "2026-12-31");
        Assert.Equal(["2026-12-02"], december.Items.Select(s => s.Date));
    }

    [Fact]
    public async Task Paint_WithAForeignType_ChangesNothing()
    {
        var ana = factory.CreateUser("Ana");
        var luis = factory.CreateUser("Luis");
        var morning = await CreateTypeAsync(ana, "Mañana", "M");
        var luisType = await CreateTypeAsync(luis, "Noche", "N");
        await PaintAsync(ana, ("2026-12-01", morning.ShiftTypeId));

        var response = await ana.Client.PutAsJsonAsync(MyShifts, new
        {
            days = new object[]
            {
                new { date = "2026-12-01", shiftTypeId = (Guid?)null },
                new { date = "2026-12-02", shiftTypeId = (Guid?)morning.ShiftTypeId },
                new { date = "2026-12-03", shiftTypeId = (Guid?)luisType.ShiftTypeId },
            },
        });

        await response.AssertValidationErrorAsync("days[2].shiftTypeId");
        var december = await ShiftsAsync(ana, "2026-12-01", "2026-12-31");
        Assert.Equal([("2026-12-01", morning.ShiftTypeId)], december.Items.Select(s => (s.Date, s.ShiftTypeId)));
    }

    [Fact]
    public async Task Paint_BadDays_Return400()
    {
        var ana = factory.CreateUser("Ana");
        var morning = await CreateTypeAsync(ana, "Mañana", "M");

        await (await ana.Client.PutAsJsonAsync(MyShifts, new { days = Array.Empty<object>() }))
            .AssertValidationErrorAsync("days");
        var tooMany = Enumerable.Range(0, 367)
            .Select(i => new { date = new DateOnly(2026, 1, 1).AddDays(i).ToString("yyyy-MM-dd"), shiftTypeId = (Guid?)null });
        await (await ana.Client.PutAsJsonAsync(MyShifts, new { days = tooMany })).AssertValidationErrorAsync("days");
        await (await ana.Client.PutAsJsonAsync(MyShifts, new
            {
                days = new[]
                {
                    new { date = "2026-12-01", shiftTypeId = (Guid?)morning.ShiftTypeId },
                    new { date = "2026-12-01", shiftTypeId = (Guid?)null },
                    new { date = "1999-12-31", shiftTypeId = (Guid?)null },
                    new { date = "01/12/2026", shiftTypeId = (Guid?)null },
                },
            }))
            .AssertValidationErrorAsync("days[1].date", "days[2].date", "days[3].date");
        // A missing shiftTypeId is not "clear the day": only an explicit null is.
        await (await ana.Client.PutAsJsonAsync(MyShifts, new { days = new[] { new { date = "2026-12-02" } } }))
            .AssertValidationErrorAsync("days[0].shiftTypeId");
    }

    [Theory]
    [InlineData("from=2026-12-01")]
    [InlineData("to=2026-12-31")]
    [InlineData("from=2026-12-31&to=2026-12-01")]
    [InlineData("from=2026-01-01&to=2027-01-03")]
    [InlineData("from=hoy&to=2026-12-31")]
    public async Task MyShifts_WithABadRange_Returns400(string query)
    {
        var ana = factory.CreateUser("Ana");

        var response = await ana.Client.GetAsync($"{MyShifts}?{query}");

        await response.AssertProblemAsync(HttpStatusCode.BadRequest);
    }

    // Sharing with a group (ADR 0004) ----------------------------------------------------------------------------

    [Fact]
    public async Task Membership_SharesShifts_IsOffByDefault_AndOnlyChangesTheCaller()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        Assert.All(group.Members, m => Assert.False(m.SharesShifts));

        var response = await luis.Client.PatchAsJsonAsync($"/api/groups/{group.GroupId}/membership", new { sharesShifts = true });

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var changed = (await response.Content.ReadFromJsonAsync<GroupResponse>())!;
        Assert.Equal("member", changed.MyRole);
        Assert.True(changed.Members.Single(m => m.UserId == luis.Id).SharesShifts);
        Assert.False(changed.Members.Single(m => m.UserId == ana.Id).SharesShifts);

        // null means "not sent"
        var unchanged = await (await luis.Client.PatchAsync($"/api/groups/{group.GroupId}/membership",
            Json("""{ "sharesShifts": null }"""))).Content.ReadFromJsonAsync<GroupResponse>();
        Assert.True(unchanged!.Members.Single(m => m.UserId == luis.Id).SharesShifts);

        await (await factory.CreateUser("Extraño").Client.PatchAsJsonAsync(
                $"/api/groups/{group.GroupId}/membership", new { sharesShifts = true }))
            .AssertProblemAsync(HttpStatusCode.NotFound);
    }

    [Fact]
    public async Task GroupShifts_OnlyFromMembersWhoShare_InGroupOrder_WithTheTypesTheyUse()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var marta = factory.CreateUser("Marta");
        await marta.JoinAsync(ana, group.GroupId);
        var stranger = factory.CreateUser("Extraño");

        var anaMorning = await CreateTypeAsync(ana, "Mañana", "M");
        var luisNight = await CreateTypeAsync(luis, "Noche", "N", start: "23:00", end: "07:00");
        var luisUnused = await CreateTypeAsync(luis, "Libre", "L");
        var strangerType = await CreateTypeAsync(stranger, "Tarde", "T");
        await PaintAsync(ana, ("2026-12-01", anaMorning.ShiftTypeId));
        await PaintAsync(luis, ("2026-12-02", luisNight.ShiftTypeId), ("2027-01-02", luisUnused.ShiftTypeId));
        await PaintAsync(stranger, ("2026-12-01", strangerType.ShiftTypeId));

        // Luis and Marta share, Ana doesn't
        await ShareAsync(luis, group);
        await ShareAsync(marta, group);

        var shifts = await GroupShiftsAsync(ana, group);

        Assert.Equal([luis.Id, marta.Id], shifts.Members.Select(m => m.UserId));
        var luisShifts = shifts.Members[0];
        Assert.Equal("Luis", luisShifts.Name);
        var type = Assert.Single(luisShifts.ShiftTypes);
        Assert.Equal((luisNight.ShiftTypeId, "Noche", "N", "23:00", "07:00"),
            (type.ShiftTypeId, type.Name, type.Code, type.StartTime, type.EndTime));
        Assert.Equal([("2026-12-02", luisNight.ShiftTypeId)], luisShifts.Days.Select(d => (d.Date, d.ShiftTypeId)));
        // Marta shares but has no shifts
        Assert.Empty(shifts.Members[1].ShiftTypes);
        Assert.Empty(shifts.Members[1].Days);
    }

    [Fact]
    public async Task GroupShifts_StopWhenTheMemberStopsSharingOrLeaves_AndOtherGroupsDoNotSeeThem()
    {
        var (ana, luis, casa) = await NewFamilyAsync();
        var piso = await luis.CreateGroupAsync("Piso");
        var night = await CreateTypeAsync(luis, "Noche", "N");
        await PaintAsync(luis, ("2026-12-02", night.ShiftTypeId));
        await ShareAsync(luis, casa);

        Assert.Single((await GroupShiftsAsync(ana, casa)).Members);
        // Shared with Casa only: Piso doesn't see them
        Assert.Empty((await GroupShiftsAsync(luis, piso)).Members);

        await (await luis.Client.PatchAsJsonAsync($"/api/groups/{casa.GroupId}/membership", new { sharesShifts = false }))
            .EnsureSuccessStatusCode().Content.ReadAsStringAsync();
        Assert.Empty((await GroupShiftsAsync(ana, casa)).Members);

        await ShareAsync(luis, casa);
        (await luis.Client.DeleteAsync($"/api/groups/{casa.GroupId}/members/{luis.Id}")).EnsureSuccessStatusCode();
        Assert.Empty((await GroupShiftsAsync(ana, casa)).Members);
    }

    [Fact]
    public async Task GroupShifts_ForNonMembers_Return404_AndCheckTheRange()
    {
        var (ana, _, group) = await NewFamilyAsync();
        var stranger = factory.CreateUser("Extraño");

        await (await stranger.Client.GetAsync($"/api/groups/{group.GroupId}/shifts?from=2026-12-01&to=2026-12-31"))
            .AssertProblemAsync(HttpStatusCode.NotFound);
        await (await ana.Client.GetAsync($"/api/groups/{group.GroupId}/shifts?from=2026-12-01"))
            .AssertValidationErrorAsync("to");
    }

    // Helpers -----------------------------------------------------------------------------------------------------

    private static StringContent Json(string json) => new(json, Encoding.UTF8, "application/json");

    private static async Task<ShiftTypeResponse> CreateTypeAsync(
        TestUser user, string name, string code, string color = "#F4A261", string? start = null, string? end = null)
    {
        var response = await user.Client.PostAsJsonAsync(Types, new { name, code, color, startTime = start, endTime = end });
        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        return (await response.Content.ReadFromJsonAsync<ShiftTypeResponse>())!;
    }

    private static async Task PaintAsync(TestUser user, params (string Date, Guid? ShiftTypeId)[] days)
    {
        var response = await user.Client.PutAsJsonAsync(MyShifts, new
        {
            days = days.Select(d => new { date = d.Date, shiftTypeId = d.ShiftTypeId }),
        });
        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
    }

    private static async Task<ShiftListResponse> ShiftsAsync(TestUser user, string from, string to) =>
        (await user.Client.GetFromJsonAsync<ShiftListResponse>($"{MyShifts}?from={from}&to={to}"))!;

    private static async Task ShareAsync(TestUser user, GroupResponse group) =>
        (await user.Client.PatchAsJsonAsync($"/api/groups/{group.GroupId}/membership", new { sharesShifts = true }))
            .EnsureSuccessStatusCode();

    private static async Task<GroupShiftsResponse> GroupShiftsAsync(TestUser user, GroupResponse group) =>
        (await user.Client.GetFromJsonAsync<GroupShiftsResponse>(
            $"/api/groups/{group.GroupId}/shifts?from=2026-12-01&to=2026-12-31"))!;

    private async Task<(TestUser Ana, TestUser Luis, GroupResponse Group)> NewFamilyAsync()
    {
        var ana = factory.CreateUser("Ana");
        var luis = factory.CreateUser("Luis");
        var group = await ana.CreateGroupAsync();
        await luis.JoinAsync(ana, group.GroupId);
        return (ana, luis, await ana.Client.GetFromJsonAsync<GroupResponse>($"/api/groups/{group.GroupId}") ?? group);
    }
}

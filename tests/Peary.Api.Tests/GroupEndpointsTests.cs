using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using Peary.Api.Tests.Infrastructure;
using Peary.Application.Groups;

namespace Peary.Api.Tests;

[Collection(ApiCollection.Name)]
public class GroupEndpointsTests(PearyApiFactory factory)
{
    [Fact]
    public async Task CreateGroup_MakesTheCallerItsFirstAdmin()
    {
        var ana = factory.CreateUser("Ana");

        var response = await ana.Client.PostAsJsonAsync("/api/groups", new { name = " Casa ", timeZone = "Europe/Madrid" });

        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        var group = await response.Content.ReadFromJsonAsync<JsonElement>();
        var groupId = group.GetProperty("groupId").GetGuid();
        Assert.Equal($"/api/groups/{groupId}", response.Headers.Location?.OriginalString);
        Assert.Equal("Casa", group.GetProperty("name").GetString());
        Assert.Equal("Europe/Madrid", group.GetProperty("timeZone").GetString());
        Assert.Equal("admin", group.GetProperty("myRole").GetString());
        Assert.EndsWith("Z", group.GetProperty("createdAt").GetString());
        var member = Assert.Single(group.GetProperty("members").EnumerateArray());
        Assert.Equal(ana.Id, member.GetProperty("userId").GetGuid());
        Assert.Equal("Ana", member.GetProperty("name").GetString());
        Assert.Equal(ana.Email, member.GetProperty("email").GetString());
        Assert.Equal("admin", member.GetProperty("role").GetString());
        Assert.EndsWith("Z", member.GetProperty("joinedAt").GetString());
    }

    [Theory]
    [InlineData("", "Europe/Madrid", "name")]
    [InlineData("   ", "Europe/Madrid", "name")]
    [InlineData("A name that is way too long for a group, sixty-one characters", "Europe/Madrid", "name")]
    [InlineData("Casa", "Mars/Olympus_Mons", "timeZone")]
    [InlineData("Casa", "Romance Standard Time", "timeZone")]
    [InlineData("Casa", null, "timeZone")]
    public async Task CreateGroup_WithInvalidFields_Returns400(string? name, string? timeZone, string field)
    {
        var response = await factory.CreateUser().Client.PostAsJsonAsync("/api/groups", new { name, timeZone });

        await response.AssertValidationErrorAsync(field);
    }

    [Fact]
    public async Task CreateGroup_WithMalformedJson_Returns400()
    {
        var response = await factory.CreateUser().Client.PostAsync(
            "/api/groups", new StringContent("{ \"name\": ", System.Text.Encoding.UTF8, "application/json"));

        await response.AssertProblemAsync(HttpStatusCode.BadRequest);
    }

    [Fact]
    public async Task GetGroup_ListsMembersByJoinDate()
    {
        var ana = factory.CreateUser("Ana");
        var luis = factory.CreateUser("Luis");
        var group = await ana.CreateGroupAsync();
        await luis.JoinAsync(ana, group.GroupId);

        var fetched = await luis.Client.GetFromJsonAsync<GroupResponse>($"/api/groups/{group.GroupId}");

        Assert.Equal("member", fetched!.MyRole);
        Assert.Equal([ana.Id, luis.Id], fetched.Members.Select(m => m.UserId));
        Assert.Equal(["admin", "member"], fetched.Members.Select(m => m.Role));
    }

    [Fact]
    public async Task GroupEndpoints_ForNonMembers_Return404LikeAMissingGroup()
    {
        var ana = factory.CreateUser("Ana");
        var stranger = factory.CreateUser("Extraño");
        var group = await ana.CreateGroupAsync();
        var path = $"/api/groups/{group.GroupId}";

        HttpResponseMessage[] responses =
        [
            await stranger.Client.GetAsync(path),
            await stranger.Client.PatchAsJsonAsync(path, new { name = "Mía" }),
            await stranger.Client.PatchAsJsonAsync($"{path}/members/{ana.Id}", new { role = "member" }),
            await stranger.Client.DeleteAsync($"{path}/members/{ana.Id}"),
            await stranger.Client.GetAsync($"{path}/invitations"),
            await stranger.Client.PostAsJsonAsync($"{path}/invitations", new { email = "x@example.com" }),
            await stranger.Client.DeleteAsync($"{path}/invitations/{Guid.NewGuid()}"),
            await stranger.Client.GetAsync($"/api/groups/{Guid.NewGuid()}"),
        ];

        foreach (var response in responses)
        {
            await response.AssertProblemAsync(HttpStatusCode.NotFound);
        }
        // Nothing changed
        var unchanged = await ana.Client.GetFromJsonAsync<GroupResponse>(path);
        Assert.Equal("Casa", unchanged!.Name);
        Assert.Single(unchanged.Members);
    }

    [Fact]
    public async Task AdminEndpoints_ForPlainMembers_Return403()
    {
        var ana = factory.CreateUser("Ana");
        var luis = factory.CreateUser("Luis");
        var group = await ana.CreateGroupAsync();
        await luis.JoinAsync(ana, group.GroupId);
        var path = $"/api/groups/{group.GroupId}";

        HttpResponseMessage[] responses =
        [
            await luis.Client.PatchAsJsonAsync(path, new { name = "Mía" }),
            await luis.Client.PatchAsJsonAsync($"{path}/members/{luis.Id}", new { role = "admin" }),
            await luis.Client.DeleteAsync($"{path}/members/{ana.Id}"),
            await luis.Client.GetAsync($"{path}/invitations"),
            await luis.Client.PostAsJsonAsync($"{path}/invitations", new { email = "x@example.com" }),
        ];

        foreach (var response in responses)
        {
            await response.AssertProblemAsync(HttpStatusCode.Forbidden);
        }
    }

    [Fact]
    public async Task ChangeGroup_ChangesOnlyTheFieldsSent()
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync("Casa", "Europe/Madrid");
        var path = $"/api/groups/{group.GroupId}";

        var renamed = await (await ana.Client.PatchAsJsonAsync(path, new { name = "Casa de Ana" }))
            .Content.ReadFromJsonAsync<GroupResponse>();
        var moved = await (await ana.Client.PatchAsJsonAsync(path, new { timeZone = "Atlantic/Canary" }))
            .Content.ReadFromJsonAsync<GroupResponse>();

        Assert.Equal(("Casa de Ana", "Europe/Madrid"), (renamed!.Name, renamed.TimeZone));
        Assert.Equal(("Casa de Ana", "Atlantic/Canary"), (moved!.Name, moved.TimeZone));
    }

    [Fact]
    public async Task ChangeGroup_WithNullFields_LeavesThemAsTheyAre()
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync("Casa", "Europe/Madrid");

        var response = await ana.Client.PatchAsJsonAsync(
            $"/api/groups/{group.GroupId}", new { name = (string?)null, timeZone = (string?)null });

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var unchanged = await response.Content.ReadFromJsonAsync<GroupResponse>();
        Assert.Equal(("Casa", "Europe/Madrid"), (unchanged!.Name, unchanged.TimeZone));
    }

    [Fact]
    public async Task GetGroup_AMemberWithoutNameOrEmail_HasThemAsNull()
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();
        var id = Guid.NewGuid();
        var anonymousEmail = $"anon-{id:N}@example.com";
        // Joins with an email in the token, which later comes without name or email claims
        await new TestUser(id, null, anonymousEmail, factory.CreateClient(TestTokens.Create(
            PearyApiFactory.ValidToken() with { ObjectId = id, Name = null, Email = anonymousEmail })))
            .JoinAsync(ana, group.GroupId);
        await factory.CreateClient(TestTokens.Create(
            PearyApiFactory.ValidToken() with { ObjectId = id, Name = null, Email = null })).GetAsync("/api/me");

        var json = await ana.Client.GetFromJsonAsync<JsonElement>($"/api/groups/{group.GroupId}");

        var member = json.GetProperty("members")[1];
        Assert.Equal(id, member.GetProperty("userId").GetGuid());
        Assert.Equal(JsonValueKind.Null, member.GetProperty("name").ValueKind);
        Assert.Equal(JsonValueKind.Null, member.GetProperty("email").ValueKind);
    }

    [Fact]
    public async Task ChangeGroup_WithInvalidFields_Returns400()
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();

        var response = await ana.Client.PatchAsJsonAsync(
            $"/api/groups/{group.GroupId}", new { name = "", timeZone = "Nowhere" });

        await response.AssertValidationErrorAsync("name", "timeZone");
    }

    [Fact]
    public async Task ChangeRole_PromotesAndDemotes()
    {
        var ana = factory.CreateUser("Ana");
        var luis = factory.CreateUser("Luis");
        var group = await ana.CreateGroupAsync();
        await luis.JoinAsync(ana, group.GroupId);
        var path = $"/api/groups/{group.GroupId}/members";

        var promoted = await ana.Client.PatchAsJsonAsync($"{path}/{luis.Id}", new { role = "admin" });
        // Now that Luis is an admin too, Ana can step down
        var demoted = await ana.Client.PatchAsJsonAsync($"{path}/{ana.Id}", new { role = "member" });

        Assert.Equal(HttpStatusCode.OK, promoted.StatusCode);
        var result = await demoted.Content.ReadFromJsonAsync<GroupResponse>();
        Assert.Equal("member", result!.MyRole);
        Assert.Equal(["member", "admin"], result.Members.Select(m => m.Role));
    }

    [Fact]
    public async Task ChangeRole_OfTheLastAdmin_Returns409()
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();

        var response = await ana.Client.PatchAsJsonAsync(
            $"/api/groups/{group.GroupId}/members/{ana.Id}", new { role = "member" });

        await response.AssertConflictAsync();
    }

    [Theory]
    [InlineData("owner")]
    [InlineData(null)]
    public async Task ChangeRole_WithInvalidRole_Returns400(string? role)
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();

        var response = await ana.Client.PatchAsJsonAsync(
            $"/api/groups/{group.GroupId}/members/{ana.Id}", new { role });

        await response.AssertValidationErrorAsync("role");
    }

    [Fact]
    public async Task ChangeRole_OfSomeoneWhoIsNotAMember_Returns404()
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();

        var response = await ana.Client.PatchAsJsonAsync(
            $"/api/groups/{group.GroupId}/members/{Guid.NewGuid()}", new { role = "admin" });

        await response.AssertProblemAsync(HttpStatusCode.NotFound);
    }

    [Fact]
    public async Task RemoveMember_ByAdmin_TakesThemOut()
    {
        var ana = factory.CreateUser("Ana");
        var luis = factory.CreateUser("Luis");
        var group = await ana.CreateGroupAsync();
        await luis.JoinAsync(ana, group.GroupId);

        var response = await ana.Client.DeleteAsync($"/api/groups/{group.GroupId}/members/{luis.Id}");

        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await luis.Client.GetAsync($"/api/groups/{group.GroupId}")).StatusCode);
        Assert.Empty((await luis.GetMeAsync()).Groups);
    }

    [Fact]
    public async Task Leave_AsAPlainMember_Returns204()
    {
        var ana = factory.CreateUser("Ana");
        var luis = factory.CreateUser("Luis");
        var group = await ana.CreateGroupAsync();
        await luis.JoinAsync(ana, group.GroupId);

        var response = await luis.Client.DeleteAsync($"/api/groups/{group.GroupId}/members/{luis.Id}");

        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
        var remaining = await ana.Client.GetFromJsonAsync<GroupResponse>($"/api/groups/{group.GroupId}");
        Assert.Equal([ana.Id], remaining!.Members.Select(m => m.UserId));
    }

    [Fact]
    public async Task Leave_AsTheLastAdminWithOthersLeft_Returns409()
    {
        var ana = factory.CreateUser("Ana");
        var luis = factory.CreateUser("Luis");
        var group = await ana.CreateGroupAsync();
        await luis.JoinAsync(ana, group.GroupId);

        var response = await ana.Client.DeleteAsync($"/api/groups/{group.GroupId}/members/{ana.Id}");

        await response.AssertConflictAsync();
    }

    [Fact]
    public async Task Leave_AsTheLastMember_DeletesTheGroupAndItsInvitations()
    {
        var ana = factory.CreateUser("Ana");
        var luis = factory.CreateUser("Luis");
        var group = await ana.CreateGroupAsync();
        await ana.InviteAsync(group.GroupId, luis.Email);

        var response = await ana.Client.DeleteAsync($"/api/groups/{group.GroupId}/members/{ana.Id}");

        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await ana.Client.GetAsync($"/api/groups/{group.GroupId}")).StatusCode);
        Assert.Empty((await ana.GetMeAsync()).Groups);
        Assert.Empty((await luis.GetMeAsync()).Invitations);
    }
}

using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using Peary.Api.Tests.Infrastructure;

namespace Peary.Api.Tests;

[Collection(ApiCollection.Name)]
public class MeEndpointsTests(PearyApiFactory factory)
{
    [Fact]
    public async Task GetMe_FirstCall_CreatesTheUserWithNoGroups()
    {
        var user = factory.CreateUser("Ana", "Ana.Example@Example.com ");

        var me = await user.GetMeAsync();

        Assert.Equal(user.Id, me.UserId);
        Assert.Equal("Ana", me.Name);
        Assert.Equal("ana.example@example.com", me.Email);
        Assert.Empty(me.Groups);
        Assert.Empty(me.Invitations);
    }

    [Fact]
    public async Task GetMe_RefreshesNameAndEmailFromTheToken()
    {
        var id = Guid.NewGuid();
        await ClientFor(id, "Ana", "ana.old@example.com").GetAsync("/api/me");

        var response = await ClientFor(id, "Ana María", "ana.new@example.com").GetAsync("/api/me");

        var me = await response.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal("Ana María", me.GetProperty("name").GetString());
        Assert.Equal("ana.new@example.com", me.GetProperty("email").GetString());
    }

    [Fact]
    public async Task GetMe_ListsGroupsByNameWithRoleAndMemberCount()
    {
        var ana = factory.CreateUser("Ana");
        var luis = factory.CreateUser("Luis");
        var piso = await ana.CreateGroupAsync("piso");
        var casa = await luis.CreateGroupAsync("Casa");
        await ana.JoinAsync(luis, casa.GroupId);

        var response = await ana.Client.GetAsync("/api/me");

        // The wire format, field by field (docs/api.md)
        var groups = (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("groups");
        Assert.Equal(2, groups.GetArrayLength());
        Assert.Equal(casa.GroupId, groups[0].GetProperty("groupId").GetGuid());
        Assert.Equal("Casa", groups[0].GetProperty("name").GetString());
        Assert.Equal("member", groups[0].GetProperty("role").GetString());
        Assert.Equal(2, groups[0].GetProperty("memberCount").GetInt32());
        Assert.Equal(piso.GroupId, groups[1].GetProperty("groupId").GetGuid());
        Assert.Equal("admin", groups[1].GetProperty("role").GetString());
        Assert.Equal(1, groups[1].GetProperty("memberCount").GetInt32());
    }

    [Fact]
    public async Task GetMe_ListsOpenInvitationsSentToMyEmail()
    {
        var luis = factory.CreateUser("Luis");
        var ana = factory.CreateUser("Ana");
        var group = await luis.CreateGroupAsync("Piso de la abuela");
        var invitation = await luis.InviteAsync(group.GroupId, ana.Email.ToUpperInvariant());

        var response = await ana.Client.GetAsync("/api/me");

        var invitations = (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("invitations");
        var item = Assert.Single(invitations.EnumerateArray());
        Assert.Equal(invitation.InvitationId, item.GetProperty("invitationId").GetGuid());
        Assert.Equal(group.GroupId, item.GetProperty("group").GetProperty("groupId").GetGuid());
        Assert.Equal("Piso de la abuela", item.GetProperty("group").GetProperty("name").GetString());
        Assert.Equal("Luis", item.GetProperty("invitedBy").GetString());
        Assert.EndsWith("Z", item.GetProperty("expiresAt").GetString());
    }

    [Fact]
    public async Task RegisterDevice_StoresAndReplacesTheToken_ThenDeleteIsIdempotent()
    {
        var user = factory.CreateUser();
        var installationId = Guid.NewGuid();
        var path = $"/api/me/devices/{installationId}";

        var first = await user.Client.PutAsJsonAsync(path, new { platform = "android", pushToken = "token-1" });
        var second = await user.Client.PutAsJsonAsync(path, new { platform = "android", pushToken = "token-2" });
        var delete = await user.Client.DeleteAsync(path);
        var deleteAgain = await user.Client.DeleteAsync(path);

        Assert.Equal(HttpStatusCode.NoContent, first.StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, second.StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, delete.StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, deleteAgain.StatusCode);
    }

    [Fact]
    public async Task RegisterDevice_WithBadPlatformAndNoToken_Returns400()
    {
        var user = factory.CreateUser();

        var response = await user.Client.PutAsJsonAsync(
            $"/api/me/devices/{Guid.NewGuid()}", new { platform = "windows-phone", pushToken = "" });

        await response.AssertValidationErrorAsync("platform", "pushToken");
    }

    private HttpClient ClientFor(Guid id, string name, string email) =>
        factory.CreateClient(TestTokens.Create(PearyApiFactory.ValidToken() with
        {
            ObjectId = id, Name = name, Email = email,
        }));
}

using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using Peary.Api.Tests.Infrastructure;
using Peary.Application.Groups;
using Peary.Application.Invitations;

namespace Peary.Api.Tests;

[Collection(ApiCollection.Name)]
public class InvitationEndpointsTests(PearyApiFactory factory)
{
    [Fact]
    public async Task Invite_CreatesAnInvitationForTheNormalizedAddress()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync();
        var email = $"Lucia-{Guid.NewGuid():N}@Example.com";

        var response = await ana.Client.PostAsJsonAsync(
            $"/api/groups/{group.GroupId}/invitations", new { email = $"  {email} " });

        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        var invitation = await response.Content.ReadFromJsonAsync<JsonElement>();
        var id = invitation.GetProperty("invitationId").GetGuid();
        Assert.Equal($"/api/groups/{group.GroupId}/invitations/{id}", response.Headers.Location?.OriginalString);
        Assert.Equal(email.ToLowerInvariant(), invitation.GetProperty("email").GetString());
        Assert.Equal("Ana", invitation.GetProperty("invitedBy").GetString());
        var createdAt = invitation.GetProperty("createdAt").GetDateTime();
        var expiresAt = invitation.GetProperty("expiresAt").GetDateTime();
        Assert.Equal(TimeSpan.FromDays(7), expiresAt - createdAt);
    }

    [Fact]
    public async Task Invite_TheSameAddressAgain_RenewsTheOpenInvitationWith200()
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();
        var email = $"lucia-{Guid.NewGuid():N}@example.com";
        var first = await ana.InviteAsync(group.GroupId, email);

        var response = await ana.Client.PostAsJsonAsync(
            $"/api/groups/{group.GroupId}/invitations", new { email = email.ToUpperInvariant() });

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var renewed = await response.Content.ReadFromJsonAsync<InvitationResponse>();
        Assert.Equal(first.InvitationId, renewed!.InvitationId);
        Assert.Equal(first.CreatedAt, renewed.CreatedAt);
        Assert.True(renewed.ExpiresAt >= first.ExpiresAt);
        var list = await ana.Client.GetFromJsonAsync<InvitationListResponse>($"/api/groups/{group.GroupId}/invitations");
        Assert.Single(list!.Items);
    }

    [Fact]
    public async Task Invite_AnAddressThatBelongsToAMember_Returns409()
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();

        var response = await ana.Client.PostAsJsonAsync(
            $"/api/groups/{group.GroupId}/invitations", new { email = ana.Email.ToUpperInvariant() });

        await response.AssertConflictAsync();
    }

    [Theory]
    [InlineData("")]
    [InlineData("not-an-email")]
    [InlineData("Lucía <lucia@example.com>")]
    [InlineData(null)]
    public async Task Invite_WithInvalidEmail_Returns400(string? email)
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();

        var response = await ana.Client.PostAsJsonAsync($"/api/groups/{group.GroupId}/invitations", new { email });

        await response.AssertValidationErrorAsync("email");
    }

    [Fact]
    public async Task ListInvitations_NewestFirst()
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();
        var older = await ana.InviteAsync(group.GroupId, $"a-{Guid.NewGuid():N}@example.com");
        var newer = await ana.InviteAsync(group.GroupId, $"b-{Guid.NewGuid():N}@example.com");

        var list = await ana.Client.GetFromJsonAsync<InvitationListResponse>($"/api/groups/{group.GroupId}/invitations");

        Assert.Equal([newer.InvitationId, older.InvitationId], list!.Items.Select(i => i.InvitationId));
    }

    [Fact]
    public async Task SecondUser_AcceptsTheInvitation_AndJoinsAsMember()
    {
        var ana = factory.CreateUser("Ana");
        var lucia = factory.CreateUser("Lucía");
        var group = await ana.CreateGroupAsync("Casa");
        var invitation = await ana.InviteAsync(group.GroupId, lucia.Email);

        var response = await lucia.Client.PostAsync($"/api/invitations/{invitation.InvitationId}/accept", null);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var joined = await response.Content.ReadFromJsonAsync<GroupResponse>();
        Assert.Equal(group.GroupId, joined!.GroupId);
        Assert.Equal("member", joined.MyRole);
        Assert.Equal([ana.Id, lucia.Id], joined.Members.Select(m => m.UserId));
        Assert.Equal("Lucía", joined.Members[1].Name);

        var me = await lucia.GetMeAsync();
        Assert.Equal(group.GroupId, Assert.Single(me.Groups).GroupId);
        Assert.Empty(me.Invitations);
        var open = await ana.Client.GetFromJsonAsync<InvitationListResponse>($"/api/groups/{group.GroupId}/invitations");
        Assert.Empty(open!.Items);
    }

    [Fact]
    public async Task Decline_DeletesTheInvitation()
    {
        var ana = factory.CreateUser();
        var lucia = factory.CreateUser("Lucía");
        var group = await ana.CreateGroupAsync();
        var invitation = await ana.InviteAsync(group.GroupId, lucia.Email);

        var response = await lucia.Client.PostAsync($"/api/invitations/{invitation.InvitationId}/decline", null);

        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
        Assert.Empty((await lucia.GetMeAsync()).Invitations);
        var accept = await lucia.Client.PostAsync($"/api/invitations/{invitation.InvitationId}/accept", null);
        await accept.AssertProblemAsync(HttpStatusCode.NotFound);
    }

    [Fact]
    public async Task AcceptOrDecline_AnInvitationSentToSomeoneElse_Returns404()
    {
        var ana = factory.CreateUser();
        var lucia = factory.CreateUser("Lucía");
        var intruder = factory.CreateUser("Intruso");
        var group = await ana.CreateGroupAsync();
        var invitation = await ana.InviteAsync(group.GroupId, lucia.Email);

        var accept = await intruder.Client.PostAsync($"/api/invitations/{invitation.InvitationId}/accept", null);
        var decline = await intruder.Client.PostAsync($"/api/invitations/{invitation.InvitationId}/decline", null);
        var missing = await intruder.Client.PostAsync($"/api/invitations/{Guid.NewGuid()}/accept", null);

        await accept.AssertProblemAsync(HttpStatusCode.NotFound);
        await decline.AssertProblemAsync(HttpStatusCode.NotFound);
        await missing.AssertProblemAsync(HttpStatusCode.NotFound);
        // Still there for Lucía
        Assert.Single((await lucia.GetMeAsync()).Invitations);
    }

    [Fact]
    public async Task Cancel_RemovesTheInvitation_AndItCanNoLongerBeAccepted()
    {
        var ana = factory.CreateUser();
        var lucia = factory.CreateUser("Lucía");
        var group = await ana.CreateGroupAsync();
        var invitation = await ana.InviteAsync(group.GroupId, lucia.Email);

        var cancel = await ana.Client.DeleteAsync($"/api/groups/{group.GroupId}/invitations/{invitation.InvitationId}");
        var accept = await lucia.Client.PostAsync($"/api/invitations/{invitation.InvitationId}/accept", null);

        Assert.Equal(HttpStatusCode.NoContent, cancel.StatusCode);
        await accept.AssertProblemAsync(HttpStatusCode.NotFound);
    }

    [Fact]
    public async Task Cancel_AnInvitationOfAnotherGroup_Returns404()
    {
        // Admin of both groups: the invitation ID must still be looked up within the group of the URL
        var ana = factory.CreateUser();
        var casa = await ana.CreateGroupAsync("Casa");
        var piso = await ana.CreateGroupAsync("Piso");
        var invitation = await ana.InviteAsync(piso.GroupId, $"x-{Guid.NewGuid():N}@example.com");

        var response = await ana.Client.DeleteAsync($"/api/groups/{casa.GroupId}/invitations/{invitation.InvitationId}");

        await response.AssertProblemAsync(HttpStatusCode.NotFound);
        var list = await ana.Client.GetFromJsonAsync<InvitationListResponse>($"/api/groups/{piso.GroupId}/invitations");
        Assert.Single(list!.Items);
    }

    [Fact]
    public async Task ListInviteOrCancel_AsAPlainMember_Returns403()
    {
        var ana = factory.CreateUser();
        var luis = factory.CreateUser("Luis");
        var group = await ana.CreateGroupAsync();
        await luis.JoinAsync(ana, group.GroupId);
        var invitation = await ana.InviteAsync(group.GroupId, $"x-{Guid.NewGuid():N}@example.com");
        var path = $"/api/groups/{group.GroupId}/invitations";

        var list = await luis.Client.GetAsync(path);
        var invite = await luis.Client.PostAsJsonAsync(path, new { email = $"y-{Guid.NewGuid():N}@example.com" });
        var cancel = await luis.Client.DeleteAsync($"{path}/{invitation.InvitationId}");

        await list.AssertProblemAsync(HttpStatusCode.Forbidden);
        await invite.AssertProblemAsync(HttpStatusCode.Forbidden);
        await cancel.AssertProblemAsync(HttpStatusCode.Forbidden);
        var open = await ana.Client.GetFromJsonAsync<InvitationListResponse>(path);
        Assert.Equal(invitation.InvitationId, Assert.Single(open!.Items).InvitationId);
    }

    [Fact]
    public async Task AnExpiredInvitation_IsHidden_CantBeAnswered_AndInvitingAgainReplacesIt()
    {
        var ana = factory.CreateUser();
        var lucia = factory.CreateUser("Lucía");
        var group = await ana.CreateGroupAsync();
        var expired = await ana.InviteAsync(group.GroupId, lucia.Email);
        await factory.ExpireInvitationAsync(expired.InvitationId, TimeSpan.FromMinutes(1));

        var list = await ana.Client.GetFromJsonAsync<InvitationListResponse>($"/api/groups/{group.GroupId}/invitations");
        var me = await lucia.GetMeAsync();
        var accept = await lucia.Client.PostAsync($"/api/invitations/{expired.InvitationId}/accept", null);
        var decline = await lucia.Client.PostAsync($"/api/invitations/{expired.InvitationId}/decline", null);

        Assert.Empty(list!.Items);
        Assert.Empty(me.Invitations);
        await accept.AssertProblemAsync(HttpStatusCode.NotFound);
        await decline.AssertProblemAsync(HttpStatusCode.NotFound);

        var again = await ana.Client.PostAsJsonAsync(
            $"/api/groups/{group.GroupId}/invitations", new { email = lucia.Email });

        Assert.Equal(HttpStatusCode.Created, again.StatusCode);
        var renewed = await again.Content.ReadFromJsonAsync<InvitationResponse>();
        Assert.NotEqual(expired.InvitationId, renewed!.InvitationId);
        Assert.True(renewed.CreatedAt > expired.CreatedAt - Peary.Domain.Invitations.Invitation.Lifetime);
        Assert.True(renewed.CreatedAt > DateTime.UtcNow.AddMinutes(-5));
        Assert.Equal(renewed.InvitationId, Assert.Single((await lucia.GetMeAsync()).Invitations).InvitationId);
        // The old ID stays dead: only the new invitation can be accepted
        var oldAccept = await lucia.Client.PostAsync($"/api/invitations/{expired.InvitationId}/accept", null);
        await oldAccept.AssertProblemAsync(HttpStatusCode.NotFound);
    }

    [Fact]
    public async Task InvitedBy_IsNull_WhenTheInviterHasNoName()
    {
        var nameless = factory.CreateUser(name: null);
        var lucia = factory.CreateUser("Lucía");
        var group = await nameless.CreateGroupAsync();

        var invite = await nameless.Client.PostAsJsonAsync(
            $"/api/groups/{group.GroupId}/invitations", new { email = lucia.Email });
        var list = await nameless.Client.GetFromJsonAsync<JsonElement>($"/api/groups/{group.GroupId}/invitations");
        var me = await lucia.Client.GetFromJsonAsync<JsonElement>("/api/me");

        // Present and null, not left out (docs/api.md: nullable fields are always there)
        Assert.Equal(JsonValueKind.Null, (await invite.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("invitedBy").ValueKind);
        Assert.Equal(JsonValueKind.Null, list.GetProperty("items")[0].GetProperty("invitedBy").ValueKind);
        Assert.Equal(JsonValueKind.Null, me.GetProperty("invitations")[0].GetProperty("invitedBy").ValueKind);
    }
}


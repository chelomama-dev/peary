using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Peary.Api.Tests.Infrastructure;
using Peary.Application.Attachments;
using Peary.Application.Events;
using Peary.Domain.Shifts;
using Peary.Domain.Tasks;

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

    [Fact]
    public async Task GetMe_LeavesOutInvitationsToGroupsIAlreadyBelongTo()
    {
        // Ana joined Casa with her old address; an invitation to her new one is still open
        var luis = factory.CreateUser("Luis");
        var id = Guid.NewGuid();
        var oldEmail = $"ana-old-{id:N}@example.com";
        var newEmail = $"ana-new-{id:N}@example.com";
        var casa = await luis.CreateGroupAsync("Casa");
        var piso = await luis.CreateGroupAsync("Piso");
        var withOldEmail = new TestUser(id, "Ana", oldEmail, ClientFor(id, "Ana", oldEmail));
        await withOldEmail.JoinAsync(luis, casa.GroupId);
        await luis.InviteAsync(casa.GroupId, newEmail);
        var toPiso = await luis.InviteAsync(piso.GroupId, newEmail);

        var me = await ClientFor(id, "Ana", newEmail).GetFromJsonAsync<JsonElement>("/api/me");

        var invitation = Assert.Single(me.GetProperty("invitations").EnumerateArray());
        Assert.Equal(toPiso.InvitationId, invitation.GetProperty("invitationId").GetGuid());
    }

    [Fact]
    public async Task GetMe_ListsInvitationsNewestFirst()
    {
        var luis = factory.CreateUser("Luis");
        var ana = factory.CreateUser("Ana");
        var older = await luis.InviteAsync((await luis.CreateGroupAsync("Casa")).GroupId, ana.Email);
        var newer = await luis.InviteAsync((await luis.CreateGroupAsync("Piso")).GroupId, ana.Email);

        var me = await ana.GetMeAsync();

        Assert.Equal([newer.InvitationId, older.InvitationId], me.Invitations.Select(i => i.InvitationId));
    }

    [Fact]
    public async Task GetMe_WithoutNameOrEmailClaims_ReturnsThemAsNull()
    {
        var response = await factory.CreateClient(TestTokens.Create(PearyApiFactory.ValidToken() with
        {
            Name = null, Email = null,
        })).GetAsync("/api/me");

        var me = await response.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal(JsonValueKind.Null, me.GetProperty("name").ValueKind);
        Assert.Equal(JsonValueKind.Null, me.GetProperty("email").ValueKind);
        Assert.Empty(me.GetProperty("invitations").EnumerateArray());
    }

    [Fact]
    public async Task RegisterDevice_WithAnEmptyInstallationId_Returns400()
    {
        var user = factory.CreateUser();

        var response = await user.Client.PutAsJsonAsync(
            $"/api/me/devices/{Guid.Empty}", new { platform = "android", pushToken = "token" });

        await response.AssertValidationErrorAsync("installationId");
    }

    [Fact]
    public async Task RegisterDevice_AlreadyRegisteredBySomeoneElse_MovesToTheCaller_AndTheyCantDeleteIt()
    {
        var ana = factory.CreateUser();
        var luis = factory.CreateUser();
        var installationId = Guid.NewGuid();
        var path = $"/api/me/devices/{installationId}";
        await ana.Client.PutAsJsonAsync(path, new { platform = "android", pushToken = "ana-token" });

        // Luis signs in on Ana's old phone
        var takeover = await luis.Client.PutAsJsonAsync(path, new { platform = "android", pushToken = "luis-token" });
        // Ana signs out from a stale session: a no-op, not an error
        var staleDelete = await ana.Client.DeleteAsync(path);

        Assert.Equal(HttpStatusCode.NoContent, takeover.StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, staleDelete.StatusCode);
        var device = await factory.WithDbAsync(db => db.Devices.SingleAsync(d => d.InstallationId == installationId));
        Assert.Equal((luis.Id, "luis-token"), (device.UserId, device.PushToken));

        var luisDelete = await luis.Client.DeleteAsync(path);

        Assert.Equal(HttpStatusCode.NoContent, luisDelete.StatusCode);
        Assert.False(await factory.WithDbAsync(db => db.Devices.AnyAsync(d => d.InstallationId == installationId)));
    }

    // Delete my account (ADR 0007) ----------------------------------------------------------------------------------

    [Fact]
    public async Task DeleteMe_Returns204()
    {
        var ana = factory.CreateUser("Ana");
        await ana.GetMeAsync();

        var response = await ana.Client.DeleteAsync("/api/me");

        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
    }

    [Fact]
    public async Task DeleteMe_SharedGroup_OtherMemberSeesTaskWithNullCreatedBy()
    {
        var luis = factory.CreateUser("Luis");
        var ana = factory.CreateUser("Ana");
        var group = await luis.CreateGroupAsync("Casa");
        await ana.JoinAsync(luis, group.GroupId);
        var task = await ana.CreateTaskAsync(group, new { title = "Recibos", assigneeId = ana.Id });
        var eventResponse = await ana.Client.PostAsJsonAsync(
            $"/api/groups/{group.GroupId}/events",
            new { title = "Tutoría", startDate = "2026-12-03", endDate = "2026-12-03", participantIds = new[] { ana.Id, luis.Id } });
        Assert.Equal(HttpStatusCode.Created, eventResponse.StatusCode);
        var calendarEvent = (await eventResponse.Content.ReadFromJsonAsync<EventResponse>())!;
        var attachment = TaskAttachment.Create(
            Guid.NewGuid(), group.GroupId, task.TaskId, "a.pdf", "application/pdf", 1, ana.Id, DateTime.UtcNow);
        await factory.WithDbAsync(async db =>
        {
            db.TaskAttachments.Add(attachment);
            await db.SaveChangesAsync();
        });

        Assert.Equal(HttpStatusCode.NoContent, (await ana.Client.DeleteAsync("/api/me")).StatusCode);

        var seen = await luis.GetTaskAsync(group, task.TaskId);
        Assert.Null(seen.CreatedBy);
        Assert.Null(seen.Assignee);
        var seenEvent = (await luis.Client.GetFromJsonAsync<EventResponse>(
            $"/api/groups/{group.GroupId}/events/{calendarEvent.EventId}"))!;
        Assert.Null(seenEvent.CreatedBy);
        Assert.Equal([luis.Id], seenEvent.Participants.Select(p => p.UserId));
        var files = (await luis.Client.GetFromJsonAsync<AttachmentListResponse>(
            $"/api/groups/{group.GroupId}/tasks/{task.TaskId}/attachments"))!;
        Assert.Null(Assert.Single(files.Items).UploadedBy);

        // And the JSON says null, as the contract does
        var json = await luis.Client.GetStringAsync($"/api/groups/{group.GroupId}/tasks/{task.TaskId}");
        Assert.Equal(JsonValueKind.Null, JsonDocument.Parse(json).RootElement.GetProperty("createdBy").ValueKind);
    }

    [Fact]
    public async Task DeleteMe_AloneGroup_GroupIsGone()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync("Solo yo");
        await ana.CreateTaskAsync(group, new { title = "Recibos" });

        await ana.Client.DeleteAsync("/api/me");

        Assert.False(await factory.WithDbAsync(db => db.Groups.AnyAsync(g => g.Id == group.GroupId)));
        Assert.False(await factory.WithDbAsync(db => db.Tasks.AnyAsync(t => t.GroupId == group.GroupId)));
        var luis = factory.CreateUser("Luis");
        Assert.Equal(
            HttpStatusCode.NotFound, (await luis.Client.GetAsync($"/api/groups/{group.GroupId}")).StatusCode);
    }

    [Fact]
    public async Task DeleteMe_LastAdmin_OtherMemberIsAdmin()
    {
        var ana = factory.CreateUser("Ana");
        var luis = factory.CreateUser("Luis");
        var group = await ana.CreateGroupAsync("Casa");
        await luis.JoinAsync(ana, group.GroupId);

        await ana.Client.DeleteAsync("/api/me");

        var mine = Assert.Single((await luis.GetMeAsync()).Groups);
        Assert.Equal((group.GroupId, "admin", 1), (mine.GroupId, mine.Role, mine.MemberCount));
    }

    [Fact]
    public async Task DeleteMe_PersonalDataGone()
    {
        var ana = factory.CreateUser("Ana");
        await ana.GetMeAsync();
        await ana.Client.PutAsJsonAsync(
            $"/api/me/devices/{Guid.NewGuid()}", new { platform = "android", pushToken = "ana-token" });
        var type = await ana.Client.PostAsJsonAsync(
            "/api/me/shift-types", new { name = "Mañana", code = "M", color = "#F4A261" });
        Assert.Equal(HttpStatusCode.Created, type.StatusCode);
        await factory.WithDbAsync(async db =>
        {
            var typeId = (await db.ShiftTypes.SingleAsync(t => t.UserId == ana.Id)).Id;
            db.Shifts.Add(Shift.Paint(ana.Id, new DateOnly(2026, 12, 3), typeId));
            await db.SaveChangesAsync();
        });

        await ana.Client.DeleteAsync("/api/me");

        await factory.WithDbAsync(async db =>
        {
            Assert.False(await db.Users.AnyAsync(u => u.Id == ana.Id));
            Assert.False(await db.Devices.AnyAsync(d => d.UserId == ana.Id));
            Assert.False(await db.ShiftTypes.AnyAsync(t => t.UserId == ana.Id));
            Assert.False(await db.Shifts.AnyAsync(s => s.UserId == ana.Id));
            Assert.Equal(1, await db.PendingIdentityDeletions.CountAsync(p => p.UserId == ana.Id));
        });
    }

    [Fact]
    public async Task DeleteMe_Twice_Returns204()
    {
        var ana = factory.CreateUser("Ana");
        await ana.CreateGroupAsync("Casa");

        var first = await ana.Client.DeleteAsync("/api/me");
        var second = await ana.Client.DeleteAsync("/api/me");

        Assert.Equal((HttpStatusCode.NoContent, HttpStatusCode.NoContent), (first.StatusCode, second.StatusCode));
        Assert.Equal(1, await factory.WithDbAsync(db => db.PendingIdentityDeletions.CountAsync(p => p.UserId == ana.Id)));
    }

    [Fact]
    public async Task DeleteMe_ThenTheSameToken_Gets401AndNoUserIsCreated()
    {
        var ana = factory.CreateUser("Ana");
        await ana.CreateGroupAsync("Casa");
        await ana.Client.DeleteAsync("/api/me");

        var me = await ana.Client.GetAsync("/api/me");
        var group = await ana.Client.PostAsJsonAsync("/api/groups", new { name = "Otra", timeZone = "Europe/Madrid" });

        Assert.Equal((HttpStatusCode.Unauthorized, HttpStatusCode.Unauthorized), (me.StatusCode, group.StatusCode));
        Assert.Equal("application/problem+json", me.Content.Headers.ContentType?.MediaType);
        Assert.False(await factory.WithDbAsync(db => db.Users.AnyAsync(u => u.Id == ana.Id)));
    }

    private HttpClient ClientFor(Guid id, string name, string email) =>
        factory.CreateClient(TestTokens.Create(PearyApiFactory.ValidToken() with
        {
            ObjectId = id, Name = name, Email = email,
        }));
}

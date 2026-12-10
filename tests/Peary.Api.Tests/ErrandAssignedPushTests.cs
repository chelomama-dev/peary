using System.Net;
using System.Net.Http.Json;
using Microsoft.EntityFrameworkCore;
using Peary.Api.Tests.Infrastructure;
using Peary.Application.Groups;
using Peary.Application.Errands;

namespace Peary.Api.Tests;

/// <summary>The <c>errandAssigned</c> push (docs/api.md, "Push notifications"), up to the push sender.</summary>
[Collection(ApiCollection.Name)]
public class ErrandAssignedPushTests(PearyApiFactory factory)
{
    [Fact]
    public async Task Create_AssignedToSomeoneElse_SendsOnePushToTheirDevices()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var anasPhone = await RegisterPhoneAsync(ana);
        var phone = await RegisterPhoneAsync(luis);
        var tablet = await RegisterPhoneAsync(luis);

        var task = await ana.CreateErrandAsync(group, new { title = "Recoger la secadora", assigneeId = luis.Id });

        var sent = Assert.Single(factory.Push.SentTo(anasPhone.Token, phone.Token, tablet.Token));
        Assert.Equal(new[] { phone.Token, tablet.Token }.Order(), sent.Tokens.Order());
        Assert.Equal("Casa", sent.Message.Title);
        Assert.Equal("Ana te ha asignado: Recoger la secadora", sent.Message.Body);
        Assert.Equal(
            new Dictionary<string, string>
            {
                ["type"] = "errandAssigned",
                ["groupId"] = group.GroupId.ToString(),
                ["errandId"] = task.ErrandId.ToString(),
            },
            sent.Message.Data);
    }

    [Fact]
    public async Task Change_ToANewAssignee_SendsOnePushToThemOnly()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var anasPhone = await RegisterPhoneAsync(ana);
        var luisPhone = await RegisterPhoneAsync(luis);
        var task = await ana.CreateErrandAsync(group, new { title = "Regar" });

        await ChangeAsync(ana, group, task, new { assigneeId = luis.Id });

        var sent = Assert.Single(factory.Push.SentTo(anasPhone.Token, luisPhone.Token));
        Assert.Equal([luisPhone.Token], sent.Tokens);
        Assert.Equal(task.ErrandId.ToString(), sent.Message.Data["errandId"]);
    }

    [Fact]
    public async Task NoPush_WhenSelfAssigned_Unassigned_OrTheAssigneeDoesNotChange()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var anasPhone = await RegisterPhoneAsync(ana);
        var luisPhone = await RegisterPhoneAsync(luis);
        // Luis assigns it to himself: nobody to tell
        var task = await luis.CreateErrandAsync(group, new { title = "Regar", date = TestUserExtensions.AnyDate, assigneeId = luis.Id });
        await ana.CreateErrandAsync(group, new { title = "Sin asignar" });
        await ana.CreateErrandAsync(group, new { title = "Mía", assigneeId = ana.Id });

        await ChangeAsync(ana, group, task, new { title = "Regar las plantas" });
        await ChangeAsync(ana, group, task, new { assigneeId = luis.Id });
        await ChangeAsync(ana, group, task, new { assigneeId = (Guid?)null });
        await ChangeAsync(ana, group, task, new { assigneeId = ana.Id });

        Assert.Empty(factory.Push.SentTo(anasPhone.Token, luisPhone.Token));
    }

    [Fact]
    public async Task ASendingFailure_StillAnswers201And200_AndSavesTheErrandOnce()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var phone = await RegisterPhoneAsync(luis);
        factory.Push.Behaviours[phone.Token] = () => throw new HttpRequestException("FCM is down");

        var created = await ana.Client.PostAsJsonAsync(
            $"/api/groups/{group.GroupId}/errands", new { title = "Regar", date = TestUserExtensions.AnyDate, assigneeId = luis.Id });
        var other = await ana.CreateErrandAsync(group, new { title = "Barrer" });
        var changed = await ana.Client.PatchAsJsonAsync(
            $"/api/groups/{group.GroupId}/errands/{other.ErrandId}", new { assigneeId = luis.Id });

        Assert.Equal(HttpStatusCode.Created, created.StatusCode);
        Assert.Equal(HttpStatusCode.OK, changed.StatusCode);
        Assert.Equal(2, factory.Push.SentTo(phone.Token).Count);
        var tasks = await ana.ListErrandsAsync(group);
        Assert.Equal(["Barrer", "Regar"], tasks.Items.Select(t => t.Title).Order());
        Assert.All(tasks.Items, t => Assert.Equal(luis.Id, t.Assignee?.UserId));
        // A failure says nothing about the token
        Assert.Equal(phone.Token, await TokenOfAsync(phone.InstallationId));
    }

    [Fact]
    public async Task ADeadToken_DeletesItsDevice_AndKeepsTheOthers()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var dead = await RegisterPhoneAsync(luis);
        var alive = await RegisterPhoneAsync(luis);
        factory.Push.Behaviours[dead.Token] = () => Task.FromResult(true);

        await ana.CreateErrandAsync(group, new { title = "Regar", date = TestUserExtensions.AnyDate, assigneeId = luis.Id });

        Assert.Null(await TokenOfAsync(dead.InstallationId));
        Assert.Equal(alive.Token, await TokenOfAsync(alive.InstallationId));
    }

    [Fact]
    public async Task APhoneThatRegisteredANewTokenWhileSending_IsKept()
    {
        var (ana, luis, group) = await NewFamilyAsync();
        var phone = await RegisterPhoneAsync(luis);
        var rotated = $"rotated-{Guid.NewGuid():N}";
        factory.Push.Behaviours[phone.Token] = async () =>
        {
            await PutDeviceAsync(luis, phone.InstallationId, rotated);
            return true;
        };

        await ana.CreateErrandAsync(group, new { title = "Regar", date = TestUserExtensions.AnyDate, assigneeId = luis.Id });

        Assert.Equal(rotated, await TokenOfAsync(phone.InstallationId));
    }

    private async Task<(TestUser Ana, TestUser Luis, GroupResponse Group)> NewFamilyAsync()
    {
        var ana = factory.CreateUser("Ana");
        var luis = factory.CreateUser("Luis");
        var group = await ana.CreateGroupAsync();
        await luis.JoinAsync(ana, group.GroupId);
        return (ana, luis, group);
    }

    private static async Task<(Guid InstallationId, string Token)> RegisterPhoneAsync(TestUser user)
    {
        var phone = (InstallationId: Guid.NewGuid(), Token: $"token-{Guid.NewGuid():N}");
        await PutDeviceAsync(user, phone.InstallationId, phone.Token);
        return phone;
    }

    private static async Task PutDeviceAsync(TestUser user, Guid installationId, string token)
    {
        var response = await user.Client.PutAsJsonAsync(
            $"/api/me/devices/{installationId}", new { platform = "android", pushToken = token });
        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
    }

    private static async Task ChangeAsync(TestUser user, GroupResponse group, ErrandResponse task, object changes)
    {
        var response = await user.Client.PatchAsJsonAsync(
            $"/api/groups/{group.GroupId}/errands/{task.ErrandId}", changes);
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
    }

    private Task<string?> TokenOfAsync(Guid installationId) =>
        factory.WithDbAsync(db => db.Devices
            .Where(d => d.InstallationId == installationId)
            .Select(d => (string?)d.PushToken)
            .SingleOrDefaultAsync());
}

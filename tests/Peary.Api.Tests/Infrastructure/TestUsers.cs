using System.Net.Http.Json;
using Peary.Application.Groups;
using Peary.Application.Invitations;
using Peary.Application.Tasks;
using Peary.Application.Users;

namespace Peary.Api.Tests.Infrastructure;

/// <summary>A made-up person with their own signed-in client. Every test creates its own, so tests don't collide.</summary>
public sealed record TestUser(Guid Id, string? Name, string Email, HttpClient Client);

public static class TestUserExtensions
{
    /// <summary>A brand-new user (a fresh <c>oid</c> and a unique example.com address).</summary>
    public static TestUser CreateUser(this PearyApiFactory factory, string? name = "Ana", string? email = null)
    {
        var id = Guid.NewGuid();
        email ??= $"user-{id:N}@example.com";
        var token = PearyApiFactory.ValidToken() with { ObjectId = id, Name = name, Email = email };
        return new TestUser(id, name, email, factory.CreateClient(TestTokens.Create(token)));
    }

    public static async Task<MeResponse> GetMeAsync(this TestUser user)
    {
        var response = await user.Client.GetAsync("/api/me");
        response.EnsureSuccessStatusCode();
        return (await response.Content.ReadFromJsonAsync<MeResponse>())!;
    }

    public static async Task<GroupResponse> CreateGroupAsync(
        this TestUser user, string name = "Casa", string timeZone = "Europe/Madrid")
    {
        var response = await user.Client.PostAsJsonAsync("/api/groups", new { name, timeZone });
        response.EnsureSuccessStatusCode();
        return (await response.Content.ReadFromJsonAsync<GroupResponse>())!;
    }

    public static async Task<InvitationResponse> InviteAsync(this TestUser admin, Guid groupId, string email)
    {
        var response = await admin.Client.PostAsJsonAsync($"/api/groups/{groupId}/invitations", new { email });
        response.EnsureSuccessStatusCode();
        return (await response.Content.ReadFromJsonAsync<InvitationResponse>())!;
    }

    /// <summary>Invites <paramref name="user"/> and has them accept: they join as a member.</summary>
    public static async Task JoinAsync(this TestUser user, TestUser admin, Guid groupId)
    {
        var invitation = await admin.InviteAsync(groupId, user.Email);
        var response = await user.Client.PostAsync($"/api/invitations/{invitation.InvitationId}/accept", null);
        response.EnsureSuccessStatusCode();
    }

    public static async Task<TaskResponse> CreateTaskAsync(this TestUser user, GroupResponse group, object task)
    {
        var response = await user.Client.PostAsJsonAsync($"/api/groups/{group.GroupId}/tasks", task);
        Assert.Equal(System.Net.HttpStatusCode.Created, response.StatusCode);
        return (await response.Content.ReadFromJsonAsync<TaskResponse>())!;
    }

    public static async Task<TaskResponse> GetTaskAsync(this TestUser user, GroupResponse group, Guid taskId) =>
        (await user.Client.GetFromJsonAsync<TaskResponse>($"/api/groups/{group.GroupId}/tasks/{taskId}"))!;

    public static async Task<CompleteTaskResponse> CompleteTaskAsync(this TestUser user, GroupResponse group, Guid taskId)
    {
        var response = await user.Client.PostAsync($"/api/groups/{group.GroupId}/tasks/{taskId}/complete", null);
        response.EnsureSuccessStatusCode();
        return (await response.Content.ReadFromJsonAsync<CompleteTaskResponse>())!;
    }

    public static async Task<TaskListResponse> ListTasksAsync(this TestUser user, GroupResponse group, string query = "") =>
        (await user.Client.GetFromJsonAsync<TaskListResponse>($"/api/groups/{group.GroupId}/tasks?{query}"))!;

    public static Task<HttpResponseMessage> PatchAsJsonAsync<T>(this HttpClient client, string path, T body) =>
        client.SendAsync(new HttpRequestMessage(HttpMethod.Patch, path) { Content = JsonContent.Create(body) });
}

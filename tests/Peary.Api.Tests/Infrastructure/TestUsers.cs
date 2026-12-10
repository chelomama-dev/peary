using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Nodes;
using Peary.Application.Groups;
using Peary.Application.Invitations;
using Peary.Application.Errands;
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

    /// <summary>A day to give the errands of tests that don't care which day they are for (it's required).</summary>
    public const string AnyDate = "2026-12-01";

    /// <summary>Creates the errand, on <see cref="AnyDate"/> unless <paramref name="errand"/> has a <c>date</c>.</summary>
    public static async Task<ErrandResponse> CreateErrandAsync(this TestUser user, GroupResponse group, object errand)
    {
        var response = await user.Client.PostAsJsonAsync($"/api/groups/{group.GroupId}/errands", WithDate(errand));
        Assert.Equal(System.Net.HttpStatusCode.Created, response.StatusCode);
        return (await response.Content.ReadFromJsonAsync<ErrandResponse>())!;
    }

    public static async Task<ErrandResponse> GetErrandAsync(this TestUser user, GroupResponse group, Guid errandId) =>
        (await user.Client.GetFromJsonAsync<ErrandResponse>($"/api/groups/{group.GroupId}/errands/{errandId}"))!;

    public static async Task<CompleteErrandResponse> CompleteErrandAsync(this TestUser user, GroupResponse group, Guid errandId)
    {
        var response = await user.Client.PostAsync($"/api/groups/{group.GroupId}/errands/{errandId}/complete", null);
        response.EnsureSuccessStatusCode();
        return (await response.Content.ReadFromJsonAsync<CompleteErrandResponse>())!;
    }

    public static async Task<ErrandListResponse> ListErrandsAsync(this TestUser user, GroupResponse group, string query = "") =>
        (await user.Client.GetFromJsonAsync<ErrandListResponse>($"/api/groups/{group.GroupId}/errands?{query}"))!;

    /// <summary>The body as JSON, with <see cref="AnyDate"/> as its <c>date</c> if it has none.</summary>
    public static JsonObject WithDate(object errand)
    {
        var body = JsonSerializer.SerializeToNode(errand, JsonSerializerOptions.Web)!.AsObject();
        body.TryAdd("date", AnyDate);
        return body;
    }

    public static Task<HttpResponseMessage> PatchAsJsonAsync<T>(this HttpClient client, string path, T body) =>
        client.SendAsync(new HttpRequestMessage(HttpMethod.Patch, path) { Content = JsonContent.Create(body) });
}

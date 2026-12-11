using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Peary.Api.Tests.Infrastructure;
using Peary.Application.Groups;
using Peary.Application.Locations;
using Peary.Domain.Locations;

namespace Peary.Api.Tests;

/// <summary>ADR 0011 and docs/api.md, "My location", "The group's locations" and "Ask for fresh locations".</summary>
[Collection(ApiCollection.Name)]
public class LocationEndpointsTests(PearyApiFactory factory)
{
    private const string MyLocation = "/api/me/location";

    // Made-up coordinates: no real person's position
    private const double Lat = 10.5;
    private const double Lon = -20.25;

    // PUT and DELETE /api/me/location -----------------------------------------------------------------------------

    [Fact]
    public async Task Put_WithNoSharingGroup_StoresNothing_AndSaysSo()
    {
        var ana = factory.CreateUser("Ana");
        await ana.CreateGroupAsync();

        var response = await ana.Client.PutAsJsonAsync(MyLocation, Body(DateTime.UtcNow));

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.False((await response.Content.ReadFromJsonAsync<PutLocationResponse>())!.Sharing);
        Assert.Null(await StoredAsync(ana));
    }

    [Fact]
    public async Task Put_WhenSharing_StoresIt_AndTheGroupSeesIt()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync();
        await ShareAsync(ana, group, true);
        var capturedAt = Second(DateTime.UtcNow.AddMinutes(-2));

        var response = await ana.Client.PutAsJsonAsync(MyLocation, Body(capturedAt, accuracy: 18.5));

        Assert.True((await response.Content.ReadFromJsonAsync<PutLocationResponse>())!.Sharing);
        var json = await ana.Client.GetFromJsonAsync<JsonElement>($"/api/groups/{group.GroupId}/locations");
        var member = Assert.Single(json.GetProperty("members").EnumerateArray());
        Assert.Equal(ana.Id, member.GetProperty("userId").GetGuid());
        Assert.Equal("Ana", member.GetProperty("name").GetString());
        Assert.Equal(Lat, member.GetProperty("latitude").GetDouble());
        Assert.Equal(Lon, member.GetProperty("longitude").GetDouble());
        Assert.Equal(18.5, member.GetProperty("accuracy").GetDouble());
        Assert.Equal(capturedAt, member.GetProperty("capturedAt").GetDateTime());
        Assert.EndsWith("Z", member.GetProperty("capturedAt").GetString());
    }

    [Fact]
    public async Task Put_AnOlderCapture_DoesntOverwriteTheStoredOne()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync();
        await ShareAsync(ana, group, true);
        var newer = Second(DateTime.UtcNow.AddMinutes(-1));
        await PutAsync(ana, newer);

        var response = await ana.Client.PutAsJsonAsync(MyLocation, Body(newer.AddMinutes(-15), latitude: 1));

        Assert.True((await response.Content.ReadFromJsonAsync<PutLocationResponse>())!.Sharing);
        var stored = await StoredAsync(ana);
        Assert.Equal((Lat, newer), (stored!.Latitude, stored.CapturedAt));
    }

    [Fact]
    public async Task Put_ManyAtOnce_AllSucceed_AndTheNewestWins()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync();
        await ShareAsync(ana, group, true);
        var start = Second(DateTime.UtcNow.AddMinutes(-30));

        for (var round = 0; round < 5; round++)
        {
            // Racing first inserts and updates go through ConflictRetry: none may fail, and none may undo a newer fix
            var captures = Enumerable.Range(0, 12).Select(i => start.AddSeconds(round * 12 + i)).ToList();
            var responses = await Task.WhenAll(captures.Select(c => ana.Client.PutAsJsonAsync(MyLocation, Body(c))));

            Assert.All(responses, r => Assert.Equal(HttpStatusCode.OK, r.StatusCode));
            Assert.Equal(captures.Max(), (await StoredAsync(ana))!.CapturedAt);
        }
    }

    public static TheoryData<string, string> InvalidBodies => new()
    {
        { """{ "longitude": 1, "accuracy": 1, "capturedAt": "2026-12-11T17:46:00Z" }""", "latitude" },
        { """{ "latitude": 91, "longitude": 1, "accuracy": 1, "capturedAt": "2026-12-11T17:46:00Z" }""", "latitude" },
        { """{ "latitude": 1, "longitude": 181, "accuracy": 1, "capturedAt": "2026-12-11T17:46:00Z" }""", "longitude" },
        { """{ "latitude": 1, "longitude": 1, "accuracy": 100001, "capturedAt": "2026-12-11T17:46:00Z" }""", "accuracy" },
        { """{ "latitude": 1, "longitude": 1, "accuracy": 1 }""", "capturedAt" },
        { """{ "latitude": 1, "longitude": 1, "accuracy": 1, "capturedAt": "2999-01-01T00:00:00Z" }""", "capturedAt" },
    };

    [Theory]
    [MemberData(nameof(InvalidBodies))]
    public async Task Put_WithAFieldOutOfRange_Returns400(string body, string field)
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync();
        await ShareAsync(ana, group, true);

        var response = await ana.Client.PutAsync(
            MyLocation, new StringContent(body, System.Text.Encoding.UTF8, "application/json"));

        await response.AssertValidationErrorAsync(field);
        Assert.Null(await StoredAsync(ana));
    }

    [Fact]
    public async Task Delete_RemovesThePosition_AndAgainIsStill204()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync();
        await ShareAsync(ana, group, true);
        await PutAsync(ana, DateTime.UtcNow);

        Assert.Equal(HttpStatusCode.NoContent, (await ana.Client.DeleteAsync(MyLocation)).StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, (await ana.Client.DeleteAsync(MyLocation)).StatusCode);

        Assert.Null(await StoredAsync(ana));
    }

    // sharesLocation ----------------------------------------------------------------------------------------------

    [Fact]
    public async Task SharesLocation_IsOffByDefault_AndShowsInTheGroupAndInMe()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync();
        Assert.False(Assert.Single(group.Members).SharesLocation);

        var changed = await ShareAsync(ana, group, true);

        Assert.True(Assert.Single(changed.Members).SharesLocation);
        // Only that setting: shifts stay as they were
        Assert.False(changed.Members[0].SharesShifts);
        Assert.True(Assert.Single((await ana.GetMeAsync()).Groups).SharesLocation);
        var json = await ana.Client.GetFromJsonAsync<JsonElement>("/api/me");
        Assert.True(json.GetProperty("groups")[0].GetProperty("sharesLocation").GetBoolean());
    }

    [Fact]
    public async Task TurningOffTheLastShare_DeletesThePosition_ButOneOfTwoDoesnt()
    {
        var ana = factory.CreateUser("Ana");
        var casa = await ana.CreateGroupAsync("Casa");
        var piso = await ana.CreateGroupAsync("Piso");
        await ShareAsync(ana, casa, true);
        await ShareAsync(ana, piso, true);
        await PutAsync(ana, DateTime.UtcNow);

        await ShareAsync(ana, casa, false);
        Assert.NotNull(await StoredAsync(ana));

        await ShareAsync(ana, piso, false);
        Assert.Null(await StoredAsync(ana));
    }

    [Fact]
    public async Task Leaving_TheLastSharingGroup_DeletesThePosition()
    {
        var (ana, luis, group) = await TwoMembersAsync();
        await ShareAsync(luis, group, true);
        await PutAsync(luis, DateTime.UtcNow);

        var response = await luis.Client.DeleteAsync($"/api/groups/{group.GroupId}/members/{luis.Id}");

        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
        Assert.Null(await StoredAsync(luis));
    }

    [Fact]
    public async Task BeingRemoved_DeletesTheirPosition()
    {
        var (ana, luis, group) = await TwoMembersAsync();
        await ShareAsync(ana, group, true);
        await ShareAsync(luis, group, true);
        await PutAsync(ana, DateTime.UtcNow);
        await PutAsync(luis, DateTime.UtcNow);

        var response = await ana.Client.DeleteAsync($"/api/groups/{group.GroupId}/members/{luis.Id}");

        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
        Assert.Null(await StoredAsync(luis));
        Assert.NotNull(await StoredAsync(ana));
    }

    [Fact]
    public async Task LeavingAsTheLastMember_DeletesTheGroupAndThePosition()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync();
        await ShareAsync(ana, group, true);
        await PutAsync(ana, DateTime.UtcNow);

        await ana.Client.DeleteAsync($"/api/groups/{group.GroupId}/members/{ana.Id}");

        Assert.Null(await StoredAsync(ana));
    }

    [Fact]
    public async Task DeletingTheAccount_DeletesThePosition()
    {
        var (_, luis, group) = await TwoMembersAsync();
        await ShareAsync(luis, group, true);
        await PutAsync(luis, DateTime.UtcNow);

        Assert.Equal(HttpStatusCode.NoContent, (await luis.Client.DeleteAsync("/api/me")).StatusCode);

        Assert.Null(await StoredAsync(luis));
    }

    // GET /api/groups/{groupId}/locations -------------------------------------------------------------------------

    [Fact]
    public async Task List_OnlySharingMembers_WithAPositionFromTheLastDay_InTheGroupsOrder()
    {
        var (ana, luis, group) = await TwoMembersAsync();
        var marta = factory.CreateUser("Marta");
        await marta.JoinAsync(ana, group.GroupId);
        await ShareAsync(luis, group, true);
        await ShareAsync(ana, group, true);
        await ShareAsync(marta, group, true);
        await PutAsync(luis, DateTime.UtcNow.AddMinutes(-30));
        await PutAsync(ana, DateTime.UtcNow);
        await PutAsync(marta, DateTime.UtcNow);
        // Marta's is a day old: left out even before the sweep removes it
        await AgeAsync(marta, TimeSpan.FromHours(24) + TimeSpan.FromMinutes(1));
        // Luis stops sharing with this group but still shares with another: his position stays and isn't listed here
        var other = await luis.CreateGroupAsync("Otro");
        await ShareAsync(luis, other, true);
        await ShareAsync(luis, group, false);

        var result = await ana.Client.GetFromJsonAsync<GroupLocationsResponse>(
            $"/api/groups/{group.GroupId}/locations");

        Assert.Equal([ana.Id], result!.Members.Select(m => m.UserId));
        Assert.NotNull(await StoredAsync(luis));
    }

    [Fact]
    public async Task List_InTheOrderOfTheGroupObject()
    {
        var (ana, luis, group) = await TwoMembersAsync();
        await ShareAsync(luis, group, true);
        await ShareAsync(ana, group, true);
        await PutAsync(luis, DateTime.UtcNow);
        await PutAsync(ana, DateTime.UtcNow.AddMinutes(-3));

        var result = await luis.Client.GetFromJsonAsync<GroupLocationsResponse>(
            $"/api/groups/{group.GroupId}/locations");

        Assert.Equal([ana.Id, luis.Id], result!.Members.Select(m => m.UserId));
    }

    [Fact]
    public async Task NonMembers_GetNotFound()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync();
        var stranger = factory.CreateUser("Extraño");

        await (await stranger.Client.GetAsync($"/api/groups/{group.GroupId}/locations"))
            .AssertProblemAsync(HttpStatusCode.NotFound);
        await (await stranger.Client.PostAsync($"/api/groups/{group.GroupId}/locations/refresh", null))
            .AssertProblemAsync(HttpStatusCode.NotFound);
    }

    // POST /api/groups/{groupId}/locations/refresh ----------------------------------------------------------------

    [Fact]
    public async Task Refresh_AsksTheOthersWithAnOldOrMissingPosition_DataOnly_ThrottledPerMember()
    {
        var (ana, luis, group) = await TwoMembersAsync();
        var marta = factory.CreateUser("Marta");
        var pablo = factory.CreateUser("Pablo");
        var sara = factory.CreateUser("Sara");
        foreach (var member in new[] { marta, pablo, sara })
        {
            await member.JoinAsync(ana, group.GroupId);
        }

        foreach (var member in new[] { ana, luis, marta, pablo })
        {
            await ShareAsync(member, group, true);
        }

        var tokens = new Dictionary<TestUser, string>();
        foreach (var member in new[] { ana, luis, marta, pablo, sara })
        {
            tokens[member] = await RegisterPhoneAsync(member);
        }

        // Ana (who asks) and Pablo (fresh) aren't asked; Sara doesn't share
        await PutAsync(ana, DateTime.UtcNow.AddHours(-1));
        await PutAsync(pablo, DateTime.UtcNow.AddMinutes(-1));
        await PutAsync(luis, DateTime.UtcNow.AddMinutes(-6));

        var response = await ana.Client.PostAsync($"/api/groups/{group.GroupId}/locations/refresh", null);

        Assert.Equal(HttpStatusCode.Accepted, response.StatusCode);
        Assert.Empty(await response.Content.ReadAsByteArrayAsync());
        Assert.Empty(factory.Push.SentTo(tokens[ana], tokens[pablo], tokens[sara]));
        foreach (var asked in new[] { luis, marta })
        {
            var (_, message) = Assert.Single(factory.Push.SentTo(tokens[asked]));
            Assert.True(message.IsDataOnly);
            Assert.Equal(new Dictionary<string, string> { ["type"] = "locationRequest" }, message.Data);
        }

        // Whoever asks within 5 minutes, nobody is asked again
        Assert.Equal(
            HttpStatusCode.Accepted,
            (await marta.Client.PostAsync($"/api/groups/{group.GroupId}/locations/refresh", null)).StatusCode);
        Assert.Single(factory.Push.SentTo(tokens[luis]));
        Assert.Single(factory.Push.SentTo(tokens[marta]));
        // Ana was the caller the first time, so asking for her now isn't throttled
        Assert.Single(factory.Push.SentTo(tokens[ana]));
    }

    [Fact]
    public async Task Refresh_WhenThePushFails_StillAnswers202()
    {
        var (ana, luis, group) = await TwoMembersAsync();
        await ShareAsync(luis, group, true);
        var token = await RegisterPhoneAsync(luis);
        factory.Push.Behaviours[token] = () => throw new HttpRequestException("FCM is down");

        var response = await ana.Client.PostAsync($"/api/groups/{group.GroupId}/locations/refresh", null);

        Assert.Equal(HttpStatusCode.Accepted, response.StatusCode);
        Assert.Single(factory.Push.SentTo(token));
    }

    // The daily sweep ---------------------------------------------------------------------------------------------

    [Fact]
    public async Task Purge_DeletesPositionsOlderThanADay()
    {
        var (ana, luis, group) = await TwoMembersAsync();
        await ShareAsync(ana, group, true);
        await ShareAsync(luis, group, true);
        await PutAsync(ana, DateTime.UtcNow);
        await PutAsync(luis, DateTime.UtcNow);
        await AgeAsync(luis, TimeSpan.FromHours(25));

        await using (var scope = factory.Services.CreateAsyncScope())
        {
            await scope.ServiceProvider.GetRequiredService<PurgeStaleLocationsHandler>()
                .HandleAsync(DateTime.UtcNow, CancellationToken.None);
        }

        Assert.Null(await StoredAsync(luis));
        Assert.NotNull(await StoredAsync(ana));
    }

    // Helpers -----------------------------------------------------------------------------------------------------

    private async Task<(TestUser Ana, TestUser Luis, GroupResponse Group)> TwoMembersAsync()
    {
        var ana = factory.CreateUser("Ana");
        var luis = factory.CreateUser("Luis");
        var group = await ana.CreateGroupAsync();
        await luis.JoinAsync(ana, group.GroupId);
        return (ana, luis, group);
    }

    private static async Task<GroupResponse> ShareAsync(TestUser user, GroupResponse group, bool share)
    {
        var response = await user.Client.PatchAsJsonAsync(
            $"/api/groups/{group.GroupId}/membership", new { sharesLocation = share });
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        return (await response.Content.ReadFromJsonAsync<GroupResponse>())!;
    }

    private static async Task PutAsync(TestUser user, DateTime capturedAt)
    {
        var response = await user.Client.PutAsJsonAsync(MyLocation, Body(capturedAt));
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.True((await response.Content.ReadFromJsonAsync<PutLocationResponse>())!.Sharing);
    }

    private static async Task<string> RegisterPhoneAsync(TestUser user)
    {
        var token = $"token-{Guid.NewGuid():N}";
        var response = await user.Client.PutAsJsonAsync(
            $"/api/me/devices/{Guid.NewGuid()}", new { platform = "android", pushToken = token });
        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
        return token;
    }

    private Task<UserLocation?> StoredAsync(TestUser user) =>
        factory.WithDbAsync(db => db.UserLocations.AsNoTracking().FirstOrDefaultAsync(l => l.UserId == user.Id));

    /// <summary>Moves the user's position back in time, as if it had been captured that long ago.</summary>
    private Task AgeAsync(TestUser user, TimeSpan age) =>
        factory.WithDbAsync(db => db.UserLocations.Where(l => l.UserId == user.Id).ExecuteUpdateAsync(s => s
            .SetProperty(l => l.CapturedAt, DateTime.UtcNow - age)
            .SetProperty(l => l.ReceivedAt, DateTime.UtcNow - age)));

    private static object Body(DateTime capturedAt, double latitude = Lat, double accuracy = 20) => new
    {
        latitude,
        longitude = Lon,
        accuracy,
        capturedAt = capturedAt.ToString("yyyy-MM-ddTHH:mm:ss.fffZ"),
    };

    /// <summary>Whole seconds, so it survives the trip through the body unchanged.</summary>
    private static DateTime Second(DateTime value) =>
        new(value.Ticks - value.Ticks % TimeSpan.TicksPerSecond, DateTimeKind.Utc);
}

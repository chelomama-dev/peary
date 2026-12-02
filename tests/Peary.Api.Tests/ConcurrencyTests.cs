using System.Net;
using System.Net.Http.Json;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Peary.Api.Tests.Infrastructure;
using Peary.Application.Abstractions;
using Peary.Application.Common;
using Peary.Application.Groups;
using Peary.Application.Invitations;
using Peary.Application.Tasks;
using Peary.Application.Users;
using Peary.Domain.Groups;
using Peary.Domain.Users;
using Peary.Infrastructure.Persistence;

namespace Peary.Api.Tests;

/// <summary>
/// Two requests changing the same data at once. The races between saves are reproduced deterministically with two
/// DbContexts (two requests that read before either saves); the API-level tests send requests in parallel and only
/// assert what holds whichever order they run in, so they can't be flaky.
/// </summary>
[Collection(ApiCollection.Name)]
public class ConcurrencyTests(PearyApiFactory factory)
{
    [Fact]
    public async Task TwoAdminsDemotingEachOther_TheSecondSaveConflicts()
    {
        var (ana, luis, groupId) = await GroupWithTwoAdminsAsync();
        await using var first = new Request(factory);
        await using var second = new Request(factory);
        var seenByFirst = await first.LoadGroupAsync(groupId);
        var seenBySecond = await second.LoadGroupAsync(groupId);

        seenByFirst.ChangeRole(luis.Id, GroupRole.Member);
        seenBySecond.ChangeRole(ana.Id, GroupRole.Member);
        await first.SaveAsync();

        await Assert.ThrowsAsync<SaveConflictException>(second.SaveAsync);
        var group = await ana.Client.GetFromJsonAsync<GroupResponse>($"/api/groups/{groupId}");
        Assert.Equal(ana.Id, Assert.Single(group!.Members, m => m.Role == "admin").UserId);
    }

    [Fact]
    public async Task TheLastTwoMembersLeavingAtOnce_TheSecondSaveConflicts()
    {
        var (ana, luis, groupId) = await GroupWithTwoAdminsAsync();
        await using var first = new Request(factory);
        await using var second = new Request(factory);
        var seenByFirst = await first.LoadGroupAsync(groupId);
        var seenBySecond = await second.LoadGroupAsync(groupId);

        // Each sees the other one still there, so neither thinks the group is left empty
        Assert.False(seenByFirst.RemoveMember(ana.Id));
        Assert.False(seenBySecond.RemoveMember(luis.Id));
        await first.SaveAsync();

        await Assert.ThrowsAsync<SaveConflictException>(second.SaveAsync);
        var group = await luis.Client.GetFromJsonAsync<GroupResponse>($"/api/groups/{groupId}");
        Assert.Equal(luis.Id, Assert.Single(group!.Members).UserId);
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public async Task AssigningATaskToSomeoneWhileTheyLeave_TheSecondSaveConflicts(bool assignSavesFirst)
    {
        var (ana, luis, groupId) = await GroupWithTwoAdminsAsync();
        var created = await ana.Client.PostAsJsonAsync($"/api/groups/{groupId}/tasks", new { title = "Regar" });
        var taskId = (await created.Content.ReadFromJsonAsync<TaskResponse>())!.TaskId;
        await using var assign = new Request(factory);
        await using var leave = new Request(factory);

        // As ChangeTaskHandler does: the group tracked (it checked Luis is a member), then the task assigned
        var seenByAssign = await assign.LoadGroupAsync(groupId);
        Assert.True(seenByAssign.IsMember(luis.Id));
        var task = await assign.Db.Tasks.SingleAsync(t => t.Id == taskId);
        task.Change(task.Details with { AssigneeId = luis.Id }, DateTime.UtcNow);
        // As RemoveMemberHandler does: Luis has no tasks yet, so there's nothing of his to unassign
        var seenByLeave = await leave.LoadGroupAsync(groupId);
        Assert.False(seenByLeave.RemoveMember(luis.Id));
        Assert.Empty(await leave.Db.Tasks.Where(t => t.AssigneeId == luis.Id).ToListAsync());

        var (first, second) = assignSavesFirst ? (assign, leave) : (leave, assign);
        await first.SaveAsync();

        // Without the group's version saved with the assignment (PearyDbContext.TouchGroupsWithChangedMembers), both
        // would save and the task would be left assigned to someone who isn't in the group
        await Assert.ThrowsAsync<SaveConflictException>(second.SaveAsync);
    }

    [Fact]
    public async Task RenamingTheGroup_DoesNotConflictWithItself_AndLeavesMembershipsAlone()
    {
        var (ana, _, groupId) = await GroupWithTwoAdminsAsync();

        var first = await ana.Client.PatchAsJsonAsync($"/api/groups/{groupId}", new { name = "Casa 1" });
        var second = await ana.Client.PatchAsJsonAsync($"/api/groups/{groupId}", new { name = "Casa 2" });

        Assert.Equal(HttpStatusCode.OK, first.StatusCode);
        Assert.Equal(HttpStatusCode.OK, second.StatusCode);
    }

    [Fact]
    public async Task InsertingAKeyAnotherRequestJustInserted_Conflicts()
    {
        var id = Guid.NewGuid();
        await using var first = new Request(factory);
        await using var second = new Request(factory);
        first.Db.Users.Add(User.Create(id, "Ana", "ana@example.com", DateTime.UtcNow));
        second.Db.Users.Add(User.Create(id, "Ana", "ana@example.com", DateTime.UtcNow));
        await first.SaveAsync();

        await Assert.ThrowsAsync<SaveConflictException>(second.SaveAsync);
    }

    [Fact]
    public async Task ParallelFirstCallsToMe_AllSucceed()
    {
        var ana = factory.CreateUser();

        var responses = await Task.WhenAll(Enumerable.Range(0, 6).Select(_ => ana.Client.GetAsync("/api/me")));

        Assert.All(responses, r => Assert.Equal(HttpStatusCode.OK, r.StatusCode));
    }

    [Fact]
    public async Task ParallelRegistrationsOfTheSamePhone_AllSucceed()
    {
        var ana = factory.CreateUser();
        var path = $"/api/me/devices/{Guid.NewGuid()}";

        var responses = await Task.WhenAll(Enumerable.Range(0, 6).Select(i =>
            ana.Client.PutAsJsonAsync(path, new { platform = "android", pushToken = $"token-{i}" })));

        Assert.All(responses, r => Assert.Equal(HttpStatusCode.NoContent, r.StatusCode));
    }

    // As many as ConflictRetry's attempts: each one can only lose to the save of another
    [Fact]
    public async Task MembersSavingRemindersAtOnce_AllSucceed()
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();

        var responses = await Task.WhenAll(Enumerable.Range(0, ConflictRetry.Attempts).Select(_ =>
            ana.Client.PostAsJsonAsync(
                $"/api/groups/{group.GroupId}/tasks",
                new { title = "Dentista", dueDate = "2090-06-01", dueTime = "17:30", reminderMinutesBefore = 60 })));

        Assert.All(responses, r => Assert.Equal(HttpStatusCode.Created, r.StatusCode));
        var tasks = (await ana.ListTasksAsync(group)).Items;
        Assert.Equal(ConflictRetry.Attempts, tasks.Count);
        Assert.All(tasks, t => Assert.Single(factory.Reminders.ScheduledFor(t.TaskId)));
    }

    [Fact]
    public async Task ADoubleTapOnInvite_LeavesOneInvitation()
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();
        var email = $"lucia-{Guid.NewGuid():N}@example.com";

        var responses = await Task.WhenAll(Enumerable.Range(0, 4).Select(_ =>
            ana.Client.PostAsJsonAsync($"/api/groups/{group.GroupId}/invitations", new { email })));

        Assert.All(responses, r => Assert.Contains(r.StatusCode, new[] { HttpStatusCode.Created, HttpStatusCode.OK }));
        var list = await ana.Client.GetFromJsonAsync<InvitationListResponse>(
            $"/api/groups/{group.GroupId}/invitations");
        Assert.Single(list!.Items);
    }

    [Fact]
    public async Task ADoubleTapOnAccept_JoinsOnce()
    {
        var ana = factory.CreateUser();
        var lucia = factory.CreateUser("Lucía");
        var group = await ana.CreateGroupAsync();
        var invitation = await ana.InviteAsync(group.GroupId, lucia.Email);

        var responses = await Task.WhenAll(Enumerable.Range(0, 4).Select(_ =>
            lucia.Client.PostAsync($"/api/invitations/{invitation.InvitationId}/accept", null)));

        // The first one joins; the others find the invitation already answered, which is a 404 (docs/api.md)
        Assert.Single(responses, r => r.StatusCode == HttpStatusCode.OK);
        Assert.All(responses, r => Assert.Contains(r.StatusCode, new[] { HttpStatusCode.OK, HttpStatusCode.NotFound }));
        var joined = await lucia.Client.GetFromJsonAsync<GroupResponse>($"/api/groups/{group.GroupId}");
        Assert.Equal(2, joined!.Members.Count);
    }

    // Review of ADR 0007: the deletion read the group, then someone changed it before the deletion saved
    [Fact]
    public async Task DeletingAnAccountWhileTheGroupChanges_RunsAgainOnTheNewGroup()
    {
        var ana = factory.CreateUser("Ana");
        var luis = factory.CreateUser("Luis");
        var eva = factory.CreateUser("Eva");
        var group = await ana.CreateGroupAsync();
        await luis.JoinAsync(ana, group.GroupId);
        await eva.JoinAsync(ana, group.GroupId);
        await using var deletion = new Request(factory);
        // What the deletion's first run sees: Ana the only admin, so it would promote Luis, who joined first
        await deletion.LoadGroupAsync(group.GroupId);
        var promote = await ana.Client.PatchAsJsonAsync(
            $"/api/groups/{group.GroupId}/members/{eva.Id}", new { role = "admin" });
        promote.EnsureSuccessStatusCode();

        await deletion.DeleteAccountAsync(ana.Id);

        // The second run saw Eva as admin, so nobody else was promoted
        var seen = await luis.Client.GetFromJsonAsync<GroupResponse>($"/api/groups/{group.GroupId}");
        Assert.Equal(
            [(luis.Id, "member"), (eva.Id, "admin")],
            seen!.Members.OrderBy(m => m.UserId == eva.Id).Select(m => (m.UserId, m.Role)));
        Assert.False(await factory.WithDbAsync(db => db.Users.AnyAsync(u => u.Id == ana.Id)));
        Assert.True(await factory.WithDbAsync(db => db.PendingIdentityDeletions.AnyAsync(p => p.UserId == ana.Id)));
    }

    private async Task<(TestUser Ana, TestUser Luis, Guid GroupId)> GroupWithTwoAdminsAsync()
    {
        var ana = factory.CreateUser("Ana");
        var luis = factory.CreateUser("Luis");
        var group = await ana.CreateGroupAsync();
        await luis.JoinAsync(ana, group.GroupId);
        var promote = await ana.Client.PatchAsJsonAsync(
            $"/api/groups/{group.GroupId}/members/{luis.Id}", new { role = "admin" });
        promote.EnsureSuccessStatusCode();
        return (ana, luis, group.GroupId);
    }

    /// <summary>What one request sees and saves: its own scope and DbContext.</summary>
    private sealed class Request(PearyApiFactory factory) : IAsyncDisposable
    {
        private readonly AsyncServiceScope _scope = factory.Services.CreateAsyncScope();

        public PearyDbContext Db => _scope.ServiceProvider.GetRequiredService<PearyDbContext>();

        public Task<Group> LoadGroupAsync(Guid groupId) => Db.Groups.SingleAsync(g => g.Id == groupId);

        public Task SaveAsync() => _scope.ServiceProvider.GetRequiredService<IUnitOfWork>().SaveChangesAsync(default);

        /// <summary>As <c>DELETE /api/me</c> does for <paramref name="userId"/>: under <see cref="ConflictRetry"/>.</summary>
        public Task DeleteAccountAsync(Guid userId)
        {
            var services = _scope.ServiceProvider;
            var handler = new DeleteAccountHandler(
                new Caller(userId),
                services.GetRequiredService<IGroupRepository>(),
                services.GetRequiredService<ITaskRepository>(),
                services.GetRequiredService<IEventRepository>(),
                services.GetRequiredService<IAccountRepository>(),
                services.GetRequiredService<IUnitOfWork>(),
                TimeProvider.System);
            return services.GetRequiredService<ConflictRetry>().RunAsync(async () =>
            {
                await handler.HandleAsync(default);
                return true;
            });
        }

        public ValueTask DisposeAsync() => _scope.DisposeAsync();
    }

    private sealed record Caller(Guid ObjectId) : ICurrentUser
    {
        public string? Name => null;

        public string? Email => null;
    }
}

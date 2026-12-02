using Peary.Application.Users;
using Peary.Domain.Events;
using Peary.Domain.Groups;
using Peary.Domain.Tasks;
using Peary.Domain.Users;

namespace Peary.UnitTests.Application;

/// <summary><c>DELETE /api/me</c> (ADR 0007).</summary>
public class DeleteAccountTests
{
    private static readonly DateTime Now = new(2026, 12, 2, 10, 0, 0, DateTimeKind.Utc);

    private readonly FakeStore _store = new();
    private readonly FakeCurrentUser _caller = new();
    private readonly FixedTime _time = new(Now);

    private DeleteAccountHandler Handler => new(_caller, _store, _store, _store, _store, _store, _time);

    [Fact]
    public async Task DeleteAccount_AloneInGroup_RemovesGroup()
    {
        var group = Group.Create("Casa", "Europe/Madrid", _caller.ObjectId, Now);
        _store.Groups.Add(group);
        _store.Tasks.Add(TaskItem.Create(group.Id, Details(), _caller.ObjectId, Now));

        await Handler.HandleAsync(CancellationToken.None);

        Assert.Empty(_store.Groups);
        Assert.Empty(_store.Tasks);
    }

    [Fact]
    public async Task DeleteAccount_SharedGroup_UnassignsTasksAndLeavesEvents()
    {
        var luis = Guid.NewGuid();
        var group = Group.Create("Casa", "Europe/Madrid", luis, Now);
        group.AddMember(_caller.ObjectId, Now);
        _store.Groups.Add(group);
        var task = TaskItem.Create(group.Id, Details(assigneeId: _caller.ObjectId), luis, Now);
        _store.Tasks.Add(task);
        var calendarEvent = CalendarEvent.Create(
            group.Id,
            new CalendarEventDetails(
                "Tutoría", null, null, new DateOnly(2026, 12, 3), null, new DateOnly(2026, 12, 3), null,
                [_caller.ObjectId, luis], null),
            luis,
            Now);
        _store.Events.Add(calendarEvent);

        await Handler.HandleAsync(CancellationToken.None);

        Assert.Same(group, Assert.Single(_store.Groups));
        Assert.False(group.IsMember(_caller.ObjectId));
        Assert.Null(task.AssigneeId);
        Assert.Equal([luis], calendarEvent.Participants.Select(p => p.UserId));
    }

    [Fact]
    public async Task DeleteAccount_LastAdmin_PromotesAndKeepsGroup()
    {
        var luis = Guid.NewGuid();
        var group = Group.Create("Casa", "Europe/Madrid", _caller.ObjectId, Now);
        group.AddMember(luis, Now.AddDays(1));
        _store.Groups.Add(group);

        await Handler.HandleAsync(CancellationToken.None);

        Assert.Single(_store.Groups);
        Assert.Equal(GroupRole.Admin, group.FindMember(luis)!.Role);
    }

    [Fact]
    public async Task DeleteAccount_AddsPendingIdentityDeletion()
    {
        await Handler.HandleAsync(CancellationToken.None);

        var pending = Assert.Single(_store.PendingIdentityDeletions);
        Assert.Equal((_caller.ObjectId, Now), (pending.UserId, pending.RequestedAt));
    }

    [Fact]
    public async Task DeleteAccount_Twice_KeepsOnePendingIdentityDeletion()
    {
        await Handler.HandleAsync(CancellationToken.None);
        await Handler.HandleAsync(CancellationToken.None);

        Assert.Single(_store.PendingIdentityDeletions);
    }

    [Fact]
    public async Task DeleteAccount_CallsAnonymiseThenDeletePersonalData()
    {
        _store.Users.Add(User.Create(_caller.ObjectId, "Ana", "ana@example.com", Now));

        await Handler.HandleAsync(CancellationToken.None);

        // After the groups were saved, all inside one transaction, and the pending row saved at the end
        Assert.Equal(
            [$"anonymise {_caller.ObjectId} after 1 saves", $"delete {_caller.ObjectId} after 1 saves"],
            _store.AccountCalls);
        Assert.Equal((1, 2), (_store.Transactions, _store.Saves));
        Assert.Empty(_store.Users);
    }

    private static TaskDetails Details(Guid? assigneeId = null) =>
        new("Recibos", null, assigneeId, null, null, TaskRecurrence.None, null);
}

using Peary.Application.Users;
using Peary.Domain.Groups;
using Peary.Domain.Errands;
using Peary.Domain.Users;

namespace Peary.UnitTests.Application;

/// <summary><c>DELETE /api/me</c> (ADR 0007).</summary>
public class DeleteAccountTests
{
    private static readonly DateTime Now = new(2026, 12, 2, 10, 0, 0, DateTimeKind.Utc);

    private readonly FakeStore _store = new();
    private readonly FakeCurrentUser _caller = new();
    private readonly FixedTime _time = new(Now);

    private DeleteAccountHandler Handler => new(_caller, _store, _store, _store, _store, _time);

    [Fact]
    public async Task DeleteAccount_AloneInGroup_RemovesGroup()
    {
        var group = Group.Create("Casa", "Europe/Madrid", _caller.ObjectId, Now);
        _store.Groups.Add(group);
        _store.Errands.Add(Errand.Create(group.Id, Details(), _caller.ObjectId, Now));

        await Handler.HandleAsync(CancellationToken.None);

        Assert.Empty(_store.Groups);
        Assert.Empty(_store.Errands);
    }

    [Fact]
    public async Task DeleteAccount_SharedGroup_MakesTheirErrandsForEveryone()
    {
        var luis = Guid.NewGuid();
        var group = Group.Create("Casa", "Europe/Madrid", luis, Now);
        group.AddMember(_caller.ObjectId, Now);
        _store.Groups.Add(group);
        var errand = Errand.Create(group.Id, Details(assigneeId: _caller.ObjectId), luis, Now);
        _store.Errands.Add(errand);

        await Handler.HandleAsync(CancellationToken.None);

        Assert.Same(group, Assert.Single(_store.Groups));
        Assert.False(group.IsMember(_caller.ObjectId));
        Assert.Null(errand.AssigneeId);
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

    private static ErrandDetails Details(Guid? assigneeId = null) =>
        new(
            "Recibos", ErrandCategory.Paperwork, null, assigneeId, new DateOnly(2026, 12, 1), null, null, null,
            ErrandRecurrence.None, ErrandReminder.None);
}

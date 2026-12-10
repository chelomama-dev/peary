using Peary.Domain.Groups;
using Peary.Domain.Errands;
using Peary.Domain.Users;

namespace Peary.UnitTests.Domain;

/// <summary>What the domain does when an account is deleted (ADR 0007).</summary>
public class AccountDeletionDomainTests
{
    private static readonly DateTime Now = new(2026, 12, 2, 10, 0, 0, DateTimeKind.Utc);

    [Fact]
    public void RemoveDeletedAccount_LastAdminWithOthers_PromotesEarliestJoined()
    {
        var (ana, luis, eva) = (Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid());
        var group = Group.Create("Casa", "Europe/Madrid", ana, Now);
        group.AddMember(luis, Now.AddDays(2));
        group.AddMember(eva, Now.AddDays(1));

        var nobodyLeft = group.RemoveDeletedAccount(ana);

        Assert.False(nobodyLeft);
        Assert.False(group.IsMember(ana));
        Assert.Equal(GroupRole.Admin, group.FindMember(eva)!.Role);
        Assert.Equal(GroupRole.Member, group.FindMember(luis)!.Role);
    }

    [Fact]
    public void RemoveDeletedAccount_TieOnJoinedAt_PromotesLowestUserId()
    {
        var ana = Guid.NewGuid();
        var low = Guid.Parse("00000000-0000-0000-0000-000000000001");
        var high = Guid.Parse("ffffffff-0000-0000-0000-000000000000");
        var group = Group.Create("Casa", "Europe/Madrid", ana, Now);
        group.AddMember(high, Now.AddDays(1));
        group.AddMember(low, Now.AddDays(1));

        group.RemoveDeletedAccount(ana);

        Assert.Equal(GroupRole.Admin, group.FindMember(low)!.Role);
        Assert.Equal(GroupRole.Member, group.FindMember(high)!.Role);
    }

    [Fact]
    public void RemoveDeletedAccount_OtherAdminRemains_PromotesNobody()
    {
        var (ana, luis, eva) = (Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid());
        var group = Group.Create("Casa", "Europe/Madrid", ana, Now);
        group.AddMember(eva, Now.AddDays(1));
        group.AddMember(luis, Now.AddDays(2));
        group.ChangeRole(luis, GroupRole.Admin);

        Assert.False(group.RemoveDeletedAccount(ana));

        Assert.Equal(GroupRole.Member, group.FindMember(eva)!.Role);
        Assert.Equal(GroupRole.Admin, group.FindMember(luis)!.Role);
    }

    [Fact]
    public void RemoveDeletedAccount_PlainMember_PromotesNobody()
    {
        var (ana, luis) = (Guid.NewGuid(), Guid.NewGuid());
        var group = Group.Create("Casa", "Europe/Madrid", ana, Now);
        group.AddMember(luis, Now.AddDays(1));

        Assert.False(group.RemoveDeletedAccount(luis));

        Assert.Equal(GroupRole.Admin, group.FindMember(ana)!.Role);
        Assert.Single(group.Members);
    }

    [Fact]
    public void RemoveDeletedAccount_Alone_ReturnsTrue()
    {
        var ana = Guid.NewGuid();
        var group = Group.Create("Casa", "Europe/Madrid", ana, Now);

        Assert.True(group.RemoveDeletedAccount(ana));
        Assert.Empty(group.Members);
    }

    [Fact]
    public void Complete_RecurringErrandWithDeletedCreator_NextHasNullCreator()
    {
        var errand = Errand.Create(
            Guid.NewGuid(),
            new ErrandDetails(
                "Sacar la basura", ErrandCategory.Home, null, null, new DateOnly(2026, 12, 3), null, null, null,
                ErrandRecurrence.Weekly, ErrandReminder.None),
            Guid.NewGuid(),
            Now);
        // What the database leaves after the creator's account was deleted
        typeof(Errand).GetProperty(nameof(Errand.CreatedById))!.SetValue(errand, null);

        var next = errand.Complete(Guid.NewGuid(), Now, new DateOnly(2026, 12, 3));

        Assert.NotNull(next);
        Assert.Null(next.CreatedById);
    }

    [Fact]
    public void PendingIdentityDeletion_RecordFailedAttempt_IncrementsAndStamps()
    {
        var userId = Guid.NewGuid();
        var deletion = PendingIdentityDeletion.Create(userId, Now);

        Assert.Equal((userId, Now, 0, (DateTime?)null),
            (deletion.UserId, deletion.RequestedAt, deletion.Attempts, deletion.LastAttemptAt));

        deletion.RecordFailedAttempt(Now.AddMinutes(5));
        deletion.RecordFailedAttempt(Now.AddMinutes(10));

        Assert.Equal((2, (DateTime?)Now.AddMinutes(10)), (deletion.Attempts, deletion.LastAttemptAt));
    }

    [Fact]
    public void PendingIdentityDeletion_MarkIdentityDeleted_StampsOnce()
    {
        var deletion = PendingIdentityDeletion.Create(Guid.NewGuid(), Now);

        deletion.MarkIdentityDeleted(Now.AddMinutes(5));
        deletion.MarkIdentityDeleted(Now.AddMinutes(10));

        Assert.Equal(Now.AddMinutes(5), deletion.IdentityDeletedAt);
        Assert.Equal(TimeSpan.FromDays(2), PendingIdentityDeletion.KeptAfterIdentityDeletion);
    }
}

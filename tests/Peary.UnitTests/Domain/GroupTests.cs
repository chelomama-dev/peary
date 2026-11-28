using Peary.Domain.Common;
using Peary.Domain.Groups;

namespace Peary.UnitTests.Domain;

public class GroupTests
{
    private static readonly DateTime Now = new(2026, 11, 25, 17, 46, 0, DateTimeKind.Utc);
    private static readonly Guid Ana = Guid.NewGuid();
    private static readonly Guid Luis = Guid.NewGuid();

    [Fact]
    public void Create_MakesTheCreatorTheFirstAdmin()
    {
        var group = Group.Create("  Casa ", "Europe/Madrid", Ana, Now);

        Assert.Equal("Casa", group.Name);
        var member = Assert.Single(group.Members);
        Assert.Equal((Ana, GroupRole.Admin, Now), (member.UserId, member.Role, member.JoinedAt));
    }

    [Theory]
    [InlineData("", "Europe/Madrid")]
    [InlineData("   ", "Europe/Madrid")]
    [InlineData("Casa", "Romance Standard Time")]
    [InlineData("Casa", "Not/AZone")]
    public void Create_WithInvalidNameOrTimeZone_Throws(string name, string timeZone)
    {
        Assert.Throws<ArgumentException>(() => Group.Create(name, timeZone, Ana, Now));
    }

    [Fact]
    public void Rename_LongerThan60Characters_Throws()
    {
        var group = Group.Create("Casa", "Europe/Madrid", Ana, Now);

        Assert.Throws<ArgumentException>(() => group.Rename(new string('a', 61)));
        group.Rename(new string('a', 60));
    }

    [Fact]
    public void AddMember_Twice_KeepsOneMembership()
    {
        var group = Group.Create("Casa", "Europe/Madrid", Ana, Now);

        group.AddMember(Luis, Now);
        group.AddMember(Luis, Now.AddDays(1));

        Assert.Equal(2, group.Members.Count);
        Assert.Equal(GroupRole.Member, group.FindMember(Luis)!.Role);
    }

    [Fact]
    public void ChangeRole_OfTheLastAdmin_Throws()
    {
        var group = Group.Create("Casa", "Europe/Madrid", Ana, Now);
        group.AddMember(Luis, Now);

        Assert.Throws<DomainException>(() => group.ChangeRole(Ana, GroupRole.Member));
    }

    [Fact]
    public void ChangeRole_WithAnotherAdmin_LetsTheFirstStepDown()
    {
        var group = Group.Create("Casa", "Europe/Madrid", Ana, Now);
        group.AddMember(Luis, Now);

        group.ChangeRole(Luis, GroupRole.Admin);
        group.ChangeRole(Ana, GroupRole.Member);

        Assert.Equal(GroupRole.Member, group.FindMember(Ana)!.Role);
        Assert.Equal(GroupRole.Admin, group.FindMember(Luis)!.Role);
    }

    [Fact]
    public void RemoveMember_TheLastAdminWhileOthersRemain_Throws()
    {
        var group = Group.Create("Casa", "Europe/Madrid", Ana, Now);
        group.AddMember(Luis, Now);

        Assert.Throws<DomainException>(() => group.RemoveMember(Ana));
        Assert.Equal(2, group.Members.Count);
    }

    [Fact]
    public void RemoveMember_APlainMember_LeavesTheRest()
    {
        var group = Group.Create("Casa", "Europe/Madrid", Ana, Now);
        group.AddMember(Luis, Now);

        var empty = group.RemoveMember(Luis);

        Assert.False(empty);
        Assert.False(group.IsMember(Luis));
    }

    [Fact]
    public void RemoveMember_TheLastOne_ReportsTheGroupIsEmpty()
    {
        var group = Group.Create("Casa", "Europe/Madrid", Ana, Now);

        Assert.True(group.RemoveMember(Ana));
        Assert.Empty(group.Members);
    }

    [Fact]
    public void RemoveMember_AnAdminWithAnotherAdmin_CanLeave()
    {
        var group = Group.Create("Casa", "Europe/Madrid", Ana, Now);
        group.AddMember(Luis, Now);
        group.ChangeRole(Luis, GroupRole.Admin);

        Assert.False(group.RemoveMember(Ana));
    }
}

using Peary.Application.Common;
using Peary.Application.Devices;
using Peary.Application.Groups;
using Peary.Application.Invitations;
using Peary.Application.Users;
using Peary.Domain.Common;
using Peary.Domain.Devices;
using Peary.Domain.Groups;
using Peary.Domain.Invitations;
using Peary.Domain.Users;

namespace Peary.UnitTests.Application;

public class HandlerTests
{
    private static readonly DateTime Now = new(2026, 11, 25, 17, 46, 0, DateTimeKind.Utc);

    private readonly FakeStore _store = new();
    private readonly FakeCurrentUser _caller = new();
    private readonly FixedTime _time = new(Now);
    private readonly GroupContext _context = new();

    private CurrentUserProvisioner Provisioner => new(_caller, _store, _store, _time);
    private GroupResponseBuilder Responses => new(_store);

    // Users and groups --------------------------------------------------------------------------------------------

    [Fact]
    public async Task GetMe_CreatesTheUserOnce_AndRefreshesTheProfile()
    {
        var handler = new GetMeHandler(Provisioner, _store, _store, _store, _store, _time);

        await handler.HandleAsync(CancellationToken.None);
        _caller.Name = "Ana María";
        var me = await handler.HandleAsync(CancellationToken.None);

        var user = Assert.Single(_store.Users);
        Assert.Equal(_caller.ObjectId, user.Id);
        Assert.Equal("Ana María", me.Name);
    }

    [Fact]
    public async Task GetMe_DeletedAccount_ThrowsAndDoesntCreateTheUser()
    {
        _store.PendingIdentityDeletions.Add(PendingIdentityDeletion.Create(_caller.ObjectId, Now.AddMinutes(-1)));
        var handler = new GetMeHandler(Provisioner, _store, _store, _store, _store, _time);

        await Assert.ThrowsAsync<AccountDeletedException>(() => handler.HandleAsync(CancellationToken.None));

        Assert.Empty(_store.Users);
    }

    [Fact]
    public async Task GetMe_DeletedAccount_ConfirmedInEntra_StillThrows()
    {
        var pending = PendingIdentityDeletion.Create(_caller.ObjectId, Now.AddHours(-2));
        pending.MarkIdentityDeleted(Now.AddHours(-1));
        _store.PendingIdentityDeletions.Add(pending);

        await Assert.ThrowsAsync<AccountDeletedException>(() => Provisioner.EnsureAsync(CancellationToken.None));
        Assert.Empty(_store.Users);
    }

    [Fact]
    public async Task GetMe_OrdersGroupsByNameIgnoringCase()
    {
        var me = AddUser(_caller.ObjectId, "Ana", _caller.Email);
        _store.Groups.Add(Group.Create("piso", "Europe/Madrid", me.Id, Now));
        _store.Groups.Add(Group.Create("Casa", "Europe/Madrid", me.Id, Now));
        _store.Groups.Add(Group.Create("Abuela", "Europe/Madrid", Guid.NewGuid(), Now));

        var result = await new GetMeHandler(Provisioner, _store, _store, _store, _store, _time)
            .HandleAsync(CancellationToken.None);

        Assert.Equal(["Casa", "piso"], result.Groups.Select(g => g.Name));
    }

    [Fact]
    public async Task GetMe_ListsOnlyOpenInvitationsForMyEmail()
    {
        var inviter = AddUser(Guid.NewGuid(), null, "luis@example.com");
        var group = Group.Create("Casa", "Europe/Madrid", inviter.Id, Now);
        _store.Groups.Add(group);
        var open = Invitation.Create(group.Id, "ana@example.com", inviter.Id, Now);
        _store.Invitations.Add(open);
        _store.Invitations.Add(Invitation.Create(group.Id, "other@example.com", inviter.Id, Now));
        var other = Group.Create("Piso", "Europe/Madrid", inviter.Id, Now);
        _store.Groups.Add(other);
        _store.Invitations.Add(Invitation.Create(other.Id, "ana@example.com", inviter.Id, Now.AddDays(-8)));

        var me = await new GetMeHandler(Provisioner, _store, _store, _store, _store, _time)
            .HandleAsync(CancellationToken.None);

        var item = Assert.Single(me.Invitations);
        Assert.Equal(open.Id, item.InvitationId);
        Assert.Equal("Casa", item.Group.Name);
        Assert.Null(item.InvitedBy);
    }

    [Fact]
    public async Task CreateGroup_WithInvalidFields_ReportsEveryError()
    {
        var handler = new CreateGroupHandler(Provisioner, _store, Responses, _store, _time);

        var error = await Assert.ThrowsAsync<ValidationException>(
            () => handler.HandleAsync(new CreateGroupRequest(" ", "Europe/Nowhere"), CancellationToken.None));

        Assert.Equal(["name", "timeZone"], error.Errors.Keys.Order());
        Assert.Empty(_store.Groups);
    }

    [Fact]
    public async Task GroupAccess_ForANonMember_IsNotFound()
    {
        var group = Group.Create("Casa", "Europe/Madrid", Guid.NewGuid(), Now);
        _store.Groups.Add(group);

        await Assert.ThrowsAsync<NotFoundException>(
            () => new GroupAccess(_caller, _store, _context).EnterAsync(group.Id, false, CancellationToken.None));
    }

    [Fact]
    public async Task GroupAccess_ForAMemberOnAnAdminEndpoint_IsForbidden()
    {
        var group = Group.Create("Casa", "Europe/Madrid", Guid.NewGuid(), Now);
        group.AddMember(_caller.ObjectId, Now);
        _store.Groups.Add(group);
        var access = new GroupAccess(_caller, _store, _context);

        await Assert.ThrowsAsync<ForbiddenException>(() => access.EnterAsync(group.Id, true, CancellationToken.None));
        await access.EnterAsync(group.Id, false, CancellationToken.None);
        Assert.Equal((group.Id, GroupRole.Member), (_context.GroupId, _context.Role));
    }

    [Fact]
    public async Task RemoveMember_SomeoneElse_AsPlainMember_IsForbidden()
    {
        var admin = Guid.NewGuid();
        var group = await EnterNewGroupAsync(admin, GroupRole.Member);

        await Assert.ThrowsAsync<ForbiddenException>(
            () => new RemoveMemberHandler(_context, _store, _store, _store, _store, _time).HandleAsync(admin, CancellationToken.None));
        Assert.Equal(2, group.Members.Count);
    }

    [Fact]
    public async Task RemoveMember_TheLastMember_DeletesTheGroup()
    {
        var group = Group.Create("Casa", "Europe/Madrid", _caller.ObjectId, Now);
        _store.Groups.Add(group);
        await new GroupAccess(_caller, _store, _context).EnterAsync(group.Id, false, CancellationToken.None);

        await new RemoveMemberHandler(_context, _store, _store, _store, _store, _time).HandleAsync(_caller.ObjectId, CancellationToken.None);

        Assert.Empty(_store.Groups);
        Assert.Equal(1, _store.Saves);
    }

    [Fact]
    public async Task RemoveMember_SomeoneNotInTheGroup_IsNotFound()
    {
        await EnterNewGroupAsync(Guid.NewGuid(), GroupRole.Member, callerIsCreator: true);

        await Assert.ThrowsAsync<NotFoundException>(
            () => new RemoveMemberHandler(_context, _store, _store, _store, _store, _time).HandleAsync(Guid.NewGuid(), CancellationToken.None));
    }

    [Fact]
    public async Task ChangeMemberRole_LastAdmin_IsAConflict()
    {
        await EnterNewGroupAsync(Guid.NewGuid(), GroupRole.Member, callerIsCreator: true);

        await Assert.ThrowsAsync<DomainException>(() => new ChangeMemberRoleHandler(_context, _store, Responses, _store)
            .HandleAsync(_caller.ObjectId, new ChangeMemberRoleRequest("member"), CancellationToken.None));
    }

    // Invitations -------------------------------------------------------------------------------------------------

    [Fact]
    public async Task Invite_ANewAddress_IsCreated_AndAgainIsRenewed()
    {
        await EnterNewGroupAsync(Guid.NewGuid(), GroupRole.Member, callerIsCreator: true);
        var handler = NewInviteHandler();

        var first = await handler.HandleAsync(new InviteRequest(" Lucia@Example.com"), CancellationToken.None);
        _time.UtcNow = Now.AddDays(2);
        var second = await handler.HandleAsync(new InviteRequest("lucia@example.com"), CancellationToken.None);

        Assert.True(first.Created);
        Assert.False(second.Created);
        Assert.Equal(first.Invitation.InvitationId, second.Invitation.InvitationId);
        Assert.Equal(Now.AddDays(9), second.Invitation.ExpiresAt);
        Assert.Single(_store.Invitations);
    }

    [Fact]
    public async Task Invite_AgainAfterExpiry_ReplacesItWithANewOne()
    {
        await EnterNewGroupAsync(Guid.NewGuid(), GroupRole.Member, callerIsCreator: true);
        var handler = NewInviteHandler();
        var first = await handler.HandleAsync(new InviteRequest("lucia@example.com"), CancellationToken.None);

        _time.UtcNow = Now.AddDays(8);
        var again = await handler.HandleAsync(new InviteRequest("lucia@example.com"), CancellationToken.None);

        Assert.True(again.Created);
        Assert.Equal(Now.AddDays(8), again.Invitation.CreatedAt);
        Assert.NotEqual(first.Invitation.InvitationId, again.Invitation.InvitationId);
        Assert.Equal(again.Invitation.InvitationId, Assert.Single(_store.Invitations).Id);
    }

    [Fact]
    public async Task Invite_AMembersAddress_IsAConflict()
    {
        var member = AddUser(Guid.NewGuid(), "Luis", "luis@example.com");
        await EnterNewGroupAsync(member.Id, GroupRole.Member, callerIsCreator: true);

        await Assert.ThrowsAsync<DomainException>(
            () => NewInviteHandler().HandleAsync(new InviteRequest("LUIS@example.com"), CancellationToken.None));
    }

    [Fact]
    public async Task Invite_MyOwnNewAddress_IsAConflict_EvenBeforeMyProfileWasRefreshed()
    {
        await EnterNewGroupAsync(Guid.NewGuid(), GroupRole.Member, callerIsCreator: true);
        // The token now carries a new address that the stored user doesn't have yet
        _caller.Email = "ana.new@example.com";

        await Assert.ThrowsAsync<DomainException>(
            () => NewInviteHandler().HandleAsync(new InviteRequest("ana.new@example.com"), CancellationToken.None));
        Assert.Empty(_store.Invitations);
    }

    [Fact]
    public async Task Accept_AddsTheCallerAsMember_AndDeletesTheInvitation()
    {
        var admin = AddUser(Guid.NewGuid(), "Luis", "luis@example.com");
        var group = Group.Create("Casa", "Europe/Madrid", admin.Id, Now);
        _store.Groups.Add(group);
        var invitation = Invitation.Create(group.Id, _caller.Email!, admin.Id, Now);
        _store.Invitations.Add(invitation);

        var joined = await NewAcceptHandler().HandleAsync(invitation.Id, CancellationToken.None);

        Assert.Equal("member", joined.MyRole);
        Assert.Equal(GroupRole.Member, group.FindMember(_caller.ObjectId)!.Role);
        Assert.Empty(_store.Invitations);
    }

    [Theory]
    [InlineData("someone.else@example.com", 0)]
    [InlineData("ana@example.com", 7)]
    public async Task Accept_SentToAnotherAddressOrExpired_IsNotFound(string sentTo, int daysLater)
    {
        var admin = AddUser(Guid.NewGuid(), "Luis", "luis@example.com");
        var group = Group.Create("Casa", "Europe/Madrid", admin.Id, Now);
        _store.Groups.Add(group);
        var invitation = Invitation.Create(group.Id, sentTo, admin.Id, Now);
        _store.Invitations.Add(invitation);
        _time.UtcNow = Now.AddDays(daysLater);

        await Assert.ThrowsAsync<NotFoundException>(
            () => NewAcceptHandler().HandleAsync(invitation.Id, CancellationToken.None));
        Assert.False(group.IsMember(_caller.ObjectId));
    }

    [Fact]
    public async Task PurgeExpiredInvitations_KeepsTheOpenOnesAndThoseExpiredLessThanADayAgo()
    {
        var group = Guid.NewGuid();
        var open = Invitation.Create(group, "a@example.com", Guid.NewGuid(), Now);
        var expiredToday = Invitation.Create(group, "b@example.com", Guid.NewGuid(), Now.AddDays(-7).AddHours(-23));
        var expiredYesterday = Invitation.Create(group, "c@example.com", Guid.NewGuid(), Now.AddDays(-8).AddHours(-1));
        _store.Invitations.AddRange([open, expiredToday, expiredYesterday]);

        var deleted = await new PurgeExpiredInvitationsHandler(_store).HandleAsync(Now, CancellationToken.None);

        Assert.Equal(1, deleted);
        Assert.Equal([open, expiredToday], _store.Invitations);
    }

    // Devices -----------------------------------------------------------------------------------------------------

    [Fact]
    public async Task RegisterDevice_AnInstallationOfAnotherUser_MovesToTheCaller()
    {
        var installationId = Guid.NewGuid();
        _store.Devices.Add(Device.Register(installationId, Guid.NewGuid(), DevicePlatform.Android, "old", Now));

        await new RegisterDeviceHandler(Provisioner, _store, _store, _time)
            .HandleAsync(installationId, new RegisterDeviceRequest("android", "new"), CancellationToken.None);

        var device = Assert.Single(_store.Devices);
        Assert.Equal((_caller.ObjectId, "new"), (device.UserId, device.PushToken));
    }

    [Fact]
    public async Task UnregisterDevice_OfAnotherUser_LeavesItAlone()
    {
        var installationId = Guid.NewGuid();
        _store.Devices.Add(Device.Register(installationId, Guid.NewGuid(), DevicePlatform.Android, "token", Now));

        await new UnregisterDeviceHandler(_caller, _store, _store).HandleAsync(installationId, CancellationToken.None);

        Assert.Single(_store.Devices);
    }

    // Helpers -----------------------------------------------------------------------------------------------------

    private User AddUser(Guid id, string? name, string? email)
    {
        var user = User.Create(id, name, email, Now);
        _store.Users.Add(user);
        return user;
    }

    /// <summary>
    /// A group with the caller and <paramref name="other"/>. The creator (first admin) is <paramref name="other"/>,
    /// or the caller if <paramref name="callerIsCreator"/>; the other one gets <paramref name="otherRole"/>.
    /// </summary>
    private async Task<Group> EnterNewGroupAsync(Guid other, GroupRole otherRole, bool callerIsCreator = false)
    {
        if (!_store.Users.Exists(u => u.Id == _caller.ObjectId))
        {
            AddUser(_caller.ObjectId, _caller.Name, _caller.Email);
        }

        var (creator, joiner) = callerIsCreator ? (_caller.ObjectId, other) : (other, _caller.ObjectId);
        var group = Group.Create("Casa", "Europe/Madrid", creator, Now);
        group.AddMember(joiner, Now);
        if (callerIsCreator && otherRole == GroupRole.Admin)
        {
            group.ChangeRole(other, GroupRole.Admin);
        }
        _store.Groups.Add(group);

        await new GroupAccess(_caller, _store, _context).EnterAsync(group.Id, false, CancellationToken.None);
        return group;
    }

    private InviteHandler NewInviteHandler() => new(_context, Provisioner, _store, _store, _store, _store, _time);

    private AcceptInvitationHandler NewAcceptHandler() =>
        new(new ReceivedInvitations(_caller, _store, _time), Provisioner, _store, _store, Responses, _store, _time);
}

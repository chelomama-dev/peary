using Microsoft.Extensions.Logging.Abstractions;
using Peary.Application.Common;
using Peary.Application.Groups;
using Peary.Application.Locations;
using Peary.Application.Notifications;
using Peary.Application.Users;
using Peary.Domain.Devices;
using Peary.Domain.Groups;
using Peary.Domain.Locations;
using Peary.Domain.Users;

namespace Peary.UnitTests.Application;

/// <summary>ADR 0011 and docs/api.md, "My location", "The group's locations" and "Ask for fresh locations".</summary>
public class LocationHandlerTests
{
    private static readonly DateTime Now = new(2026, 12, 11, 17, 46, 0, DateTimeKind.Utc);

    // Made-up coordinates: no real person's position
    private const double Lat = 10.5;
    private const double Lon = -20.25;

    private readonly FakeStore _store = new();
    private readonly FakeCurrentUser _caller = new();
    private readonly FixedTime _time = new(Now);
    private readonly GroupContext _context = new();
    private readonly LocationRequestThrottle _throttle = new();
    private readonly RecordingRequester _requester = new();

    private PutMyLocationHandler Put => new(_caller, _store, _store, _time);

    // PUT /api/me/location ----------------------------------------------------------------------------------------

    [Fact]
    public async Task Put_WhenSharingWithNoGroup_StoresNothing_AndSaysSo()
    {
        await NewGroupAsync(callerShares: false);

        var result = await Put.HandleAsync(Body(Now.AddMinutes(-1)), CancellationToken.None);

        Assert.False(result.Sharing);
        Assert.Empty(_store.Locations);
    }

    [Fact]
    public async Task Put_WhenSharing_StoresThePosition()
    {
        await NewGroupAsync(callerShares: true);

        var result = await Put.HandleAsync(Body(Now.AddMinutes(-1), accuracy: 18.5), CancellationToken.None);

        Assert.True(result.Sharing);
        var location = Assert.Single(_store.Locations);
        Assert.Equal(
            (_caller.ObjectId, Lat, Lon, 18.5, Now.AddMinutes(-1), Now),
            (location.UserId, location.Latitude, location.Longitude, location.Accuracy, location.CapturedAt,
                location.ReceivedAt));
    }

    [Fact]
    public async Task Put_AnOlderCapture_DoesntOverwrite_AndStillAnswers()
    {
        await NewGroupAsync(callerShares: true);
        await Put.HandleAsync(Body(Now.AddMinutes(-1)), CancellationToken.None);

        var result = await Put.HandleAsync(Body(Now.AddMinutes(-20), latitude: 1), CancellationToken.None);

        Assert.True(result.Sharing);
        var location = Assert.Single(_store.Locations);
        Assert.Equal((Lat, Now.AddMinutes(-1)), (location.Latitude, location.CapturedAt));
    }

    [Fact]
    public async Task Put_TakesAnyOffset_AsUtc()
    {
        await NewGroupAsync(callerShares: true);

        await Put.HandleAsync(Body("2026-12-11T18:40:00+01:00"), CancellationToken.None);

        var location = Assert.Single(_store.Locations);
        Assert.Equal(new DateTime(2026, 12, 11, 17, 40, 0, DateTimeKind.Utc), location.CapturedAt);
        Assert.Equal(DateTimeKind.Utc, location.CapturedAt.Kind);
    }

    public static TheoryData<PutLocationRequest, string> InvalidBodies => new()
    {
        { new PutLocationRequest(null, Lon, 10, "2026-12-11T17:40:00Z"), "latitude" },
        { new PutLocationRequest(90.5, Lon, 10, "2026-12-11T17:40:00Z"), "latitude" },
        { new PutLocationRequest(Lat, -181, 10, "2026-12-11T17:40:00Z"), "longitude" },
        { new PutLocationRequest(Lat, null, 10, "2026-12-11T17:40:00Z"), "longitude" },
        { new PutLocationRequest(Lat, Lon, -1, "2026-12-11T17:40:00Z"), "accuracy" },
        { new PutLocationRequest(Lat, Lon, 100_001, "2026-12-11T17:40:00Z"), "accuracy" },
        { new PutLocationRequest(Lat, Lon, null, "2026-12-11T17:40:00Z"), "accuracy" },
        { new PutLocationRequest(Lat, Lon, 10, null), "capturedAt" },
        { new PutLocationRequest(Lat, Lon, 10, "ayer"), "capturedAt" },
        // No offset: it could be any instant
        { new PutLocationRequest(Lat, Lon, 10, "2026-12-11T17:40:00"), "capturedAt" },
        // More than 5 minutes ahead (clock skew)
        { new PutLocationRequest(Lat, Lon, 10, "2026-12-11T17:51:01Z"), "capturedAt" },
    };

    [Theory]
    [MemberData(nameof(InvalidBodies))]
    public async Task Put_WithAFieldOutOfRange_IsAValidationError(PutLocationRequest body, string field)
    {
        await NewGroupAsync(callerShares: true);

        var error = await Assert.ThrowsAsync<ValidationException>(() => Put.HandleAsync(body, CancellationToken.None));

        Assert.Equal([field], error.Errors.Keys);
        Assert.Empty(_store.Locations);
    }

    [Fact]
    public async Task Put_FiveMinutesAhead_IsAccepted()
    {
        await NewGroupAsync(callerShares: true);

        await Put.HandleAsync(Body(Now.AddMinutes(5)), CancellationToken.None);

        Assert.Single(_store.Locations);
    }

    [Fact]
    public async Task Delete_RemovesMyPosition_AndNobodyElses()
    {
        _store.Locations.Add(Location(_caller.ObjectId, Now));
        _store.Locations.Add(Location(Guid.NewGuid(), Now));

        await new DeleteMyLocationHandler(_caller, _store).HandleAsync(CancellationToken.None);
        await new DeleteMyLocationHandler(_caller, _store).HandleAsync(CancellationToken.None);

        Assert.DoesNotContain(_store.Locations, l => l.UserId == _caller.ObjectId);
        Assert.Single(_store.Locations);
    }

    // Stopping sharing deletes the position -----------------------------------------------------------------------

    [Fact]
    public async Task TurningOffTheLastShare_DeletesThePosition()
    {
        await NewGroupAsync(callerShares: true);
        _store.Locations.Add(Location(_caller.ObjectId, Now));

        var group = await ChangeMembership(new ChangeMembershipRequest(null, false));

        Assert.Empty(_store.Locations);
        Assert.False(group.Members.Single(m => m.UserId == _caller.ObjectId).SharesLocation);
    }

    [Fact]
    public async Task TurningOffOneOfTwoShares_KeepsThePosition()
    {
        var other = Group.Create("Piso", "Europe/Madrid", _caller.ObjectId, Now);
        other.ShareLocation(_caller.ObjectId, true);
        _store.Groups.Add(other);
        await NewGroupAsync(callerShares: true);
        _store.Locations.Add(Location(_caller.ObjectId, Now));

        await ChangeMembership(new ChangeMembershipRequest(null, false));

        Assert.Single(_store.Locations);
    }

    [Fact]
    public async Task ChangingOnlyShifts_KeepsThePosition_AndLocationSharing()
    {
        await NewGroupAsync(callerShares: true);
        _store.Locations.Add(Location(_caller.ObjectId, Now));

        var group = await ChangeMembership(new ChangeMembershipRequest(true, null));

        Assert.Single(_store.Locations);
        var me = group.Members.Single(m => m.UserId == _caller.ObjectId);
        Assert.Equal((true, true), (me.SharesShifts, me.SharesLocation));
    }

    [Fact]
    public async Task Leaving_TheLastGroupThatHadIt_DeletesThePosition()
    {
        var luis = Guid.NewGuid();
        var group = await NewGroupAsync(callerShares: true, other: luis);
        // The last admin can't leave while others stay
        group.ChangeRole(luis, GroupRole.Admin);
        _store.Locations.Add(Location(_caller.ObjectId, Now));

        await new RemoveMemberHandler(_context, _store, _store, _store, _store, _time)
            .HandleAsync(_caller.ObjectId, CancellationToken.None);

        Assert.Empty(_store.Locations);
    }

    [Fact]
    public async Task BeingRemoved_DeletesTheirPosition_NotTheAdmins()
    {
        var luis = Guid.NewGuid();
        // The caller is the admin here
        await NewGroupAsync(callerShares: true, otherShares: true, other: luis);
        _store.Locations.Add(Location(_caller.ObjectId, Now));
        _store.Locations.Add(Location(luis, Now));

        await new RemoveMemberHandler(_context, _store, _store, _store, _store, _time)
            .HandleAsync(luis, CancellationToken.None);

        Assert.Equal([_caller.ObjectId], _store.Locations.Select(l => l.UserId));
    }

    [Fact]
    public async Task DeletingTheAccount_DeletesThePosition()
    {
        _store.Users.Add(User.Create(_caller.ObjectId, "Ana", null, Now));
        await NewGroupAsync(callerShares: true);
        _store.Locations.Add(Location(_caller.ObjectId, Now));

        await new DeleteAccountHandler(_caller, _store, _store, _store, _store, _time)
            .HandleAsync(CancellationToken.None);

        Assert.Empty(_store.Locations);
    }

    // GET /api/groups/{groupId}/locations -------------------------------------------------------------------------

    [Fact]
    public async Task List_OnlyMembersWhoShare_WithARecentPosition_InTheGroupsOrder()
    {
        var luis = Guid.NewGuid();
        var marta = Guid.NewGuid();
        var pablo = Guid.NewGuid();
        var group = await NewGroupAsync(callerShares: true);
        group.AddMember(luis, Now.AddMinutes(1));
        group.AddMember(marta, Now.AddMinutes(2));
        group.AddMember(pablo, Now.AddMinutes(3));
        group.ShareLocation(luis, true);
        group.ShareLocation(pablo, true);
        _store.Users.Add(User.Create(luis, "Luis", null, Now));
        _store.Locations.Add(Location(luis, Now.AddMinutes(-10)));
        _store.Locations.Add(Location(_caller.ObjectId, Now.AddHours(-23)));
        // Doesn't share: not listed even with a position
        _store.Locations.Add(Location(marta, Now));
        // Older than 24 hours
        _store.Locations.Add(Location(pablo, Now.AddHours(-24).AddSeconds(-1)));

        var result = await new ListGroupLocationsHandler(_context, _store, _store, _store, _time)
            .HandleAsync(CancellationToken.None);

        Assert.Equal([_caller.ObjectId, luis], result.Members.Select(m => m.UserId));
        var first = result.Members[1];
        Assert.Equal(("Luis", Lat, Lon, Now.AddMinutes(-10)), (first.Name, first.Latitude, first.Longitude, first.CapturedAt));
    }

    // POST /api/groups/{groupId}/locations/refresh ----------------------------------------------------------------

    [Fact]
    public async Task Refresh_AsksTheOthersWhoShare_WithAMissingOrOldPosition()
    {
        var (fresh, stale, missing, notSharing) = (Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid());
        var group = await NewGroupAsync(callerShares: true);
        foreach (var member in new[] { fresh, stale, missing, notSharing })
        {
            group.AddMember(member, Now);
            group.ShareLocation(member, member != notSharing);
        }

        _store.Locations.Add(Location(fresh, Now.AddMinutes(-4)));
        _store.Locations.Add(Location(stale, Now.AddMinutes(-6)));

        await Refresh().HandleAsync(CancellationToken.None);

        // Never the caller, whatever their position
        Assert.Equal(new[] { stale, missing }.Order(), Assert.Single(_requester.Asked).Order());
    }

    [Fact]
    public async Task Refresh_AsksAMemberAtMostOnceEveryFiveMinutes_WhoeverAsks()
    {
        var luis = Guid.NewGuid();
        var group = await NewGroupAsync(callerShares: false, otherShares: true, other: luis);

        await Refresh().HandleAsync(CancellationToken.None);
        _time.UtcNow = Now.AddMinutes(4);
        await Refresh().HandleAsync(CancellationToken.None);
        // Another member asking within the 5 minutes: still throttled
        var marta = new FakeCurrentUser();
        group.AddMember(marta.ObjectId, Now);
        var martasContext = new GroupContext();
        await new GroupAccess(marta, _store, martasContext).EnterAsync(group.Id, false, CancellationToken.None);
        await new RequestFreshLocationsHandler(martasContext, _store, _store, _throttle, _requester, _time)
            .HandleAsync(CancellationToken.None);
        Assert.Single(_requester.Asked);

        _time.UtcNow = Now.AddMinutes(5);
        await Refresh().HandleAsync(CancellationToken.None);

        Assert.Equal(2, _requester.Asked.Count);
        Assert.All(_requester.Asked, asked => Assert.Equal([luis], asked));
    }

    [Fact]
    public async Task Refresh_WithNobodyToAsk_SendsNothing()
    {
        var luis = Guid.NewGuid();
        await NewGroupAsync(callerShares: true, otherShares: true, other: luis);
        _store.Locations.Add(Location(luis, Now.AddMinutes(-1)));

        await Refresh().HandleAsync(CancellationToken.None);

        Assert.Empty(_requester.Asked);
    }

    [Fact]
    public void Throttle_ForgetsMembersAskedLongAgo()
    {
        var luis = Guid.NewGuid();

        Assert.True(_throttle.TryAcquire(luis, Now));
        Assert.False(_throttle.TryAcquire(luis, Now.AddMinutes(4).AddSeconds(59)));
        Assert.True(_throttle.TryAcquire(luis, Now.AddMinutes(5)));
        Assert.True(_throttle.TryAcquire(Guid.NewGuid(), Now.AddMinutes(5)));
    }

    [Fact]
    public async Task Purge_DeletesPositionsOlderThan24Hours()
    {
        _store.Locations.Add(Location(Guid.NewGuid(), Now.AddHours(-24).AddSeconds(-1)));
        _store.Locations.Add(Location(Guid.NewGuid(), Now.AddHours(-24)));

        var deleted = await new PurgeStaleLocationsHandler(_store).HandleAsync(Now, CancellationToken.None);

        Assert.Equal(1, deleted);
        Assert.Single(_store.Locations);
    }

    // The locationRequest push ------------------------------------------------------------------------------------

    [Fact]
    public async Task PushRequester_SendsADataOnlyLocationRequest_ToEachPhone()
    {
        var luis = Guid.NewGuid();
        _store.Devices.Add(Device.Register(Guid.NewGuid(), luis, DevicePlatform.Android, "token-luis", Now));
        var sender = new RecordingSender();
        var requester = new LocationPushRequester(
            new UserPush(_store, sender, NullLogger<UserPush>.Instance), NullLogger<LocationPushRequester>.Instance);

        await requester.RequestAsync([luis, Guid.NewGuid()], CancellationToken.None);

        var (tokens, message) = Assert.Single(sender.Sent);
        Assert.Equal(["token-luis"], tokens);
        Assert.True(message.IsDataOnly);
        Assert.Null(message.Title);
        Assert.Null(message.Body);
        Assert.Equal(new Dictionary<string, string> { ["type"] = "locationRequest" }, message.Data);
    }

    [Fact]
    public async Task PushRequester_NeverThrows()
    {
        var luis = Guid.NewGuid();
        _store.Devices.Add(Device.Register(Guid.NewGuid(), luis, DevicePlatform.Android, "token-luis", Now));
        var sender = new RecordingSender { Failure = new HttpRequestException("down") };
        var requester = new LocationPushRequester(
            new UserPush(_store, sender, NullLogger<UserPush>.Instance), NullLogger<LocationPushRequester>.Instance);

        await requester.RequestAsync([luis], CancellationToken.None);
    }

    // Helpers -----------------------------------------------------------------------------------------------------

    private RequestFreshLocationsHandler Refresh() => new(_context, _store, _store, _throttle, _requester, _time);

    private async Task<GroupResponse> ChangeMembership(ChangeMembershipRequest request) =>
        await new ChangeMembershipHandler(_context, _store, _store, new GroupResponseBuilder(_store), _store)
            .HandleAsync(request, CancellationToken.None);

    /// <summary>A group the caller created (so they are its admin), with another member, entered as the caller.</summary>
    private async Task<Group> NewGroupAsync(bool callerShares, bool otherShares = false, Guid? other = null)
    {
        var group = Group.Create("Casa", "Europe/Madrid", _caller.ObjectId, Now.AddMinutes(-5));
        var otherId = other ?? Guid.NewGuid();
        group.AddMember(otherId, Now.AddMinutes(-4));
        group.ShareLocation(_caller.ObjectId, callerShares);
        group.ShareLocation(otherId, otherShares);
        _store.Groups.Add(group);
        await new GroupAccess(_caller, _store, _context).EnterAsync(group.Id, false, CancellationToken.None);
        return group;
    }

    private static UserLocation Location(Guid userId, DateTime capturedAt) =>
        UserLocation.Create(userId, new Position(Lat, Lon, 20), capturedAt, Now);

    private static PutLocationRequest Body(DateTime capturedAt, double latitude = Lat, double accuracy = 20) =>
        new(latitude, Lon, accuracy, capturedAt.ToString("O"));

    private static PutLocationRequest Body(string capturedAt) => new(Lat, Lon, 20, capturedAt);

    private sealed class RecordingRequester : ILocationRequester
    {
        public List<IReadOnlyCollection<Guid>> Asked { get; } = [];

        public Task RequestAsync(IReadOnlyCollection<Guid> userIds, CancellationToken cancellationToken)
        {
            Asked.Add([.. userIds]);
            return Task.CompletedTask;
        }
    }

    private sealed class RecordingSender : IPushSender
    {
        public List<(IReadOnlyList<string> Tokens, PushMessage Message)> Sent { get; } = [];

        public Exception? Failure { get; init; }

        public Task<IReadOnlyDictionary<string, PushOutcome>> SendAsync(
            IReadOnlyList<string> pushTokens, PushMessage message, CancellationToken cancellationToken)
        {
            if (Failure is not null)
            {
                throw Failure;
            }

            Sent.Add((pushTokens, message));
            return Task.FromResult<IReadOnlyDictionary<string, PushOutcome>>(
                pushTokens.ToDictionary(t => t, _ => PushOutcome.Accepted));
        }
    }
}

using Peary.Application.Common;
using Peary.Application.Devices;
using Peary.Application.Groups;
using Peary.Application.Users;
using Peary.Domain.Common;
using Peary.Domain.Groups;

namespace Peary.UnitTests.Application;

public class ConflictRetryTests
{
    private static readonly DateTime Now = new(2026, 11, 25, 17, 46, 0, DateTimeKind.Utc);

    private readonly FakeStore _store = new();
    private readonly FakeCurrentUser _caller = new();
    private readonly FixedTime _time = new(Now);
    private readonly GroupContext _context = new();

    private readonly List<TimeSpan> _waits = [];

    private ConflictRetry Retry => new(_store, _context)
    {
        Wait = wait =>
        {
            _waits.Add(wait);
            return Task.CompletedTask;
        },
    };

    private Task<bool> SaveAsync() => Retry.RunAsync(async () =>
    {
        await _store.SaveChangesAsync(default);
        return true;
    });

    [Fact]
    public async Task ASaveThatLosesARace_RunsTheUseCaseAgain_FromScratch()
    {
        _store.ConflictsToThrow = 1;
        var handler = new RegisterDeviceHandler(new CurrentUserProvisioner(_caller, _store, _store, _time), _store, _store, _time);
        var runs = 0;

        await Retry.RunAsync(async () =>
        {
            runs++;
            await handler.HandleAsync(Guid.NewGuid(), new RegisterDeviceRequest("android", "token"), default);
            return true;
        });

        Assert.Equal(2, runs);
        Assert.Equal(1, _store.Discards);
        Assert.Equal(1, _store.Saves);
    }

    [Fact]
    public async Task LosingEveryTime_IsAConflictWithASpanishDetail()
    {
        _store.ConflictsToThrow = ConflictRetry.Attempts;

        var error = await Assert.ThrowsAsync<ConflictException>(() => SaveAsync());

        Assert.Equal("Los datos han cambiado mientras tanto. Vuelve a intentarlo.", error.Message);
        Assert.Equal(0, _store.Saves);
    }

    // Requests that lose at once would lose again if they all ran again at once
    [Fact]
    public async Task ItRunsUpToFiveTimes_AfterShortRandomWaits()
    {
        _store.ConflictsToThrow = 4;

        await SaveAsync();

        Assert.Equal((1, 4), (_store.Saves, _store.Discards));
        Assert.Equal(4, _waits.Count);
        Assert.All(_waits, w => Assert.InRange(w, TimeSpan.Zero, TimeSpan.FromMilliseconds(500)));
        Assert.Equal(4, _waits.Distinct().Count());
    }

    [Fact]
    public async Task OtherErrors_AreNotRetried()
    {
        var runs = 0;

        await Assert.ThrowsAsync<DomainException>(() => Retry.RunAsync<bool>(() =>
        {
            runs++;
            throw new DomainException("No.");
        }));

        Assert.Equal(1, runs);
        Assert.Empty(_waits);
    }

    [Fact]
    public async Task TheRetry_ChecksTheGroupMembershipAgain()
    {
        // Two admins demote each other at the same time. The second one loses the race and runs again: by then
        // they are no longer an admin, so they get the 403 of an admin-only endpoint instead of a stale success
        var other = Guid.NewGuid();
        var group = Group.Create("Casa", "Europe/Madrid", _caller.ObjectId, Now);
        group.AddMember(other, Now);
        group.ChangeRole(other, GroupRole.Admin);
        _store.Groups.Add(group);
        _store.ConflictsToThrow = 1;
        var access = new GroupAccess(_caller, _store, _context);

        await Assert.ThrowsAsync<ForbiddenException>(() => Retry.RunAsync(async () =>
        {
            await access.EnterAsync(group.Id, adminOnly: true, default);
            // What the winner saved in the meantime
            if (_store.ConflictsToThrow > 0)
            {
                group.ChangeRole(_caller.ObjectId, GroupRole.Member);
            }

            await _store.SaveChangesAsync(default);
            return true;
        }));
    }
}

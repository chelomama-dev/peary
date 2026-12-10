using Microsoft.Extensions.Logging;
using Peary.Application.Abstractions;
using Peary.Application.Users;
using Peary.Domain.Users;

namespace Peary.UnitTests.Application;

/// <summary>The job that deletes the Entra users of deleted accounts (ADR 0007).</summary>
public class ProcessIdentityDeletionsTests
{
    private static readonly DateTime Now = new(2026, 12, 2, 10, 0, 0, DateTimeKind.Utc);

    private readonly FakeStore _store = new();
    private readonly FakeDirectory _directory = new();
    private readonly FixedTime _time = new(Now);
    private readonly RecordingLogger<ProcessIdentityDeletionsHandler> _logger = new();

    private ProcessIdentityDeletionsHandler Handler => new(_store, _directory, _store, _time, _logger);

    [Fact]
    public async Task Deleted_KeepsRowMarked_AndDoesntCallAgain()
    {
        var pending = AddPending();

        Assert.Equal(1, await Handler.HandleAsync(CancellationToken.None));
        Assert.Equal(0, await Handler.HandleAsync(CancellationToken.None));

        // It stays so that an old token can't create the user again (ADR 0007)
        Assert.Same(pending, Assert.Single(_store.PendingIdentityDeletions));
        Assert.Equal(Now, pending.IdentityDeletedAt);
        Assert.Equal([pending.UserId], _directory.Calls);
    }

    [Fact]
    public async Task Confirmed_IsRemovedOnlyAfterTwoDays()
    {
        var pending = AddPending();
        await Handler.HandleAsync(CancellationToken.None);

        _time.UtcNow = Now + PendingIdentityDeletion.KeptAfterIdentityDeletion - TimeSpan.FromSeconds(1);
        await Handler.HandleAsync(CancellationToken.None);
        Assert.Single(_store.PendingIdentityDeletions);

        _time.UtcNow = Now + PendingIdentityDeletion.KeptAfterIdentityDeletion;
        await Handler.HandleAsync(CancellationToken.None);
        Assert.Empty(_store.PendingIdentityDeletions);
    }

    [Fact]
    public async Task NotConfigured_StillRemovesExpiredConfirmedRows()
    {
        var confirmed = AddPending(Now.AddDays(-5));
        confirmed.MarkIdentityDeleted(Now.AddDays(-3));
        var waiting = AddPending();
        _directory.Default = IdentityDeletionResult.NotConfigured;

        await Handler.HandleAsync(CancellationToken.None);

        Assert.Equal([waiting], _store.PendingIdentityDeletions);
    }

    [Fact]
    public async Task Failed_KeepsRowAndCountsAttempt()
    {
        var failing = AddPending();
        var fine = AddPending(Now.AddMinutes(1));
        _directory.Results[failing.UserId] = IdentityDeletionResult.Failed;
        _time.UtcNow = Now.AddMinutes(5);

        Assert.Equal(1, await Handler.HandleAsync(CancellationToken.None));
        Assert.Equal(0, await Handler.HandleAsync(CancellationToken.None));

        Assert.Equal((2, (DateTime?)Now.AddMinutes(5), (DateTime?)null),
            (failing.Attempts, failing.LastAttemptAt, failing.IdentityDeletedAt));
        Assert.Equal(Now.AddMinutes(5), fine.IdentityDeletedAt);
        Assert.Equal([failing.UserId, fine.UserId, failing.UserId], _directory.Calls);
        Assert.Contains(_logger.Entries, e => e.Level == LogLevel.Warning);
    }

    [Fact]
    public async Task NotConfigured_LeavesRowsUntouched()
    {
        var first = AddPending();
        var second = AddPending(Now.AddMinutes(1));
        _directory.Default = IdentityDeletionResult.NotConfigured;

        Assert.Equal(0, await Handler.HandleAsync(CancellationToken.None));

        Assert.Equal([first, second], _store.PendingIdentityDeletions);
        Assert.Equal((0, 0), (first.Attempts, second.Attempts));
        // It stops at the first one: the rest would answer the same
        Assert.Single(_directory.Calls);
    }

    [Fact]
    public async Task TakesAtMostABatch()
    {
        for (var i = 0; i < ProcessIdentityDeletionsHandler.BatchSize + 1; i++)
        {
            AddPending(Now.AddSeconds(i));
        }

        Assert.Equal(ProcessIdentityDeletionsHandler.BatchSize, await Handler.HandleAsync(CancellationToken.None));
        Assert.Single(_store.PendingIdentityDeletions, p => p.IdentityDeletedAt is null);
    }

    private PendingIdentityDeletion AddPending(DateTime? at = null)
    {
        var pending = PendingIdentityDeletion.Create(Guid.NewGuid(), at ?? Now);
        _store.PendingIdentityDeletions.Add(pending);
        return pending;
    }

    private sealed class FakeDirectory : IIdentityDirectory
    {
        public Dictionary<Guid, IdentityDeletionResult> Results { get; } = [];

        public IdentityDeletionResult Default { get; set; } = IdentityDeletionResult.Deleted;

        public List<Guid> Calls { get; } = [];

        public Task<IdentityDeletionResult> DeleteUserAsync(Guid userId, CancellationToken cancellationToken)
        {
            Calls.Add(userId);
            return Task.FromResult(Results.GetValueOrDefault(userId, Default));
        }
    }
}

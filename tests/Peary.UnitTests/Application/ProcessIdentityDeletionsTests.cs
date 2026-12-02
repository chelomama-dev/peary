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
    public async Task Deleted_RemovesRow()
    {
        var pending = AddPending();

        Assert.Equal(1, await Handler.HandleAsync(CancellationToken.None));

        Assert.Empty(_store.PendingIdentityDeletions);
        Assert.Equal([pending.UserId], _directory.Calls);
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

        Assert.Same(failing, Assert.Single(_store.PendingIdentityDeletions));
        Assert.Equal((2, (DateTime?)Now.AddMinutes(5)), (failing.Attempts, failing.LastAttemptAt));
        Assert.DoesNotContain(fine, _store.PendingIdentityDeletions);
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
        Assert.Single(_store.PendingIdentityDeletions);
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

using Peary.Application.Abstractions;

namespace Peary.Infrastructure.Identity;

/// <summary>Without <see cref="GraphOptions"/> (local development, tests): the pending deletions wait.</summary>
internal sealed class NotConfiguredIdentityDirectory : IIdentityDirectory
{
    public Task<IdentityDeletionResult> DeleteUserAsync(Guid userId, CancellationToken cancellationToken) =>
        Task.FromResult(IdentityDeletionResult.NotConfigured);
}

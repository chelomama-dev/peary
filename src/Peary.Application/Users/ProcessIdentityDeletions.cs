using Microsoft.Extensions.Logging;
using Peary.Application.Abstractions;
using Peary.Application.Common;
using Peary.Domain.Users;

namespace Peary.Application.Users;

/// <summary>
/// Deletes the Entra users of deleted accounts (ADR 0007): the oldest pending ones first, a batch per run. A row is
/// marked once the directory confirms, and removed <see cref="PendingIdentityDeletion.KeptAfterIdentityDeletion"/>
/// later; a failure stays for the next run. Run by a background job, not by a request.
/// </summary>
public sealed class ProcessIdentityDeletionsHandler(
    IAccountRepository accounts,
    IIdentityDirectory directory,
    IUnitOfWork unitOfWork,
    TimeProvider time,
    ILogger<ProcessIdentityDeletionsHandler> logger)
{
    public const int BatchSize = 50;

    /// <summary>Returns how many users were deleted from the directory.</summary>
    public async Task<int> HandleAsync(CancellationToken cancellationToken)
    {
        await accounts.RemoveIdentityDeletionsConfirmedBeforeAsync(
            time.UtcNow() - PendingIdentityDeletion.KeptAfterIdentityDeletion, cancellationToken);

        var deleted = 0;
        foreach (var pending in await accounts.ListPendingIdentityDeletionsAsync(BatchSize, cancellationToken))
        {
            var result = await directory.DeleteUserAsync(pending.UserId, cancellationToken);
            if (result == IdentityDeletionResult.NotConfigured)
            {
                // The rest would answer the same; they wait until it is configured
                break;
            }

            if (result == IdentityDeletionResult.Deleted)
            {
                pending.MarkIdentityDeleted(time.UtcNow());
                deleted++;
            }
            else
            {
                pending.RecordFailedAttempt(time.UtcNow());
                logger.LogWarning(
                    "Deleting the Entra user of a deleted account failed (attempt {Attempts}); trying again later.",
                    pending.Attempts);
            }

            // One at a time: what Entra already did must not be lost if a later one fails
            try
            {
                await unitOfWork.SaveChangesAsync(cancellationToken);
            }
            catch (SaveConflictException)
            {
                // Another instance handled the same row meanwhile: the next run starts from what is left
                unitOfWork.DiscardChanges();
                break;
            }
        }

        return deleted;
    }
}

using Peary.Application.Abstractions;
using Peary.Application.Common;
using Peary.Application.Groups;
using Peary.Domain.Users;

namespace Peary.Application.Users;

/// <summary>
/// <c>DELETE /api/me</c> (ADR 0007): deletes the caller's account. Groups where they were alone go with everything in
/// them; in groups shared with others they leave (and the member who joined first becomes admin if they were the last
/// one), and what they created stays without author. Their own data goes, and their Entra user is left for
/// the identity deletion job to delete. Answers the same when the account is already gone.
/// </summary>
/// <remarks>
/// One transaction: the domain's changes are saved first (their memberships must be gone before their row), then the
/// statements over every group run, then the pending identity deletion is saved. A save that loses a race rolls it all
/// back, and the endpoint's <c>ConflictRetryFilter</c> (<see cref="ConflictRetry"/>) runs it again.
/// </remarks>
public sealed class DeleteAccountHandler(
    ICurrentUser currentUser,
    IGroupRepository groups,
    ITaskRepository tasks,
    IEventRepository events,
    IAccountRepository accounts,
    IUnitOfWork unitOfWork,
    TimeProvider time)
{
    public Task HandleAsync(CancellationToken cancellationToken) =>
        unitOfWork.ExecuteInTransactionAsync(DeleteAsync, cancellationToken);

    private async Task DeleteAsync(CancellationToken cancellationToken)
    {
        var userId = currentUser.ObjectId;
        var now = time.UtcNow();

        foreach (var listed in await groups.ListForUserAsync(userId, cancellationToken))
        {
            var group = await groups.GetAsync(listed.Id, cancellationToken);
            if (group is null || !group.IsMember(userId))
            {
                continue;
            }

            if (group.RemoveDeletedAccount(userId))
            {
                // Its tasks, events, invitations and attachment rows go with it (cascade); the blobs, with the sweeper
                groups.Remove(group);
            }
            else
            {
                await GroupDeparture.LeaveAsync(group.Id, userId, tasks, events, now, cancellationToken);
            }
        }

        await unitOfWork.SaveChangesAsync(cancellationToken);

        await accounts.AnonymiseAuthorshipAsync(userId, cancellationToken);
        await accounts.DeletePersonalDataAsync(userId, cancellationToken);

        if (await accounts.FindPendingIdentityDeletionAsync(userId, cancellationToken) is null)
        {
            accounts.AddPendingIdentityDeletion(PendingIdentityDeletion.Create(userId, now));
        }

        await unitOfWork.SaveChangesAsync(cancellationToken);
    }
}

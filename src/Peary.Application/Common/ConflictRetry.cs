using Peary.Application.Groups;

namespace Peary.Application.Common;

/// <summary>
/// Runs a request's use case again, once, when its save loses a race with another request; then answers 409.
/// </summary>
/// <remarks>
/// <para>
/// The second run starts from scratch: nothing loaded by the first one is kept and the group membership is checked
/// again, so it sees what the winner saved. That makes the usual races harmless instead of a 500: two first
/// <c>GET /api/me</c> creating the same user, a double tap on "Invitar" or "Aceptar", two registrations of the same
/// phone. It also keeps the group's rules under concurrency: a group's row version changes with every membership or
/// role change, so two admins demoting each other, or the last two members leaving at once, can't both succeed on a
/// stale copy of the group; the second one is re-evaluated against the first one's result.
/// </para>
/// <para>Losing twice in a row is unlikely enough that asking the user to try again is fine.</para>
/// </remarks>
public sealed class ConflictRetry(IUnitOfWork unitOfWork, GroupContext groupContext)
{
    public const string Detail = "Los datos han cambiado mientras tanto. Vuelve a intentarlo.";

    public async Task<T> RunAsync<T>(Func<Task<T>> operation)
    {
        try
        {
            return await operation();
        }
        catch (SaveConflictException)
        {
            unitOfWork.DiscardChanges();
            groupContext.Clear();
        }

        try
        {
            return await operation();
        }
        catch (SaveConflictException exception)
        {
            unitOfWork.DiscardChanges();
            throw new ConflictException(Detail, exception);
        }
    }
}

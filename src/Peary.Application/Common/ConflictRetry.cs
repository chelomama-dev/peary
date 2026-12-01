using Peary.Application.Groups;

namespace Peary.Application.Common;

/// <summary>
/// Runs a request's use case again when its save loses a race with another request, up to <see cref="Attempts"/> times
/// in all; then answers 409.
/// </summary>
/// <remarks>
/// <para>
/// Each run starts from scratch: nothing loaded by the one before is kept and the group membership is checked
/// again, so it sees what the winner saved. That makes the usual races harmless instead of a 500: two first
/// <c>GET /api/me</c> creating the same user, a double tap on "Invitar" or "Aceptar", two registrations of the same
/// phone. It also keeps the group's rules under concurrency: a group's row version changes with every membership or
/// role change, so two admins demoting each other, or the last two members leaving at once, can't both succeed on a
/// stale copy of the group; the second one is re-evaluated against the first one's result.
/// </para>
/// <para>
/// Every save with a reminder changes the group's row version too (ADR 0005), so a few members saving at once is an
/// ordinary race. One of them wins each time: the rest wait a little, each its own time, so they don't meet again.
/// </para>
/// </remarks>
public sealed class ConflictRetry(IUnitOfWork unitOfWork, GroupContext groupContext)
{
    public const string Detail = "Los datos han cambiado mientras tanto. Vuelve a intentarlo.";

    public const int Attempts = 5;

    public Func<TimeSpan, Task> Wait { get; init; } = Task.Delay;

    public async Task<T> RunAsync<T>(Func<Task<T>> operation)
    {
        for (var attempt = 1; ; attempt++)
        {
            try
            {
                return await operation();
            }
            catch (SaveConflictException exception)
            {
                unitOfWork.DiscardChanges();
                if (attempt == Attempts)
                {
                    throw new ConflictException(Detail, exception);
                }
            }

            groupContext.Clear();
            // Up to 60, 120, 240 and 480 ms
            await Wait(Random.Shared.NextDouble() * TimeSpan.FromMilliseconds(30 << attempt));
        }
    }
}

using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Peary.Infrastructure.Persistence;

namespace Peary.Api.Tests.Infrastructure;

public static class DatabaseAccess
{
    /// <summary>
    /// A DbContext of its own (as a separate request would have) on the API's database, to set up or check what the
    /// API can't do by itself in a test, such as expiring an invitation.
    /// </summary>
    public static async Task<T> WithDbAsync<T>(this PearyApiFactory factory, Func<PearyDbContext, Task<T>> action)
    {
        await using var scope = factory.Services.CreateAsyncScope();
        return await action(scope.ServiceProvider.GetRequiredService<PearyDbContext>());
    }

    public static Task WithDbAsync(this PearyApiFactory factory, Func<PearyDbContext, Task> action) =>
        factory.WithDbAsync(async db =>
        {
            await action(db);
            return true;
        });

    /// <summary>
    /// Moves an invitation back in time so that it expired <paramref name="ago"/> (its 7 days included), as if
    /// it had been sent a week earlier.
    /// </summary>
    public static Task ExpireInvitationAsync(this PearyApiFactory factory, Guid invitationId, TimeSpan ago) =>
        factory.WithDbAsync(db => db.Invitations.Where(i => i.Id == invitationId).ExecuteUpdateAsync(s => s
            .SetProperty(i => i.ExpiresAt, DateTime.UtcNow - ago)
            .SetProperty(i => i.CreatedAt, DateTime.UtcNow - ago - Peary.Domain.Invitations.Invitation.Lifetime)));

    /// <summary>
    /// Polls the database until <paramref name="condition"/> holds, for work that happens in the background.
    /// </summary>
    public static async Task EventuallyAsync(
        this PearyApiFactory factory,
        Func<PearyDbContext, Task<bool>> condition,
        string because,
        TimeSpan? patience = null)
    {
        var deadline = DateTime.UtcNow + (patience ?? TimeSpan.FromSeconds(15));
        while (!await factory.WithDbAsync(condition))
        {
            Assert.True(DateTime.UtcNow < deadline, $"Timed out waiting until {because}.");
            await Task.Delay(50);
        }
    }
}

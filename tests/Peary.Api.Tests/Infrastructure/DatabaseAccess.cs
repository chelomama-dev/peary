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
}

using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Time.Testing;
using Peary.Api.Tests.Infrastructure;
using Peary.Application.Invitations;
using Peary.Infrastructure.BackgroundJobs;

namespace Peary.Api.Tests;

[Collection(ApiCollection.Name)]
public class ExpiredInvitationsPurgeTests(PearyApiFactory factory)
{
    [Fact]
    public async Task Purge_DeletesInvitationsExpiredMoreThanADayAgo_Only()
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();
        var longExpired = await ana.InviteAsync(group.GroupId, $"a-{Guid.NewGuid():N}@example.com");
        var justExpired = await ana.InviteAsync(group.GroupId, $"b-{Guid.NewGuid():N}@example.com");
        var open = await ana.InviteAsync(group.GroupId, $"c-{Guid.NewGuid():N}@example.com");
        await factory.ExpireInvitationAsync(longExpired.InvitationId, TimeSpan.FromDays(2));
        await factory.ExpireInvitationAsync(justExpired.InvitationId, TimeSpan.FromHours(12));

        await using (var scope = factory.Services.CreateAsyncScope())
        {
            await scope.ServiceProvider.GetRequiredService<PurgeExpiredInvitationsHandler>()
                .HandleAsync(DateTime.UtcNow, default);
        }

        var left = await factory.WithDbAsync(db =>
            db.Invitations.Where(i => i.GroupId == group.GroupId).Select(i => i.Id).ToListAsync());
        Assert.Equal(
            new[] { justExpired.InvitationId, open.InvitationId }.Order(), left.Order());
    }

    [Fact]
    public async Task Purger_RunsAtStartup_AndThenEveryDay()
    {
        var ana = factory.CreateUser();
        var group = await ana.CreateGroupAsync();
        var first = await ana.InviteAsync(group.GroupId, $"a-{Guid.NewGuid():N}@example.com");
        var second = await ana.InviteAsync(group.GroupId, $"b-{Guid.NewGuid():N}@example.com");
        await factory.ExpireInvitationAsync(first.InvitationId, TimeSpan.FromDays(2));
        await factory.ExpireInvitationAsync(second.InvitationId, TimeSpan.FromHours(12));
        var time = new FakeTimeProvider(DateTimeOffset.UtcNow);
        using var purger = new ExpiredInvitationsPurger(
            factory.Services.GetRequiredService<IServiceScopeFactory>(), time,
            NullLogger<ExpiredInvitationsPurger>.Instance);

        await purger.StartAsync(default);
        try
        {
            await factory.EventuallyAsync(
                async db => !await db.Invitations.AnyAsync(i => i.Id == first.InvitationId),
                "the first run deletes the invitation expired two days ago");
            Assert.True(await factory.WithDbAsync(db => db.Invitations.AnyAsync(i => i.Id == second.InvitationId)));

            time.Advance(ExpiredInvitationsPurger.Interval);

            await factory.EventuallyAsync(
                async db => !await db.Invitations.AnyAsync(i => i.Id == second.InvitationId),
                "the next day's run deletes the one that had expired only 12 hours before");
        }
        finally
        {
            await purger.StopAsync(default);
        }
    }
}

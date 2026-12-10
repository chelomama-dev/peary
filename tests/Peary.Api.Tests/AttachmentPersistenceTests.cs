using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Peary.Api.Tests.Infrastructure;
using Peary.Application.Attachments;
using Peary.Application.Common;
using Peary.Domain.Errands;
using Peary.Infrastructure.Persistence;

namespace Peary.Api.Tests;

/// <summary>The attachment rows on the real database: what the endpoints rely on and can't show by themselves.</summary>
[Collection(ApiCollection.Name)]
public sealed class AttachmentPersistenceTests(PearyApiFactory factory)
{
    // Every group-scoped query filters by group (ADR 0002), whatever the endpoints checked before it
    [Fact]
    public async Task AnotherGroupsQueries_FindNothing_EvenWithTheRightErrandAndAttachmentIds()
    {
        var ana = factory.CreateUser("Ana");
        var home = await ana.CreateGroupAsync("Casa");
        var flat = await ana.CreateGroupAsync("Piso");
        var task = await ana.CreateErrandAsync(home, new { title = "Recibos" });
        var attachment = NewAttachment(home.GroupId, task.ErrandId, ana.Id);
        await factory.WithDbAsync(async db =>
        {
            db.ErrandAttachments.Add(attachment);
            await db.SaveChangesAsync();
        });
        await using var scope = factory.Services.CreateAsyncScope();
        var attachments = scope.ServiceProvider.GetRequiredService<IAttachmentRepository>();

        Assert.Empty(await attachments.ListForErrandAsync(flat.GroupId, task.ErrandId, default));
        Assert.Null(await attachments.FindAsync(flat.GroupId, task.ErrandId, attachment.Id, default));
        Assert.Equal(0, await attachments.CountForErrandAsync(flat.GroupId, task.ErrandId, default));
        Assert.Empty(await attachments.CountByErrandIdsAsync(flat.GroupId, [task.ErrandId], default));

        // And its own group does find it
        Assert.Single(await attachments.ListForErrandAsync(home.GroupId, task.ErrandId, default));
        Assert.NotNull(await attachments.FindAsync(home.GroupId, task.ErrandId, attachment.Id, default));
        Assert.Equal(1, (await attachments.CountByErrandIdsAsync(home.GroupId, [task.ErrandId], default))[task.ErrandId]);
    }

    // What makes the limit of 10 hold: two requests that counted before either saved can't both add theirs
    [Fact]
    public async Task TwoAttachmentsAddedToAnErrandAtOnce_TheSecondSaveConflicts()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync("Casa");
        var task = await ana.CreateErrandAsync(group, new { title = "Recibos" });
        await using var first = new Request(factory);
        await using var second = new Request(factory);
        await first.Db.Errands.SingleAsync(t => t.Id == task.ErrandId);
        await second.Db.Errands.SingleAsync(t => t.Id == task.ErrandId);

        first.Db.ErrandAttachments.Add(NewAttachment(group.GroupId, task.ErrandId, ana.Id));
        second.Db.ErrandAttachments.Add(NewAttachment(group.GroupId, task.ErrandId, ana.Id));
        await first.SaveAsync();

        await Assert.ThrowsAsync<SaveConflictException>(second.SaveAsync);
        Assert.Equal(task.UpdatedAt, (await ana.GetErrandAsync(group, task.ErrandId)).UpdatedAt);
    }

    [Fact]
    public async Task AddingToAnErrandThatWasJustDeleted_Conflicts()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync("Casa");
        var task = await ana.CreateErrandAsync(group, new { title = "Recibos" });
        await using var request = new Request(factory);
        await request.Db.Errands.SingleAsync(t => t.Id == task.ErrandId);
        await factory.WithDbAsync(db => db.Errands.Where(t => t.Id == task.ErrandId).ExecuteDeleteAsync());

        request.Db.ErrandAttachments.Add(NewAttachment(group.GroupId, task.ErrandId, ana.Id));

        await Assert.ThrowsAsync<SaveConflictException>(request.SaveAsync);
    }

    // Any other broken reference is a bug: running the request again wouldn't help, and would hide it behind a 409
    [Fact]
    public async Task AnotherBrokenReference_IsNotTakenForARace()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync("Casa");
        var task = await ana.CreateErrandAsync(group, new { title = "Recibos" });
        await using var request = new Request(factory);
        await request.Db.Errands.SingleAsync(t => t.Id == task.ErrandId);

        request.Db.ErrandAttachments.Add(NewAttachment(group.GroupId, task.ErrandId, uploadedById: Guid.NewGuid()));

        await Assert.ThrowsAsync<DbUpdateException>(request.SaveAsync);
    }

    private static ErrandAttachment NewAttachment(Guid groupId, Guid errandId, Guid uploadedById) =>
        ErrandAttachment.Create(
            Guid.NewGuid(), groupId, errandId, "a.pdf", "application/pdf", 1, uploadedById, DateTime.UtcNow);

    /// <summary>What one request sees and saves: its own scope and DbContext.</summary>
    private sealed class Request(PearyApiFactory factory) : IAsyncDisposable
    {
        private readonly AsyncServiceScope _scope = factory.Services.CreateAsyncScope();

        public PearyDbContext Db => _scope.ServiceProvider.GetRequiredService<PearyDbContext>();

        public Task SaveAsync() => _scope.ServiceProvider.GetRequiredService<IUnitOfWork>().SaveChangesAsync(default);

        public ValueTask DisposeAsync() => _scope.DisposeAsync();
    }
}

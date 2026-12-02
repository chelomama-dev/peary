using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Peary.Api.Tests.Infrastructure;
using Peary.Application.Attachments;
using Peary.Application.Common;
using Peary.Domain.Tasks;
using Peary.Infrastructure.Persistence;

namespace Peary.Api.Tests;

/// <summary>The attachment rows on the real database: what the endpoints rely on and can't show by themselves.</summary>
[Collection(ApiCollection.Name)]
public sealed class AttachmentPersistenceTests(PearyApiFactory factory)
{
    // Every group-scoped query filters by group (ADR 0002), whatever the endpoints checked before it
    [Fact]
    public async Task AnotherGroupsQueries_FindNothing_EvenWithTheRightTaskAndAttachmentIds()
    {
        var ana = factory.CreateUser("Ana");
        var home = await ana.CreateGroupAsync("Casa");
        var flat = await ana.CreateGroupAsync("Piso");
        var task = await ana.CreateTaskAsync(home, new { title = "Recibos" });
        var attachment = NewAttachment(home.GroupId, task.TaskId, ana.Id);
        await factory.WithDbAsync(async db =>
        {
            db.TaskAttachments.Add(attachment);
            await db.SaveChangesAsync();
        });
        await using var scope = factory.Services.CreateAsyncScope();
        var attachments = scope.ServiceProvider.GetRequiredService<IAttachmentRepository>();

        Assert.Empty(await attachments.ListForTaskAsync(flat.GroupId, task.TaskId, default));
        Assert.Null(await attachments.FindAsync(flat.GroupId, task.TaskId, attachment.Id, default));
        Assert.Equal(0, await attachments.CountForTaskAsync(flat.GroupId, task.TaskId, default));
        Assert.Empty(await attachments.CountByTaskIdsAsync(flat.GroupId, [task.TaskId], default));

        // And its own group does find it
        Assert.Single(await attachments.ListForTaskAsync(home.GroupId, task.TaskId, default));
        Assert.NotNull(await attachments.FindAsync(home.GroupId, task.TaskId, attachment.Id, default));
        Assert.Equal(1, (await attachments.CountByTaskIdsAsync(home.GroupId, [task.TaskId], default))[task.TaskId]);
    }

    // What makes the limit of 10 hold: two requests that counted before either saved can't both add theirs
    [Fact]
    public async Task TwoAttachmentsAddedToATaskAtOnce_TheSecondSaveConflicts()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync("Casa");
        var task = await ana.CreateTaskAsync(group, new { title = "Recibos" });
        await using var first = new Request(factory);
        await using var second = new Request(factory);
        await first.Db.Tasks.SingleAsync(t => t.Id == task.TaskId);
        await second.Db.Tasks.SingleAsync(t => t.Id == task.TaskId);

        first.Db.TaskAttachments.Add(NewAttachment(group.GroupId, task.TaskId, ana.Id));
        second.Db.TaskAttachments.Add(NewAttachment(group.GroupId, task.TaskId, ana.Id));
        await first.SaveAsync();

        await Assert.ThrowsAsync<SaveConflictException>(second.SaveAsync);
        Assert.Equal(task.UpdatedAt, (await ana.GetTaskAsync(group, task.TaskId)).UpdatedAt);
    }

    [Fact]
    public async Task AddingToATaskThatWasJustDeleted_Conflicts()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync("Casa");
        var task = await ana.CreateTaskAsync(group, new { title = "Recibos" });
        await using var request = new Request(factory);
        await request.Db.Tasks.SingleAsync(t => t.Id == task.TaskId);
        await factory.WithDbAsync(db => db.Tasks.Where(t => t.Id == task.TaskId).ExecuteDeleteAsync());

        request.Db.TaskAttachments.Add(NewAttachment(group.GroupId, task.TaskId, ana.Id));

        await Assert.ThrowsAsync<SaveConflictException>(request.SaveAsync);
    }

    // Any other broken reference is a bug: running the request again wouldn't help, and would hide it behind a 409
    [Fact]
    public async Task AnotherBrokenReference_IsNotTakenForARace()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync("Casa");
        var task = await ana.CreateTaskAsync(group, new { title = "Recibos" });
        await using var request = new Request(factory);
        await request.Db.Tasks.SingleAsync(t => t.Id == task.TaskId);

        request.Db.TaskAttachments.Add(NewAttachment(group.GroupId, task.TaskId, uploadedById: Guid.NewGuid()));

        await Assert.ThrowsAsync<DbUpdateException>(request.SaveAsync);
    }

    private static TaskAttachment NewAttachment(Guid groupId, Guid taskId, Guid uploadedById) =>
        TaskAttachment.Create(
            Guid.NewGuid(), groupId, taskId, "a.pdf", "application/pdf", 1, uploadedById, DateTime.UtcNow);

    /// <summary>What one request sees and saves: its own scope and DbContext.</summary>
    private sealed class Request(PearyApiFactory factory) : IAsyncDisposable
    {
        private readonly AsyncServiceScope _scope = factory.Services.CreateAsyncScope();

        public PearyDbContext Db => _scope.ServiceProvider.GetRequiredService<PearyDbContext>();

        public Task SaveAsync() => _scope.ServiceProvider.GetRequiredService<IUnitOfWork>().SaveChangesAsync(default);

        public ValueTask DisposeAsync() => _scope.DisposeAsync();
    }
}

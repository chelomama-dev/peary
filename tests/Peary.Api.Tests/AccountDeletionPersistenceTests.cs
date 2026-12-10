using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Peary.Api.Tests.Infrastructure;
using Peary.Application.Common;
using Peary.Domain.Devices;
using Peary.Domain.Events;
using Peary.Domain.Shifts;
using Peary.Domain.Tasks;
using Peary.Domain.Users;

namespace Peary.Api.Tests;

/// <summary>The bulk statements of an account deletion (ADR 0007) on the real database.</summary>
[Collection(ApiCollection.Name)]
public sealed class AccountDeletionPersistenceTests(PearyApiFactory factory)
{
    [Fact]
    public async Task AnonymiseAuthorship_NullsEveryAuthorColumn()
    {
        var ana = factory.CreateUser("Ana");
        var luis = factory.CreateUser("Luis");
        var group = await ana.CreateGroupAsync("Casa");
        await luis.JoinAsync(ana, group.GroupId);
        var anasTask = await ana.CreateTaskAsync(group, new { title = "Recibos" });
        await ana.CompleteTaskAsync(group, anasTask.TaskId);
        var luisTask = await luis.CreateTaskAsync(group, new { title = "Compra" });
        await luis.CompleteTaskAsync(group, luisTask.TaskId);
        var invitation = await ana.InviteAsync(group.GroupId, "eva@example.com");
        var anasEvent = NewEvent(group.GroupId, ana.Id);
        var luisEvent = NewEvent(group.GroupId, luis.Id);
        var anasFile = NewAttachment(group.GroupId, anasTask.TaskId, ana.Id);
        var luisFile = NewAttachment(group.GroupId, luisTask.TaskId, luis.Id);
        await factory.WithDbAsync(async db =>
        {
            db.Events.AddRange(anasEvent, luisEvent);
            db.TaskAttachments.AddRange(anasFile, luisFile);
            await db.SaveChangesAsync();
        });

        await WithAccountsAsync(accounts => accounts.AnonymiseAuthorshipAsync(ana.Id, default));

        await factory.WithDbAsync(async db =>
        {
            var task = await db.Tasks.AsNoTracking().SingleAsync(t => t.Id == anasTask.TaskId);
            Assert.Equal((null, null), (task.CreatedById, task.CompletedById));
            Assert.Null((await db.Events.AsNoTracking().SingleAsync(e => e.Id == anasEvent.Id)).CreatedById);
            Assert.Null((await db.TaskAttachments.AsNoTracking().SingleAsync(a => a.Id == anasFile.Id)).UploadedById);
            Assert.Null((await db.Invitations.AsNoTracking().SingleAsync(i => i.Id == invitation.InvitationId)).InvitedById);

            // Nobody else's
            var other = await db.Tasks.AsNoTracking().SingleAsync(t => t.Id == luisTask.TaskId);
            Assert.Equal((luis.Id, luis.Id), (other.CreatedById, other.CompletedById));
            Assert.Equal(luis.Id, (await db.Events.AsNoTracking().SingleAsync(e => e.Id == luisEvent.Id)).CreatedById);
            Assert.Equal(luis.Id, (await db.TaskAttachments.AsNoTracking().SingleAsync(a => a.Id == luisFile.Id)).UploadedById);
        });
    }

    [Fact]
    public async Task DeletePersonalData_RemovesShiftsTypesDevicesAndUser_LeavesOthersUntouched()
    {
        var ana = factory.CreateUser("Ana");
        var luis = factory.CreateUser("Luis");
        await ana.GetMeAsync();
        await luis.GetMeAsync();
        var anasDevice = Guid.NewGuid();
        var luisDevice = Guid.NewGuid();
        await factory.WithDbAsync(async db =>
        {
            foreach (var (userId, device) in new[] { (ana.Id, anasDevice), (luis.Id, luisDevice) })
            {
                var type = ShiftType.Create(userId, new ShiftTypeDetails("Mañana", "M", "#F4A261", null, null), 0, DateTime.UtcNow);
                db.ShiftTypes.Add(type);
                db.Shifts.Add(Shift.Paint(userId, new DateOnly(2026, 12, 3), type.Id));
                db.Devices.Add(Device.Register(device, userId, DevicePlatform.Android, $"token-{device:N}", DateTime.UtcNow));
            }

            await db.SaveChangesAsync();
        });

        await WithAccountsAsync(accounts => accounts.DeletePersonalDataAsync(ana.Id, default));

        await factory.WithDbAsync(async db =>
        {
            Assert.False(await db.Users.AnyAsync(u => u.Id == ana.Id));
            Assert.False(await db.ShiftTypes.AnyAsync(t => t.UserId == ana.Id));
            Assert.False(await db.Shifts.AnyAsync(s => s.UserId == ana.Id));
            Assert.False(await db.Devices.AnyAsync(d => d.UserId == ana.Id));

            Assert.True(await db.Users.AnyAsync(u => u.Id == luis.Id));
            Assert.Equal(1, await db.ShiftTypes.CountAsync(t => t.UserId == luis.Id));
            Assert.Equal(1, await db.Shifts.CountAsync(s => s.UserId == luis.Id));
            Assert.True(await db.Devices.AnyAsync(d => d.InstallationId == luisDevice));
        });
    }

    [Fact]
    public async Task ExecuteInTransaction_Throws_RollsBackBulkUpdatesAndSaves()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync("Casa");
        var task = await ana.CreateTaskAsync(group, new { title = "Recibos" });

        await using (var scope = factory.Services.CreateAsyncScope())
        {
            var accounts = scope.ServiceProvider.GetRequiredService<IAccountRepository>();
            var unitOfWork = scope.ServiceProvider.GetRequiredService<IUnitOfWork>();

            await Assert.ThrowsAsync<InvalidOperationException>(() => unitOfWork.ExecuteInTransactionAsync(
                async ct =>
                {
                    await accounts.AnonymiseAuthorshipAsync(ana.Id, ct);
                    accounts.AddPendingIdentityDeletion(PendingIdentityDeletion.Create(ana.Id, DateTime.UtcNow));
                    await unitOfWork.SaveChangesAsync(ct);
                    throw new InvalidOperationException("Something failed halfway.");
                },
                default));
        }

        await factory.WithDbAsync(async db =>
        {
            Assert.Equal(ana.Id, (await db.Tasks.AsNoTracking().SingleAsync(t => t.Id == task.TaskId)).CreatedById);
            Assert.False(await db.PendingIdentityDeletions.AnyAsync(p => p.UserId == ana.Id));
        });
    }

    [Fact]
    public async Task PendingIdentityDeletions_ListsOnlyUnconfirmedOldestFirst_AndRemovesExpiredConfirmed()
    {
        var (first, second, confirmed, expired) = (Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid());
        var start = DateTime.UtcNow.AddYears(-10);
        await WithAccountsAsync(async (accounts, unitOfWork) =>
        {
            accounts.AddPendingIdentityDeletion(PendingIdentityDeletion.Create(second, start.AddMinutes(1)));
            accounts.AddPendingIdentityDeletion(PendingIdentityDeletion.Create(first, start));
            var kept = PendingIdentityDeletion.Create(confirmed, start.AddMinutes(-2));
            kept.MarkIdentityDeleted(start.AddDays(1));
            accounts.AddPendingIdentityDeletion(kept);
            var old = PendingIdentityDeletion.Create(expired, start.AddMinutes(-3));
            old.MarkIdentityDeleted(start);
            accounts.AddPendingIdentityDeletion(old);
            await unitOfWork.SaveChangesAsync(default);
        });

        await WithAccountsAsync(async (accounts, unitOfWork) =>
        {
            var pending = await accounts.ListPendingIdentityDeletionsAsync(10, default);
            Assert.Equal([first, second], pending.Where(p => p.RequestedAt < start.AddDays(1)).Select(p => p.UserId));
            Assert.DoesNotContain(pending, p => p.UserId == confirmed || p.UserId == expired);
            Assert.True(await accounts.IsDeletedAccountAsync(confirmed, default));
            Assert.False(await accounts.IsDeletedAccountAsync(Guid.NewGuid(), default));

            pending.Single(p => p.UserId == first).RecordFailedAttempt(DateTime.UtcNow);
            pending.Single(p => p.UserId == second).MarkIdentityDeleted(start.AddDays(1));
            await unitOfWork.SaveChangesAsync(default);
            await accounts.RemoveIdentityDeletionsConfirmedBeforeAsync(start.AddHours(1), default);
        });

        await factory.WithDbAsync(async db =>
        {
            Assert.Equal(1, (await db.PendingIdentityDeletions.SingleAsync(p => p.UserId == first)).Attempts);
            Assert.NotNull((await db.PendingIdentityDeletions.SingleAsync(p => p.UserId == second)).IdentityDeletedAt);
            Assert.True(await db.PendingIdentityDeletions.AnyAsync(p => p.UserId == confirmed));
            Assert.False(await db.PendingIdentityDeletions.AnyAsync(p => p.UserId == expired));
            Guid[] mine = [first, second, confirmed];
            await db.PendingIdentityDeletions.Where(p => mine.Contains(p.UserId)).ExecuteDeleteAsync();
        });
    }

    private Task WithAccountsAsync(Func<IAccountRepository, Task> action) =>
        WithAccountsAsync((accounts, _) => action(accounts));

    private async Task WithAccountsAsync(Func<IAccountRepository, IUnitOfWork, Task> action)
    {
        await using var scope = factory.Services.CreateAsyncScope();
        await action(
            scope.ServiceProvider.GetRequiredService<IAccountRepository>(),
            scope.ServiceProvider.GetRequiredService<IUnitOfWork>());
    }

    private static CalendarEvent NewEvent(Guid groupId, Guid createdById) =>
        CalendarEvent.Create(
            groupId,
            new CalendarEventDetails("Tutoría", null, null, new DateOnly(2026, 12, 3), null, new DateOnly(2026, 12, 3), null, [], null),
            createdById,
            DateTime.UtcNow);

    private static TaskAttachment NewAttachment(Guid groupId, Guid taskId, Guid uploadedById) =>
        TaskAttachment.Create(
            Guid.NewGuid(), groupId, taskId, "a.pdf", "application/pdf", 1, uploadedById, DateTime.UtcNow);
}

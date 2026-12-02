using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Storage.ValueConversion;
using Peary.Application.Common;
using Peary.Domain.Devices;
using Peary.Domain.Events;
using Peary.Domain.Groups;
using Peary.Domain.Invitations;
using Peary.Domain.Shifts;
using Peary.Domain.Tasks;
using Peary.Domain.Users;
using Peary.Infrastructure.Persistence.Configurations;

namespace Peary.Infrastructure.Persistence;

public sealed class PearyDbContext(DbContextOptions<PearyDbContext> options) : DbContext(options), IUnitOfWork
{
    public DbSet<User> Users => Set<User>();

    public DbSet<Group> Groups => Set<Group>();

    public DbSet<GroupMember> GroupMembers => Set<GroupMember>();

    public DbSet<Invitation> Invitations => Set<Invitation>();

    public DbSet<Device> Devices => Set<Device>();

    public DbSet<TaskItem> Tasks => Set<TaskItem>();

    public DbSet<TaskAttachment> TaskAttachments => Set<TaskAttachment>();

    public DbSet<ShiftType> ShiftTypes => Set<ShiftType>();

    public DbSet<Shift> Shifts => Set<Shift>();

    public DbSet<CalendarEvent> Events => Set<CalendarEvent>();

    public DbSet<EventParticipant> EventParticipants => Set<EventParticipant>();

    public DbSet<PendingIdentityDeletion> PendingIdentityDeletions => Set<PendingIdentityDeletion>();

    async Task IUnitOfWork.SaveChangesAsync(CancellationToken cancellationToken)
    {
        try
        {
            await SaveChangesAsync(cancellationToken);
        }
        catch (DbUpdateConcurrencyException exception)
        {
            throw new SaveConflictException("A row changed or disappeared since it was read.", exception);
        }
        catch (DbUpdateException exception) when (IsDuplicateKey(exception))
        {
            throw new SaveConflictException("Another request inserted the same key first.", exception);
        }
        catch (DbUpdateException exception) when (IsAttachmentToAMissingTask(exception))
        {
            throw new SaveConflictException("The task was deleted since it was read.", exception);
        }
    }

    void IUnitOfWork.DiscardChanges() => ChangeTracker.Clear();

    // The retrying execution strategy (Aspire turns it on) refuses a transaction it doesn't run itself, since it
    // couldn't replay it: it runs the whole work again, from an empty change tracker, after a transient failure
    async Task IUnitOfWork.ExecuteInTransactionAsync(
        Func<CancellationToken, Task> work, CancellationToken cancellationToken)
    {
        var attempt = 0;
        await Database.CreateExecutionStrategy().ExecuteAsync(async () =>
        {
            if (attempt++ > 0)
            {
                ChangeTracker.Clear();
            }

            await using var transaction = await Database.BeginTransactionAsync(cancellationToken);
            await work(cancellationToken);
            await transaction.CommitAsync(cancellationToken);
        });
    }

    public override int SaveChanges(bool acceptAllChangesOnSuccess)
    {
        RenewVersions();
        TouchGroups();
        return base.SaveChanges(acceptAllChangesOnSuccess);
    }

    public override Task<int> SaveChangesAsync(
        bool acceptAllChangesOnSuccess, CancellationToken cancellationToken = default)
    {
        RenewVersions();
        TouchGroups();
        return base.SaveChangesAsync(acceptAllChangesOnSuccess, cancellationToken);
    }

    private void RenewVersions()
    {
        var tasksWithNewAttachments = ChangeTracker.Entries<TaskAttachment>()
            .Where(e => e.State == EntityState.Added)
            .Select(e => e.Entity.TaskId)
            .ToHashSet();

        foreach (var entry in ChangeTracker.Entries())
        {
            if (entry.Entity is TaskItem task
                && entry.State == EntityState.Unchanged
                && tasksWithNewAttachments.Contains(task.Id))
            {
                // Serialize concurrent attachment uploads against the 10-per-task limit without changing UpdatedAt.
                entry.Property(RowVersion.PropertyName).CurrentValue = Guid.NewGuid();
                entry.Property(RowVersion.PropertyName).IsModified = true;
                continue;
            }

            if (entry.Entity is TaskItem or CalendarEvent
                && entry.State is EntityState.Added or EntityState.Modified)
            {
                entry.Property(RowVersion.PropertyName).CurrentValue = Guid.NewGuid();
            }
        }
    }

    /// <summary>
    /// A group's rules (it always has an admin; a group with nobody left is deleted) depend on all its members, so a
    /// membership or role change must fail if any other one happened since the group was read. Saving the group row
    /// too makes SQL Server change its row version, and EF checks the version it read in the same statement.
    /// </summary>
    /// <remarks>
    /// Assigning a task to someone depends on them being a member, so it counts as well: it can't save after they
    /// left, and their leaving (which unassigns their tasks) can't save after a task was assigned to them. Adding
    /// someone to an event's participants counts the same way. So does setting the instant of a reminder, which depends
    /// on the group's time zone. Only groups the request loaded with tracking are saved this way, which is what the
    /// handlers that assign, add participants or set reminders do.
    /// </remarks>
    private void TouchGroups()
    {
        var changedGroupIds = ChangeTracker.Entries<GroupMember>()
            .Where(e => e.State is EntityState.Added or EntityState.Modified or EntityState.Deleted)
            .Select(e => e.Entity.GroupId)
            .Concat(ChangeTracker.Entries<TaskItem>()
                .Where(e => e.Entity.AssigneeId is not null
                    && (e.State == EntityState.Added
                        || (e.State == EntityState.Modified && e.Property(t => t.AssigneeId).IsModified)))
                .Select(e => e.Entity.GroupId))
            .Concat(ChangeTracker.Entries<EventParticipant>()
                .Where(e => e.State == EntityState.Added)
                .Select(e => e.Entity.GroupId))
            .Concat(ChangeTracker.Entries<TaskItem>()
                .Where(e => e.Entity.ReminderAt is not null
                    && (e.State == EntityState.Added
                        || (e.State == EntityState.Modified && e.Property(t => t.ReminderAt).IsModified)))
                .Select(e => e.Entity.GroupId))
            .Concat(ChangeTracker.Entries<CalendarEvent>()
                .Where(e => e.Entity.ReminderAt is not null
                    && (e.State == EntityState.Added
                        || (e.State == EntityState.Modified && e.Property(c => c.ReminderAt).IsModified)))
                .Select(e => e.Entity.GroupId))
            .ToHashSet();
        if (changedGroupIds.Count == 0)
        {
            return;
        }

        foreach (var group in ChangeTracker.Entries<Group>())
        {
            if (group.State == EntityState.Unchanged && changedGroupIds.Contains(group.Entity.Id))
            {
                group.State = EntityState.Modified;
            }
        }
    }

    // 2627: violation of a primary key or unique constraint; 2601: duplicate key in a unique index
    private static bool IsDuplicateKey(DbUpdateException exception) =>
        exception.InnerException is SqlException { Number: 2601 or 2627 };

    // 547: a constraint violation. Only the attachment's task, which another request can delete while a file uploads;
    // any other broken reference is a bug, and running the request again wouldn't mend it
    private static bool IsAttachmentToAMissingTask(DbUpdateException exception) =>
        exception.InnerException is SqlException { Number: 547 } error
        && error.Message.Contains(TaskAttachmentConfiguration.TaskForeignKey, StringComparison.Ordinal);

    protected override void OnModelCreating(ModelBuilder modelBuilder) =>
        modelBuilder.ApplyConfigurationsFromAssembly(typeof(PearyDbContext).Assembly);

    protected override void ConfigureConventions(ModelConfigurationBuilder configurationBuilder)
    {
        // Every timestamp is UTC. SQL Server's datetime2 has no kind, so mark what comes back as UTC: otherwise it
        // would be serialized without the "Z" and read as local time by the app
        configurationBuilder.Properties<DateTime>().HaveConversion<UtcDateTimeConverter>();
    }

    private sealed class UtcDateTimeConverter() : ValueConverter<DateTime, DateTime>(
        value => ToUtc(value),
        value => DateTime.SpecifyKind(value, DateTimeKind.Utc))
    {
        // An Unspecified time could be either: guessing (ToUniversalTime assumes local) would store a wrong instant
        // without a trace, so it's a bug to fix where the value was made
        private static DateTime ToUtc(DateTime value) => value.Kind switch
        {
            DateTimeKind.Utc => value,
            DateTimeKind.Local => value.ToUniversalTime(),
            _ => throw new InvalidOperationException(
                $"Refusing to store {value:O} with DateTimeKind.Unspecified: every timestamp must be UTC."),
        };
    }
}

using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Peary.Domain.Groups;
using Peary.Domain.Tasks;
using Peary.Domain.Users;

namespace Peary.Infrastructure.Persistence.Configurations;

internal sealed class TaskConfiguration : IEntityTypeConfiguration<TaskItem>
{
    public void Configure(EntityTypeBuilder<TaskItem> builder)
    {
        builder.ToTable("Tasks");
        builder.HasKey(t => t.Id);
        builder.Property(t => t.Id).ValueGeneratedNever();
        builder.Property(t => t.Title).HasMaxLength(TaskItem.TitleMaxLength);
        builder.Property(t => t.Notes).HasMaxLength(TaskItem.NotesMaxLength);
        // date and time(0): wall-clock values in the group's time zone, to the minute
        builder.Property(t => t.DueTime).HasPrecision(0);
        builder.Property(t => t.Recurrence).HasConversion<string>().HasMaxLength(16).IsUnicode(false);
        builder.Property(t => t.Status).HasConversion<string>().HasMaxLength(16).IsUnicode(false);
        builder.Ignore(t => t.IsDone);
        builder.Ignore(t => t.Details);

        // Two members completing the same task at once must not both create its next one: the second save fails
        // and runs again (ConflictRetry), then answers 409 because it's already done
        builder.HasVersion();

        // The lists (docs/api.md, "List tasks"): a group's open tasks by date and time, its done tasks by completion
        builder.HasIndex(t => new { t.GroupId, t.Status, t.DueDate, t.DueTime, t.CreatedAt });
        builder.HasIndex(t => new { t.GroupId, t.Status, t.CompletedAt });
        // The calendar: every task of a group due in a range of dates, open or done (status=all)
        builder.HasIndex(t => new { t.GroupId, t.DueDate });
        // "assignee=me" and unassigning someone who leaves
        builder.HasIndex(t => new { t.GroupId, t.AssigneeId });

        // The repair of the reminders (ADR 0005), over every group: the ones still to come, and the rows from before
        // reminders were sent, which have no instant
        builder.HasIndex(t => new { t.ReminderAt, t.Id }).HasFilter("[ReminderAt] IS NOT NULL");
        builder.HasIndex(t => t.Id, "IX_Tasks_UncomputedReminder")
            .HasFilter("[ReminderMinutesBefore] IS NOT NULL AND [ReminderAt] IS NULL AND [Status] = 'Open'");

        // Deleting a group deletes its tasks
        builder.HasOne<Group>().WithMany().HasForeignKey(t => t.GroupId).OnDelete(DeleteBehavior.Cascade);
        // User rows are never deleted: erasing a user (GDPR) anonymizes the row in place (name and email set to
        // null, memberships and devices deleted, their tasks unassigned) and keeps it, so createdBy and completedBy
        // keep their userId. Restrict guards that: deleting a user row that tasks point to fails. (SQL Server wouldn't
        // allow three cascading paths from Users to Tasks anyway.)
        builder.HasOne<User>().WithMany().HasForeignKey(t => t.AssigneeId).OnDelete(DeleteBehavior.Restrict);
        builder.HasOne<User>().WithMany().HasForeignKey(t => t.CompletedById).OnDelete(DeleteBehavior.Restrict);
        builder.HasOne<User>().WithMany().HasForeignKey(t => t.CreatedById).OnDelete(DeleteBehavior.Restrict);
    }
}

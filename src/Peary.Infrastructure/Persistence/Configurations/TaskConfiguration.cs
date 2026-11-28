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
        builder.Property<byte[]>("Version").IsRowVersion().IsRequired();

        // The lists (docs/api.md, "List tasks"): a group's open tasks by date and time, its done tasks by completion
        builder.HasIndex(t => new { t.GroupId, t.Status, t.DueDate, t.DueTime, t.CreatedAt });
        builder.HasIndex(t => new { t.GroupId, t.Status, t.CompletedAt });
        // "assignee=me" and unassigning someone who leaves
        builder.HasIndex(t => new { t.GroupId, t.AssigneeId });

        // Deleting a group deletes its tasks
        builder.HasOne<Group>().WithMany().HasForeignKey(t => t.GroupId).OnDelete(DeleteBehavior.Cascade);
        // Users aren't deleted yet. Three cascading paths from Users to Tasks aren't allowed by SQL Server, so erasing
        // a user (GDPR) will have to clear these in code first
        builder.HasOne<User>().WithMany().HasForeignKey(t => t.AssigneeId).OnDelete(DeleteBehavior.Restrict);
        builder.HasOne<User>().WithMany().HasForeignKey(t => t.CompletedById).OnDelete(DeleteBehavior.Restrict);
        builder.HasOne<User>().WithMany().HasForeignKey(t => t.CreatedById).OnDelete(DeleteBehavior.Restrict);
    }
}

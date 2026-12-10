using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Peary.Domain.Tasks;
using Peary.Domain.Users;

namespace Peary.Infrastructure.Persistence.Configurations;

internal sealed class TaskAttachmentConfiguration : IEntityTypeConfiguration<TaskAttachment>
{
    /// <summary>Named so that breaking it can be told apart from any other reference (PearyDbContext).</summary>
    public const string TaskForeignKey = "FK_TaskAttachments_Tasks_TaskId";

    public void Configure(EntityTypeBuilder<TaskAttachment> builder)
    {
        builder.ToTable("TaskAttachments");

        builder.HasKey(a => a.Id);

        builder.Property(a => a.GroupId).IsRequired();
        builder.Property(a => a.TaskId).IsRequired();
        builder.Property(a => a.FileName).HasMaxLength(TaskAttachment.MaxFileNameLength).IsRequired();
        builder.Property(a => a.ContentType).HasMaxLength(100).IsRequired();
        builder.Property(a => a.SizeBytes).IsRequired();
        builder.Property(a => a.UploadedAt).IsRequired();

        // Deleting a task (or its group, which cascades to tasks) deletes its attachment rows; the sweeper removes the blobs.
        builder.HasOne<TaskItem>()
            .WithMany()
            .HasForeignKey(a => a.TaskId)
            .HasConstraintName(TaskForeignKey)
            .OnDelete(DeleteBehavior.Cascade);

        // Nulled before an account's user row is deleted (see TaskConfiguration)
        builder.HasOne<User>()
            .WithMany()
            .HasForeignKey(a => a.UploadedById)
            .OnDelete(DeleteBehavior.Restrict);

        builder.HasIndex(a => new { a.GroupId, a.TaskId, a.UploadedAt, a.Id });
    }
}

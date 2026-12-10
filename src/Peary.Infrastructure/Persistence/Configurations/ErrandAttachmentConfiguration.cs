using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Peary.Domain.Errands;
using Peary.Domain.Users;

namespace Peary.Infrastructure.Persistence.Configurations;

internal sealed class ErrandAttachmentConfiguration : IEntityTypeConfiguration<ErrandAttachment>
{
    /// <summary>Named so that breaking it can be told apart from any other reference (PearyDbContext).</summary>
    public const string ErrandForeignKey = "FK_ErrandAttachments_Errands_ErrandId";

    public void Configure(EntityTypeBuilder<ErrandAttachment> builder)
    {
        builder.ToTable("ErrandAttachments");

        builder.HasKey(a => a.Id);

        builder.Property(a => a.GroupId).IsRequired();
        builder.Property(a => a.ErrandId).IsRequired();
        builder.Property(a => a.FileName).HasMaxLength(ErrandAttachment.MaxFileNameLength).IsRequired();
        builder.Property(a => a.ContentType).HasMaxLength(100).IsRequired();
        builder.Property(a => a.SizeBytes).IsRequired();
        builder.Property(a => a.UploadedAt).IsRequired();

        // Deleting an errand (or its group, which cascades to errands) deletes its attachment rows; the sweeper removes
        // the blobs.
        builder.HasOne<Errand>()
            .WithMany()
            .HasForeignKey(a => a.ErrandId)
            .HasConstraintName(ErrandForeignKey)
            .OnDelete(DeleteBehavior.Cascade);

        // Nulled before an account's user row is deleted (see ErrandConfiguration)
        builder.HasOne<User>()
            .WithMany()
            .HasForeignKey(a => a.UploadedById)
            .OnDelete(DeleteBehavior.Restrict);

        builder.HasIndex(a => new { a.GroupId, a.ErrandId, a.UploadedAt, a.Id });
    }
}

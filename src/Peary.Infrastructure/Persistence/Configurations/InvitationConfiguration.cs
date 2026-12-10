using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Peary.Domain.Groups;
using Peary.Domain.Invitations;
using Peary.Domain.Users;

namespace Peary.Infrastructure.Persistence.Configurations;

internal sealed class InvitationConfiguration : IEntityTypeConfiguration<Invitation>
{
    public void Configure(EntityTypeBuilder<Invitation> builder)
    {
        builder.ToTable("Invitations");
        builder.HasKey(i => i.Id);
        builder.Property(i => i.Id).ValueGeneratedNever();
        builder.Property(i => i.Email).HasMaxLength(User.EmailMaxLength);

        // One invitation per address and group (ADR 0002). Answered and cancelled invitations are deleted, so
        // every row is open (or expired) and the index needs no filter
        builder.HasIndex(i => new { i.GroupId, i.Email }).IsUnique();
        // "Invitations sent to me", on every GET /api/me
        builder.HasIndex(i => i.Email);

        builder.HasOne<Group>().WithMany().HasForeignKey(i => i.GroupId).OnDelete(DeleteBehavior.Cascade);
        // Deleting an account nulls it explicitly (see ErrandConfiguration); SetNull is a second guard: the invitations
        // they sent stay in their groups
        builder.HasOne<User>().WithMany().HasForeignKey(i => i.InvitedById).OnDelete(DeleteBehavior.SetNull);
    }
}

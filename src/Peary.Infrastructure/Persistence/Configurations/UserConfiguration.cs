using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Peary.Domain.Users;

namespace Peary.Infrastructure.Persistence.Configurations;

internal sealed class UserConfiguration : IEntityTypeConfiguration<User>
{
    public void Configure(EntityTypeBuilder<User> builder)
    {
        builder.ToTable("Users");
        builder.HasKey(u => u.Id);
        // The oid from Entra, never generated here
        builder.Property(u => u.Id).ValueGeneratedNever();
        builder.Property(u => u.Name).HasMaxLength(User.NameMaxLength);
        builder.Property(u => u.Email).HasMaxLength(User.EmailMaxLength);
    }
}

internal sealed class PendingIdentityDeletionConfiguration : IEntityTypeConfiguration<PendingIdentityDeletion>
{
    public void Configure(EntityTypeBuilder<PendingIdentityDeletion> builder)
    {
        builder.ToTable("PendingIdentityDeletions");
        // The deleted user's oid. No foreign key: the user row is already gone (ADR 0007)
        builder.HasKey(p => p.UserId);
        builder.Property(p => p.UserId).ValueGeneratedNever();
    }
}

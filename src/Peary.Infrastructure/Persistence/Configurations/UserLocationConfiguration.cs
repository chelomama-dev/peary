using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Peary.Domain.Locations;
using Peary.Domain.Users;

namespace Peary.Infrastructure.Persistence.Configurations;

internal sealed class UserLocationConfiguration : IEntityTypeConfiguration<UserLocation>
{
    public void Configure(EntityTypeBuilder<UserLocation> builder)
    {
        builder.ToTable("UserLocations");
        // One per user, overwritten (ADR 0011): the user is the key
        builder.HasKey(l => l.UserId);

        // Two sends at once can't put an older fix over a newer one: the update checks the capture it read, and the
        // loser runs again (ConflictRetry) and compares with the winner's
        builder.Property(l => l.CapturedAt).IsConcurrencyToken();

        // The daily sweep of positions older than a day
        builder.HasIndex(l => l.CapturedAt);

        // The position belongs to the user: deleting the account deletes it (ADR 0007)
        builder.HasOne<User>().WithMany().HasForeignKey(l => l.UserId).OnDelete(DeleteBehavior.Cascade);
    }
}

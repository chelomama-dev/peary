using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Peary.Domain.Shifts;
using Peary.Domain.Users;

namespace Peary.Infrastructure.Persistence.Configurations;

internal sealed class ShiftTypeConfiguration : IEntityTypeConfiguration<ShiftType>
{
    public void Configure(EntityTypeBuilder<ShiftType> builder)
    {
        builder.ToTable("ShiftTypes");
        builder.HasKey(t => t.Id);
        builder.Property(t => t.Id).ValueGeneratedNever();
        builder.Property(t => t.Name).HasMaxLength(ShiftType.NameMaxLength);
        builder.Property(t => t.Code).HasMaxLength(ShiftType.CodeMaxLength);
        builder.Property(t => t.Color).HasMaxLength(ShiftType.ColorLength).IsUnicode(false).IsFixedLength();
        // time(0): local wall time (ADR 0004), to the minute
        builder.Property(t => t.StartTime).HasPrecision(0);
        builder.Property(t => t.EndTime).HasPrecision(0);
        builder.Ignore(t => t.Details);

        // Unique among the user's types, ignoring case: the database's collation is case-insensitive, so two requests
        // creating "Noche" and "noche" at once can't both save
        builder.HasIndex(t => new { t.UserId, t.Name }).IsUnique();
        // What a shift points to: the type and its owner, so a shift can only have a type of the same user
        builder.HasAlternateKey(t => new { t.UserId, t.Id });

        // Shift types belong to the user (ADR 0004). User rows are anonymized, not deleted (see TaskConfiguration);
        // if one ever were, their types and shifts would go with it
        builder.HasOne<User>().WithMany().HasForeignKey(t => t.UserId).OnDelete(DeleteBehavior.Cascade);
    }
}

internal sealed class ShiftConfiguration : IEntityTypeConfiguration<Shift>
{
    public void Configure(EntityTypeBuilder<Shift> builder)
    {
        builder.ToTable("Shifts");
        // A day has at most one shift (ADR 0004); the key is also the index of "my shifts in a range"
        builder.HasKey(s => new { s.UserId, s.Date });

        // Deleting a type deletes its shifts. The key includes the owner, so a shift can't point to another user's type
        builder.HasOne<ShiftType>()
            .WithMany()
            .HasForeignKey(s => new { s.UserId, s.ShiftTypeId })
            .HasPrincipalKey(t => new { t.UserId, t.Id })
            .OnDelete(DeleteBehavior.Cascade);
    }
}

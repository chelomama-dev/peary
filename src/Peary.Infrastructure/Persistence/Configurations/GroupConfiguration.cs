using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Peary.Domain.Groups;
using Peary.Domain.Users;

namespace Peary.Infrastructure.Persistence.Configurations;

internal sealed class GroupConfiguration : IEntityTypeConfiguration<Group>
{
    public const string VersionProperty = "Version";

    public void Configure(EntityTypeBuilder<Group> builder)
    {
        builder.ToTable("Groups");
        builder.HasKey(g => g.Id);
        builder.Property(g => g.Id).ValueGeneratedNever();
        builder.Property(g => g.Name).HasMaxLength(Group.NameMaxLength);
        builder.Property(g => g.TimeZone).HasMaxLength(GroupTimeZone.MaxLength).IsUnicode(false);

        // Optimistic concurrency for the whole group, memberships included (see PearyDbContext)
        builder.Property<byte[]>(VersionProperty).IsRowVersion().IsRequired();

        // Deleting a group deletes its memberships (and everything else group-scoped, see each configuration)
        builder.HasMany(g => g.Members)
            .WithOne()
            .HasForeignKey(m => m.GroupId)
            .OnDelete(DeleteBehavior.Cascade);
        builder.Navigation(g => g.Members).HasField("_members").AutoInclude();
    }
}

internal sealed class GroupMemberConfiguration : IEntityTypeConfiguration<GroupMember>
{
    public void Configure(EntityTypeBuilder<GroupMember> builder)
    {
        builder.ToTable("GroupMembers");
        builder.HasKey(m => new { m.GroupId, m.UserId });
        builder.Property(m => m.Role).HasConversion<string>().HasMaxLength(16).IsUnicode(false);
        builder.Ignore(m => m.IsAdmin);

        // "Which groups am I in", on every GET /api/me
        builder.HasIndex(m => m.UserId);
        builder.HasOne<User>().WithMany().HasForeignKey(m => m.UserId).OnDelete(DeleteBehavior.Restrict);
    }
}

using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Peary.Domain.Devices;
using Peary.Domain.Users;

namespace Peary.Infrastructure.Persistence.Configurations;

internal sealed class DeviceConfiguration : IEntityTypeConfiguration<Device>
{
    public void Configure(EntityTypeBuilder<Device> builder)
    {
        builder.ToTable("Devices");
        builder.HasKey(d => d.InstallationId);
        builder.Property(d => d.InstallationId).ValueGeneratedNever();
        builder.Property(d => d.Platform).HasConversion<string>().HasMaxLength(16).IsUnicode(false);
        builder.Property(d => d.PushToken).HasMaxLength(Device.PushTokenMaxLength).IsUnicode(false);

        builder.HasIndex(d => d.UserId);
        builder.HasOne<User>().WithMany().HasForeignKey(d => d.UserId).OnDelete(DeleteBehavior.Cascade);
    }
}

using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Storage.ValueConversion;
using Peary.Application.Common;
using Peary.Domain.Devices;
using Peary.Domain.Groups;
using Peary.Domain.Invitations;
using Peary.Domain.Users;

namespace Peary.Infrastructure.Persistence;

public sealed class PearyDbContext(DbContextOptions<PearyDbContext> options) : DbContext(options), IUnitOfWork
{
    public DbSet<User> Users => Set<User>();

    public DbSet<Group> Groups => Set<Group>();

    public DbSet<GroupMember> GroupMembers => Set<GroupMember>();

    public DbSet<Invitation> Invitations => Set<Invitation>();

    public DbSet<Device> Devices => Set<Device>();

    Task IUnitOfWork.SaveChangesAsync(CancellationToken cancellationToken) => SaveChangesAsync(cancellationToken);

    protected override void OnModelCreating(ModelBuilder modelBuilder) =>
        modelBuilder.ApplyConfigurationsFromAssembly(typeof(PearyDbContext).Assembly);

    protected override void ConfigureConventions(ModelConfigurationBuilder configurationBuilder)
    {
        // Every timestamp is UTC. SQL Server's datetime2 has no kind, so mark what comes back as UTC: otherwise it
        // would be serialized without the "Z" and read as local time by the app
        configurationBuilder.Properties<DateTime>().HaveConversion<UtcDateTimeConverter>();
    }

    private sealed class UtcDateTimeConverter() : ValueConverter<DateTime, DateTime>(
        value => ToUtc(value),
        value => DateTime.SpecifyKind(value, DateTimeKind.Utc))
    {
        // An Unspecified time could be either: guessing (ToUniversalTime assumes local) would store a wrong instant
        // without a trace, so it's a bug to fix where the value was made
        private static DateTime ToUtc(DateTime value) => value.Kind switch
        {
            DateTimeKind.Utc => value,
            DateTimeKind.Local => value.ToUniversalTime(),
            _ => throw new InvalidOperationException(
                $"Refusing to store {value:O} with DateTimeKind.Unspecified: every timestamp must be UTC."),
        };
    }
}

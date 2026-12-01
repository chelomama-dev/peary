using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;

namespace Peary.Infrastructure.Persistence.Configurations;

/// <summary>
/// A concurrency token that changes with every save of the row, but not with the marks of its reminder (ADR 0005).
/// </summary>
/// <remarks>
/// A SQL Server <c>rowversion</c> changes with any UPDATE, so marking a reminder as scheduled or sent would make the
/// request of someone who read the row before lose its save. <see cref="PearyDbContext"/> gives it a new value.
/// </remarks>
internal static class RowVersion
{
    public const string PropertyName = "Version";

    public static void HasVersion<T>(this EntityTypeBuilder<T> builder)
        where T : class =>
        builder.Property<Guid>(PropertyName).IsConcurrencyToken().ValueGeneratedNever();
}

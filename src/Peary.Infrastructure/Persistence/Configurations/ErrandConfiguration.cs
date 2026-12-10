using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Peary.Domain.Errands;
using Peary.Domain.Groups;
using Peary.Domain.Users;

namespace Peary.Infrastructure.Persistence.Configurations;

internal sealed class ErrandConfiguration : IEntityTypeConfiguration<Errand>
{
    public void Configure(EntityTypeBuilder<Errand> builder)
    {
        builder.ToTable("Errands");
        builder.HasKey(e => e.Id);
        builder.Property(e => e.Id).ValueGeneratedNever();
        builder.Property(e => e.Title).HasMaxLength(Errand.TitleMaxLength);
        builder.Property(e => e.Notes).HasMaxLength(Errand.NotesMaxLength);
        builder.Property(e => e.Location).HasMaxLength(Errand.LocationMaxLength);
        // date and time(0): wall-clock values in the group's time zone, to the minute
        builder.Property(e => e.StartTime).HasPrecision(0);
        builder.Property(e => e.EndTime).HasPrecision(0);
        builder.Property(e => e.Category).HasConversion<string>().HasMaxLength(16).IsUnicode(false);
        builder.Property(e => e.Recurrence).HasConversion<string>().HasMaxLength(16).IsUnicode(false);
        builder.Property(e => e.Reminder).HasConversion<string>().HasMaxLength(16).IsUnicode(false);
        builder.Property(e => e.Status).HasConversion<string>().HasMaxLength(16).IsUnicode(false);
        builder.Ignore(e => e.IsDone);
        builder.Ignore(e => e.Details);

        // Two members completing the same errand at once must not both create its next one: the second save fails
        // and runs again (ConflictRetry), then answers 409 because it's already done. And its date, times and
        // reminder give one instant: two members changing one each must not save a mix
        builder.HasVersion();

        // The lists (docs/api.md, "List errands"): a group's open errands by date and time, its done errands by
        // completion
        builder.HasIndex(e => new { e.GroupId, e.Status, e.Date, e.StartTime, e.CreatedAt });
        builder.HasIndex(e => new { e.GroupId, e.Status, e.CompletedAt });
        // The calendar: every errand of a group in a range of dates, open or done (status=all)
        builder.HasIndex(e => new { e.GroupId, e.Date });
        // "assignee=me" and making the errands of someone who leaves for everyone
        builder.HasIndex(e => new { e.GroupId, e.AssigneeId });

        // The repair of the reminders (ADR 0005), over every group: the ones still to come, and the rows converted
        // from tasks and appointments (ADR 0010), which have no instant
        builder.HasIndex(e => new { e.ReminderAt, e.Id }).HasFilter("[ReminderAt] IS NOT NULL");
        builder.HasIndex(e => e.Id, "IX_Errands_UncomputedReminder")
            .HasFilter("[Reminder] <> 'None' AND [ReminderAt] IS NULL AND [Status] = 'Open'");

        // Deleting a group deletes its errands
        builder.HasOne<Group>().WithMany().HasForeignKey(e => e.GroupId).OnDelete(DeleteBehavior.Cascade);
        // Deleting an account (ADR 0007) nulls these first (IAccountRepository.AnonymiseAuthorshipAsync), then
        // deletes the user row. Restrict guards that: deleting a user row that errands still point to fails. (SQL
        // Server wouldn't allow SET NULL or cascades on three paths from Users to Errands anyway.)
        builder.HasOne<User>().WithMany().HasForeignKey(e => e.AssigneeId).OnDelete(DeleteBehavior.Restrict);
        builder.HasOne<User>().WithMany().HasForeignKey(e => e.CompletedById).OnDelete(DeleteBehavior.Restrict);
        builder.HasOne<User>().WithMany().HasForeignKey(e => e.CreatedById).OnDelete(DeleteBehavior.Restrict);
    }
}

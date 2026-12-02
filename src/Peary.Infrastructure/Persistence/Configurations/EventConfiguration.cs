using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Peary.Domain.Events;
using Peary.Domain.Groups;
using Peary.Domain.Users;

namespace Peary.Infrastructure.Persistence.Configurations;

internal sealed class EventConfiguration : IEntityTypeConfiguration<CalendarEvent>
{
    public void Configure(EntityTypeBuilder<CalendarEvent> builder)
    {
        builder.ToTable("Events");
        builder.HasKey(e => e.Id);
        builder.Property(e => e.Id).ValueGeneratedNever();
        builder.Property(e => e.Title).HasMaxLength(CalendarEvent.TitleMaxLength);
        builder.Property(e => e.Notes).HasMaxLength(CalendarEvent.NotesMaxLength);
        builder.Property(e => e.Location).HasMaxLength(CalendarEvent.LocationMaxLength);
        // date and time(0): wall-clock values in the group's time zone, to the minute
        builder.Property(e => e.StartTime).HasPrecision(0);
        builder.Property(e => e.EndTime).HasPrecision(0);
        builder.Ignore(e => e.Details);

        // Its date, time and reminder give one instant: two members changing one each must not save a mix
        builder.HasVersion();

        // The list: a group's events that overlap a range of dates
        builder.HasIndex(e => new { e.GroupId, e.StartDate, e.EndDate });

        // The repair of the reminders (see TaskConfiguration)
        builder.HasIndex(e => new { e.ReminderAt, e.Id }).HasFilter("[ReminderAt] IS NOT NULL");
        builder.HasIndex(e => e.Id, "IX_Events_UncomputedReminder")
            .HasFilter("[ReminderMinutesBefore] IS NOT NULL AND [ReminderAt] IS NULL");

        builder.HasMany(e => e.Participants)
            .WithOne()
            .HasForeignKey(p => p.EventId)
            .OnDelete(DeleteBehavior.Cascade);
        builder.Navigation(e => e.Participants).HasField("_participants").AutoInclude();

        // Deleting a group deletes its events (and their participants)
        builder.HasOne<Group>().WithMany().HasForeignKey(e => e.GroupId).OnDelete(DeleteBehavior.Cascade);
        // Nulled before an account's user row is deleted (see TaskConfiguration)
        builder.HasOne<User>().WithMany().HasForeignKey(e => e.CreatedById).OnDelete(DeleteBehavior.Restrict);
    }
}

internal sealed class EventParticipantConfiguration : IEntityTypeConfiguration<EventParticipant>
{
    public void Configure(EntityTypeBuilder<EventParticipant> builder)
    {
        builder.ToTable("EventParticipants");
        builder.HasKey(p => new { p.EventId, p.UserId });

        // Taking someone out of the group's events when they leave
        builder.HasIndex(p => new { p.GroupId, p.UserId });
        builder.HasOne<User>().WithMany().HasForeignKey(p => p.UserId).OnDelete(DeleteBehavior.Restrict);
    }
}

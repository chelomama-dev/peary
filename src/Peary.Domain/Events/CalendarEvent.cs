using Peary.Domain.Calendar;
using Peary.Domain.Reminders;

namespace Peary.Domain.Events;

/// <summary>What an event says: everything a member can set when creating or changing it.</summary>
/// <param name="StartTime">In the group's time zone. Null with <paramref name="EndTime"/>: the event lasts the whole
/// day, or days.</param>
/// <param name="ParticipantIds">Members of the group (checked by the caller, who has the group), each once. Empty: it's
/// for the whole group.</param>
/// <param name="ReminderMinutesBefore">Only with a start time.</param>
public sealed record CalendarEventDetails(
    string Title,
    string? Notes,
    string? Location,
    DateOnly StartDate,
    TimeOnly? StartTime,
    DateOnly EndDate,
    TimeOnly? EndTime,
    IReadOnlyList<Guid> ParticipantIds,
    int? ReminderMinutesBefore);

/// <summary>
/// An appointment of a group (the tenant, ADR 0002): "Tutoría de Pablo, el jueves de 17:00 a 17:45". Unlike a task,
/// it isn't completed: it just happens. Dates and times of day are wall-clock values in the group's time zone;
/// timestamps are UTC.
/// </summary>
/// <remarks>Named CalendarEvent so it doesn't read as a C# <c>event</c>.</remarks>
public sealed class CalendarEvent
{
    public const int TitleMaxLength = 200;
    public const int NotesMaxLength = 2000;
    public const int LocationMaxLength = 200;
    public const int MaxParticipants = 20;
    public const int ReminderMaxMinutes = 7 * 24 * 60;

    private readonly List<EventParticipant> _participants = [];

    private CalendarEvent(Guid id, Guid groupId, Guid? createdById, DateTime createdAt)
    {
        Id = id;
        GroupId = groupId;
        CreatedById = createdById;
        CreatedAt = createdAt;
        UpdatedAt = createdAt;
        Title = string.Empty;
    }

    public Guid Id { get; private set; }

    public Guid GroupId { get; private set; }

    public string Title { get; private set; }

    public string? Notes { get; private set; }

    public string? Location { get; private set; }

    public DateOnly StartDate { get; private set; }

    public TimeOnly? StartTime { get; private set; }

    public DateOnly EndDate { get; private set; }

    public TimeOnly? EndTime { get; private set; }

    public IReadOnlyList<EventParticipant> Participants => _participants;

    public int? ReminderMinutesBefore { get; private set; }

    /// <summary>
    /// When the reminder rings (ADR 0005). Null without a reminder. Rows from before reminders were sent get it from
    /// the repair.
    /// </summary>
    public DateTime? ReminderAt { get; private set; }

    /// <summary>
    /// The last <see cref="ReminderAt"/> that has a message in the queue. Like <see cref="ReminderSentFor"/>, it's a
    /// mark set straight in the database, not by a change of the event.
    /// </summary>
    public DateTime? ReminderScheduledFor { get; private set; }

    /// <summary>The last <see cref="ReminderAt"/> whose push was sent.</summary>
    public DateTime? ReminderSentFor { get; private set; }

    /// <summary>Null once the creator's account was deleted (ADR 0007).</summary>
    public Guid? CreatedById { get; private set; }

    public DateTime CreatedAt { get; private set; }

    public DateTime UpdatedAt { get; private set; }

    public CalendarEventDetails Details => new(
        Title,
        Notes,
        Location,
        StartDate,
        StartTime,
        EndDate,
        EndTime,
        [.. _participants.Select(p => p.UserId)],
        ReminderMinutesBefore);

    /// <param name="timeZone">The group's. Only needed with a reminder.</param>
    /// <exception cref="ArgumentException">The details break a rule of <see cref="CalendarEventDetails"/>.</exception>
    /// <exception cref="ArgumentNullException">There is a reminder and no time zone.</exception>
    public static CalendarEvent Create(
        Guid groupId, CalendarEventDetails details, Guid createdById, DateTime now, string? timeZone = null)
    {
        var calendarEvent = new CalendarEvent(Guid.CreateVersion7(), groupId, createdById, now);
        calendarEvent.Apply(details, timeZone);
        return calendarEvent;
    }

    /// <param name="timeZone">The group's. Only needed with a reminder.</param>
    /// <exception cref="ArgumentException">The details break a rule of <see cref="CalendarEventDetails"/>.</exception>
    /// <exception cref="ArgumentNullException">There is a reminder and no time zone.</exception>
    public void Change(CalendarEventDetails details, DateTime now, string? timeZone = null)
    {
        Apply(details, timeZone);
        UpdatedAt = now;
    }

    /// <summary>The group's time zone changed. Nobody edited the event, so <see cref="UpdatedAt"/> stays.</summary>
    public void RecomputeReminder(string timeZone) =>
        ReminderAt = ReminderInstant.OfOptional(StartDate, StartTime, ReminderMinutesBefore, timeZone);

    /// <summary>The participant left the group: they are no longer on it. Returns whether they were.</summary>
    public bool RemoveParticipant(Guid userId, DateTime now)
    {
        if (_participants.RemoveAll(p => p.UserId == userId) == 0)
        {
            return false;
        }

        UpdatedAt = now;
        return true;
    }

    /// <summary>Whether it overlaps the days <paramref name="from"/> to <paramref name="to"/>, both included.</summary>
    public bool Overlaps(DateOnly from, DateOnly to) => StartDate <= to && EndDate >= from;

    private void Apply(CalendarEventDetails details, string? timeZone)
    {
        var title = details.Title?.Trim();
        if (string.IsNullOrEmpty(title) || title.Length > TitleMaxLength)
        {
            throw new ArgumentException($"An event's title has 1 to {TitleMaxLength} characters.", nameof(details));
        }

        var notes = string.IsNullOrWhiteSpace(details.Notes) ? null : details.Notes.Trim();
        if (notes?.Length > NotesMaxLength)
        {
            throw new ArgumentException($"An event's notes have up to {NotesMaxLength} characters.", nameof(details));
        }

        var location = string.IsNullOrWhiteSpace(details.Location) ? null : details.Location.Trim();
        if (location?.Length > LocationMaxLength)
        {
            throw new ArgumentException(
                $"An event's location has up to {LocationMaxLength} characters.", nameof(details));
        }

        if (!CalendarDates.IsWritable(details.StartDate))
        {
            throw new ArgumentException("An event starts between 2000 and 2100.", nameof(details));
        }

        if (!CalendarDates.IsValidRange(details.StartDate, details.EndDate))
        {
            throw new ArgumentException(
                $"An event ends on its start date or up to {CalendarDates.MaxDaysApart} days later.", nameof(details));
        }

        if (details.StartTime is null != details.EndTime is null)
        {
            throw new ArgumentException("An event has both a start and an end time, or neither.", nameof(details));
        }

        if (details.StartTime is { } startTime
            && details.EndDate == details.StartDate
            && details.EndTime <= startTime)
        {
            throw new ArgumentException("An event ends after it starts.", nameof(details));
        }

        if (details.ParticipantIds is null
            || details.ParticipantIds.Count > MaxParticipants
            || details.ParticipantIds.Contains(Guid.Empty)
            || details.ParticipantIds.Distinct().Count() != details.ParticipantIds.Count)
        {
            throw new ArgumentException(
                $"An event has up to {MaxParticipants} participants, each once.", nameof(details));
        }

        if (details.ReminderMinutesBefore is { } reminder
            && (reminder is < 0 or > ReminderMaxMinutes || details.StartTime is null))
        {
            throw new ArgumentException(
                $"A reminder is 0 to {ReminderMaxMinutes} minutes before a start time.", nameof(details));
        }

        var reminderAt = ReminderInstant.OfOptional(
            details.StartDate, details.StartTime, details.ReminderMinutesBefore, timeZone);

        Title = title;
        Notes = notes;
        Location = location;
        StartDate = details.StartDate;
        StartTime = details.StartTime;
        EndDate = details.EndDate;
        EndTime = details.EndTime;
        ReminderMinutesBefore = details.ReminderMinutesBefore;
        ReminderAt = reminderAt;

        // Only the differences, so participants who stay keep their rows
        _participants.RemoveAll(p => !details.ParticipantIds.Contains(p.UserId));
        foreach (var userId in details.ParticipantIds)
        {
            if (!_participants.Exists(p => p.UserId == userId))
            {
                _participants.Add(new EventParticipant(Id, GroupId, userId));
            }
        }
    }
}

/// <summary>A member of the group who takes part in an event.</summary>
public sealed class EventParticipant
{
    internal EventParticipant(Guid eventId, Guid groupId, Guid userId)
    {
        EventId = eventId;
        GroupId = groupId;
        UserId = userId;
    }

    public Guid EventId { get; private set; }

    /// <summary>The event's group, so the participants of a group can be found (and its version checked) without the
    /// event.</summary>
    public Guid GroupId { get; private set; }

    public Guid UserId { get; private set; }
}

using Peary.Domain.Common;

namespace Peary.Domain.Errands;

/// <summary>What an errand says: everything a member can set when creating or changing it.</summary>
/// <param name="AssigneeId">Null: it's for everyone in the group. Must be a member of the group (checked by the caller,
/// who has the group).</param>
/// <param name="Date">The day it is for, in the group's time zone.</param>
/// <param name="StartTime">In the group's time zone. Null: the whole day.</param>
/// <param name="EndTime">Only with a start time, and later than it on the same day.</param>
/// <param name="Reminder">A whole-day errand only takes <see cref="ErrandReminder.None"/> or
/// <see cref="ErrandReminder.DayBefore"/>.</param>
public sealed record ErrandDetails(
    string Title,
    ErrandCategory Category,
    string? Notes,
    Guid? AssigneeId,
    DateOnly Date,
    TimeOnly? StartTime,
    TimeOnly? EndTime,
    string? Location,
    ErrandRecurrence Recurrence,
    ErrandReminder Reminder);

/// <summary>What an errand is about (ADR 0010). The app shows each with its emoji and name.</summary>
public enum ErrandCategory
{
    Shopping,
    Health,
    Vehicle,
    Home,
    Paperwork,
    Event,
    Pickup,
    Other,
}

public enum ErrandStatus
{
    Open,
    Done,
}

/// <summary>
/// Something someone in a group (the tenant, ADR 0002) has to do or attend on a day (ADR 0010): "Dentista de Pablo, el
/// viernes a las 17:30". Dates and times of day are wall-clock values in the group's time zone; timestamps are UTC.
/// </summary>
public sealed class Errand
{
    public const int TitleMaxLength = 200;
    public const int NotesMaxLength = 2000;
    public const int LocationMaxLength = 200;

    /// <summary>
    /// The earliest date a member can set. Anything outside <see cref="MinDate"/>..<see cref="MaxDate"/> is a typo,
    /// and the bounds keep the dates a series computes far from the ends of <see cref="DateOnly"/>.
    /// </summary>
    public static readonly DateOnly MinDate = new(2000, 1, 1);

    /// <summary>The latest date a member can set (see <see cref="MinDate"/>).</summary>
    public static readonly DateOnly MaxDate = new(2100, 12, 31);

    private Errand(Guid id, Guid groupId, Guid? createdById, DateTime createdAt)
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

    public ErrandCategory Category { get; private set; }

    public string? Notes { get; private set; }

    public Guid? AssigneeId { get; private set; }

    public DateOnly Date { get; private set; }

    public TimeOnly? StartTime { get; private set; }

    public TimeOnly? EndTime { get; private set; }

    public string? Location { get; private set; }

    public ErrandRecurrence Recurrence { get; private set; }

    /// <summary>
    /// The day of the month a series started on, kept from one errand to the next so a monthly errand on the 31st
    /// comes back to the 31st after a shorter month (and a yearly one on 29 February, to the 29th in leap years).
    /// </summary>
    public int DayOfMonth { get; private set; }

    public ErrandReminder Reminder { get; private set; }

    /// <summary>
    /// When the reminder rings (ADR 0005). Null without a reminder, and while it's done. Rows converted from tasks and
    /// appointments get it from the repair.
    /// </summary>
    public DateTime? ReminderAt { get; private set; }

    /// <summary>
    /// The last <see cref="ReminderAt"/> that has a message in the queue. Like <see cref="ReminderSentFor"/>, it's a
    /// mark set straight in the database, not by a change of the errand.
    /// </summary>
    public DateTime? ReminderScheduledFor { get; private set; }

    /// <summary>The last <see cref="ReminderAt"/> whose push was sent.</summary>
    public DateTime? ReminderSentFor { get; private set; }

    public ErrandStatus Status { get; private set; }

    public DateTime? CompletedAt { get; private set; }

    public Guid? CompletedById { get; private set; }

    /// <summary>
    /// The errand the first completion of a repeating errand created, so completing it again after reopening it doesn't
    /// create a second one. Cleared when the series changes (its date or recurrence): the next completion then
    /// creates a fresh next errand, or none if it doesn't repeat anymore.
    /// </summary>
    public Guid? NextErrandId { get; private set; }

    /// <summary>Null once the creator's account was deleted (ADR 0007).</summary>
    public Guid? CreatedById { get; private set; }

    public DateTime CreatedAt { get; private set; }

    public DateTime UpdatedAt { get; private set; }

    public bool IsDone => Status == ErrandStatus.Done;

    /// <summary>Whether completing it now creates the next errand of its series (see <see cref="Complete"/>).</summary>
    public bool CompletionCreatesNext => !IsDone && Recurrence != ErrandRecurrence.None && NextErrandId is null;

    /// <param name="timeZone">The group's. Only needed with a reminder.</param>
    /// <exception cref="ArgumentException">The details break a rule of <see cref="ErrandDetails"/>.</exception>
    /// <exception cref="ArgumentNullException">There is a reminder and no time zone.</exception>
    public static Errand Create(
        Guid groupId, ErrandDetails details, Guid createdById, DateTime now, string? timeZone = null)
    {
        var errand = new Errand(Guid.CreateVersion7(), groupId, createdById, now);
        errand.Apply(details, timeZone);
        errand.DayOfMonth = errand.Date.Day;
        return errand;
    }

    /// <param name="timeZone">The group's. Only needed with a reminder.</param>
    /// <exception cref="DomainException">The errand is done: it must be reopened first.</exception>
    /// <exception cref="ArgumentException">The details break a rule of <see cref="ErrandDetails"/>.</exception>
    /// <exception cref="ArgumentNullException">There is a reminder and no time zone.</exception>
    public void Change(ErrandDetails details, DateTime now, string? timeZone = null)
    {
        EnsureOpen();

        var dateBefore = Date;
        var recurrenceBefore = Recurrence;
        Apply(details, timeZone);
        if (Date != dateBefore || Recurrence != recurrenceBefore)
        {
            // A new date or a new recurrence starts the series again from its day; otherwise it keeps the day the
            // series started on (a monthly series on the 31st comes back to the 31st after February)
            DayOfMonth = Date.Day;
        }

        if (Date != dateBefore || Recurrence != recurrenceBefore)
        {
            // Reopened and changed: the next errand the first completion created belongs to the old series
            NextErrandId = null;
        }

        UpdatedAt = now;
    }

    /// <exception cref="DomainException">The errand is done: it must be reopened before changing it.</exception>
    public void EnsureOpen()
    {
        if (IsDone)
        {
            throw new DomainException("No se puede cambiar un recado hecho. Vuelve a abrirlo antes.");
        }
    }

    public ErrandDetails Details => new(
        Title, Category, Notes, AssigneeId, Date, StartTime, EndTime, Location, Recurrence, Reminder);

    /// <summary>
    /// Marks it done by <paramref name="userId"/>. If it repeats and this is its first completion, returns the next
    /// errand of the series: the same details, open, with the next date.
    /// </summary>
    /// <param name="today">
    /// Today in the group's time zone, so the next errand isn't already overdue. Needed only when
    /// <see cref="CompletionCreatesNext"/>.
    /// </param>
    /// <param name="timeZone">The group's. Only needed when <see cref="CompletionCreatesNext"/> and it has a reminder.
    /// </param>
    /// <exception cref="DomainException">It is already done.</exception>
    /// <exception cref="ArgumentNullException">It creates the next errand and <paramref name="today"/> is null, or
    /// <paramref name="timeZone"/> with a reminder.</exception>
    public Errand? Complete(Guid userId, DateTime now, DateOnly? today, string? timeZone = null)
    {
        if (IsDone)
        {
            throw new DomainException("Este recado ya está hecho.");
        }

        var createsNext = CompletionCreatesNext;
        if (createsNext && today is null)
        {
            throw new ArgumentNullException(nameof(today), "Completing it creates the next errand: today is needed.");
        }

        // Before changing this one: if the next can't be created, nothing happened
        Errand? next = null;
        if (createsNext)
        {
            next = new Errand(Guid.CreateVersion7(), GroupId, CreatedById, now);
            next.Apply(
                Details with { Date = ErrandSchedule.NextDate(Recurrence, Date, DayOfMonth, today!.Value) },
                timeZone);
            next.DayOfMonth = DayOfMonth;
            NextErrandId = next.Id;
        }

        Status = ErrandStatus.Done;
        CompletedAt = now;
        CompletedById = userId;
        UpdatedAt = now;
        ReminderAt = null;
        return next;
    }

    /// <summary>Undoes a completion. The next errand a completion created stays.</summary>
    /// <param name="timeZone">The group's. Only needed with a reminder.</param>
    /// <exception cref="DomainException">It is already open.</exception>
    /// <exception cref="ArgumentNullException">There is a reminder and no time zone.</exception>
    public void Reopen(DateTime now, string? timeZone = null)
    {
        if (!IsDone)
        {
            throw new DomainException("Este recado ya está pendiente.");
        }

        // May be in the past by now: then it isn't scheduled
        ReminderAt = ErrandReminders.InstantOf(Date, StartTime, Reminder, timeZone);
        Status = ErrandStatus.Open;
        CompletedAt = null;
        CompletedById = null;
        UpdatedAt = now;
    }

    /// <summary>The group's time zone changed. Nobody edited the errand, so <see cref="UpdatedAt"/> stays.</summary>
    public void RecomputeReminder(string timeZone)
    {
        if (!IsDone)
        {
            ReminderAt = ErrandReminders.InstantOf(Date, StartTime, Reminder, timeZone);
        }
    }

    /// <summary>The assignee left the group: it's for everyone now.</summary>
    public void Unassign(DateTime now)
    {
        if (AssigneeId is null)
        {
            return;
        }

        AssigneeId = null;
        UpdatedAt = now;
    }

    private void Apply(ErrandDetails details, string? timeZone)
    {
        var title = details.Title?.Trim();
        if (string.IsNullOrEmpty(title) || title.Length > TitleMaxLength)
        {
            throw new ArgumentException($"An errand's title has 1 to {TitleMaxLength} characters.", nameof(details));
        }

        if (!Enum.IsDefined(details.Category))
        {
            throw new ArgumentException("An errand has one of the categories.", nameof(details));
        }

        var notes = string.IsNullOrWhiteSpace(details.Notes) ? null : details.Notes.Trim();
        if (notes?.Length > NotesMaxLength)
        {
            throw new ArgumentException($"An errand's notes have up to {NotesMaxLength} characters.", nameof(details));
        }

        var location = string.IsNullOrWhiteSpace(details.Location) ? null : details.Location.Trim();
        if (location?.Length > LocationMaxLength)
        {
            throw new ArgumentException(
                $"An errand's location has up to {LocationMaxLength} characters.", nameof(details));
        }

        if (details.Date < MinDate || details.Date > MaxDate)
        {
            throw new ArgumentException("An errand's date is between 2000 and 2100.", nameof(details));
        }

        if (details.EndTime is { } end && (details.StartTime is not { } start || end <= start))
        {
            throw new ArgumentException("An end time needs a start time, and comes after it.", nameof(details));
        }

        if (!Enum.IsDefined(details.Recurrence))
        {
            throw new ArgumentException("An errand repeats in one of the ways there are.", nameof(details));
        }

        if (!ErrandReminders.IsAllowed(details.Reminder, details.StartTime is not null))
        {
            throw new ArgumentException(
                "A whole-day errand can only be reminded the day before.", nameof(details));
        }

        if (details.AssigneeId == Guid.Empty)
        {
            throw new ArgumentException("An assignee needs an id.", nameof(details));
        }

        var reminderAt = ErrandReminders.InstantOf(details.Date, details.StartTime, details.Reminder, timeZone);

        Title = title;
        Category = details.Category;
        Notes = notes;
        AssigneeId = details.AssigneeId;
        Date = details.Date;
        StartTime = details.StartTime;
        EndTime = details.EndTime;
        Location = location;
        Recurrence = details.Recurrence;
        Reminder = details.Reminder;
        ReminderAt = reminderAt;
    }
}

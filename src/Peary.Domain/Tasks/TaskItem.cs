using Peary.Domain.Common;

namespace Peary.Domain.Tasks;

/// <summary>What a task says: everything a member can set when creating or changing it.</summary>
/// <param name="AssigneeId">Null: anyone in the group can do it. Must be a member of the group (checked by the caller,
/// who has the group).</param>
/// <param name="DueDate">In the group's time zone. Null: "whenever".</param>
/// <param name="DueTime">In the group's time zone. Only with a due date; null means the whole day.</param>
/// <param name="ReminderMinutesBefore">Only with a due time.</param>
public sealed record TaskDetails(
    string Title,
    string? Notes,
    Guid? AssigneeId,
    DateOnly? DueDate,
    TimeOnly? DueTime,
    TaskRecurrence Recurrence,
    int? ReminderMinutesBefore);

public enum TaskItemStatus
{
    Open,
    Done,
}

/// <summary>
/// A to-do of a group (the tenant, ADR 0002): "Dentista de Pablo, el viernes a las 17:30". Dates and times of day
/// are wall-clock values in the group's time zone; timestamps are UTC.
/// </summary>
/// <remarks>Named TaskItem so it doesn't clash with <see cref="System.Threading.Tasks.Task"/>.</remarks>
public sealed class TaskItem
{
    public const int TitleMaxLength = 200;
    public const int NotesMaxLength = 2000;
    public const int ReminderMaxMinutes = 7 * 24 * 60;

    /// <summary>
    /// The earliest due date a member can set. Anything outside <see cref="MinDueDate"/>..<see cref="MaxDueDate"/> is
    /// a typo, and the bounds keep the dates a series computes far from the ends of <see cref="DateOnly"/>.
    /// </summary>
    public static readonly DateOnly MinDueDate = new(2000, 1, 1);

    /// <summary>The latest due date a member can set (see <see cref="MinDueDate"/>).</summary>
    public static readonly DateOnly MaxDueDate = new(2100, 12, 31);

    private TaskItem(Guid id, Guid groupId, Guid createdById, DateTime createdAt)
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

    public Guid? AssigneeId { get; private set; }

    public DateOnly? DueDate { get; private set; }

    public TimeOnly? DueTime { get; private set; }

    public TaskRecurrence Recurrence { get; private set; }

    /// <summary>
    /// The day of the month a repeating series started on, kept from one task to the next so a monthly task on the
    /// 31st comes back to the 31st after a shorter month. Null without a due date.
    /// </summary>
    public int? DayOfMonth { get; private set; }

    public int? ReminderMinutesBefore { get; private set; }

    public TaskItemStatus Status { get; private set; }

    public DateTime? CompletedAt { get; private set; }

    public Guid? CompletedById { get; private set; }

    /// <summary>
    /// The task the first completion of a repeating task created, so completing it again after reopening it doesn't
    /// create a second one. Cleared when the series changes (its due date or recurrence): the next completion then
    /// creates a fresh next task, or none if it doesn't repeat anymore.
    /// </summary>
    public Guid? NextTaskId { get; private set; }

    public Guid CreatedById { get; private set; }

    public DateTime CreatedAt { get; private set; }

    public DateTime UpdatedAt { get; private set; }

    public bool IsDone => Status == TaskItemStatus.Done;

    /// <summary>Whether completing it now creates the next task of its series (see <see cref="Complete"/>).</summary>
    public bool CompletionCreatesNext => !IsDone && Recurrence != TaskRecurrence.None && NextTaskId is null;

    /// <exception cref="ArgumentException">The details break a rule of <see cref="TaskDetails"/>.</exception>
    public static TaskItem Create(Guid groupId, TaskDetails details, Guid createdById, DateTime now)
    {
        var task = new TaskItem(Guid.CreateVersion7(), groupId, createdById, now);
        task.Apply(details);
        return task;
    }

    /// <exception cref="DomainException">The task is done: it must be reopened first.</exception>
    /// <exception cref="ArgumentException">The details break a rule of <see cref="TaskDetails"/>.</exception>
    public void Change(TaskDetails details, DateTime now)
    {
        EnsureOpen();

        var dueDateBefore = DueDate;
        var recurrenceBefore = Recurrence;
        Apply(details);
        // A new date starts the series again from its day; same date keeps the day the series started on
        DayOfMonth = DueDate is null ? null : DueDate == dueDateBefore ? DayOfMonth : DueDate.Value.Day;
        if (DueDate != dueDateBefore || Recurrence != recurrenceBefore)
        {
            // Reopened and changed: the next task the first completion created belongs to the old series
            NextTaskId = null;
        }

        UpdatedAt = now;
    }

    /// <exception cref="DomainException">The task is done: it must be reopened before changing it.</exception>
    public void EnsureOpen()
    {
        if (IsDone)
        {
            throw new DomainException("No se puede cambiar una tarea hecha. Vuelve a abrirla antes.");
        }
    }

    public TaskDetails Details => new(Title, Notes, AssigneeId, DueDate, DueTime, Recurrence, ReminderMinutesBefore);

    /// <summary>
    /// Marks it done by <paramref name="userId"/>. If it repeats and this is its first completion, returns the next
    /// task of the series: the same details, open, with the next due date.
    /// </summary>
    /// <param name="today">
    /// Today in the group's time zone, so the next task isn't already overdue. Needed only when
    /// <see cref="CompletionCreatesNext"/>.
    /// </param>
    /// <exception cref="DomainException">It is already done.</exception>
    /// <exception cref="ArgumentNullException">It creates the next task and <paramref name="today"/> is null.</exception>
    public TaskItem? Complete(Guid userId, DateTime now, DateOnly? today)
    {
        if (IsDone)
        {
            throw new DomainException("Esta tarea ya está hecha.");
        }

        var createsNext = CompletionCreatesNext;
        if (createsNext && today is null)
        {
            throw new ArgumentNullException(nameof(today), "Completing it creates the next task: today is needed.");
        }

        Status = TaskItemStatus.Done;
        CompletedAt = now;
        CompletedById = userId;
        UpdatedAt = now;

        if (!createsNext)
        {
            return null;
        }

        var next = new TaskItem(Guid.CreateVersion7(), GroupId, CreatedById, now);
        next.Apply(Details with
        {
            DueDate = TaskSchedule.NextDueDate(Recurrence, DueDate!.Value, DayOfMonth!.Value, today!.Value),
        });
        next.DayOfMonth = DayOfMonth;
        NextTaskId = next.Id;
        return next;
    }

    /// <summary>Undoes a completion. The next task a completion created stays.</summary>
    /// <exception cref="DomainException">It is already open.</exception>
    public void Reopen(DateTime now)
    {
        if (!IsDone)
        {
            throw new DomainException("Esta tarea ya está pendiente.");
        }

        Status = TaskItemStatus.Open;
        CompletedAt = null;
        CompletedById = null;
        UpdatedAt = now;
    }

    /// <summary>The assignee left the group: anyone can do it now.</summary>
    public void Unassign(DateTime now)
    {
        if (AssigneeId is null)
        {
            return;
        }

        AssigneeId = null;
        UpdatedAt = now;
    }

    private void Apply(TaskDetails details)
    {
        var title = details.Title?.Trim();
        if (string.IsNullOrEmpty(title) || title.Length > TitleMaxLength)
        {
            throw new ArgumentException($"A task's title has 1 to {TitleMaxLength} characters.", nameof(details));
        }

        var notes = string.IsNullOrWhiteSpace(details.Notes) ? null : details.Notes.Trim();
        if (notes?.Length > NotesMaxLength)
        {
            throw new ArgumentException($"A task's notes have up to {NotesMaxLength} characters.", nameof(details));
        }

        if (details.DueTime is not null && details.DueDate is null)
        {
            throw new ArgumentException("A due time needs a due date.", nameof(details));
        }

        if (details.Recurrence != TaskRecurrence.None && details.DueDate is null)
        {
            throw new ArgumentException("A repeating task needs a due date.", nameof(details));
        }

        if (details.ReminderMinutesBefore is { } reminder
            && (reminder is < 0 or > ReminderMaxMinutes || details.DueTime is null))
        {
            throw new ArgumentException(
                $"A reminder is 0 to {ReminderMaxMinutes} minutes before a due time.", nameof(details));
        }

        if (details.AssigneeId == Guid.Empty)
        {
            throw new ArgumentException("An assignee needs an id.", nameof(details));
        }

        Title = title;
        Notes = notes;
        AssigneeId = details.AssigneeId;
        DueDate = details.DueDate;
        DueTime = details.DueTime;
        Recurrence = details.Recurrence;
        ReminderMinutesBefore = details.ReminderMinutesBefore;
        DayOfMonth ??= DueDate?.Day;
    }
}

using Peary.Application.Common;
using Peary.Domain.Groups;
using Peary.Domain.Tasks;

namespace Peary.Application.Tasks;

/// <summary>
/// The fields of a create or PATCH body, as sent. Values are strings so a malformed one is a 400 with an
/// <c>errors</c> entry for its field instead of a body that doesn't bind.
/// </summary>
internal sealed record TaskFields(
    Optional<string?> Title,
    Optional<string?> Notes,
    Optional<string?> AssigneeId,
    Optional<string?> DueDate,
    Optional<string?> DueTime,
    Optional<string?> Recurrence,
    Optional<int?> ReminderMinutesBefore)
{
    private static readonly TaskDetails Empty = new(string.Empty, null, null, null, null, TaskRecurrence.None, null);

    /// <summary>It sets an assignee (not only clears it): checking them needs the group's members.</summary>
    public bool AssignsSomeone => AssigneeId is { IsSet: true, Value: not null };

    /// <summary>It sets a reminder (not only clears it): its instant needs the group's time zone.</summary>
    public bool SetsReminder => ReminderMinutesBefore is { IsSet: true, Value: not null };

    /// <summary>
    /// The task's details once these fields are applied on top of <paramref name="current"/> (null for a new task),
    /// checked as a whole: e.g. clearing the date of a task with a time is an error on <c>dueTime</c>.
    /// </summary>
    /// <param name="group">
    /// The task's group: a new assignee must be one of its members. Only needed when <see cref="AssignsSomeone"/>.
    /// </param>
    /// <exception cref="ValidationException">With every error at once, by contract field name.</exception>
    public TaskDetails Resolve(TaskDetails? current, Group? group)
    {
        var validation = new Validation();
        var details = current ?? Empty;

        // Title and recurrence aren't nullable: null means "not sent" in a PATCH, as in the group's PATCH
        var title = Title.Value ?? details.Title;
        if (current is null && Title.Value is null)
        {
            validation.Check(false, "title", "The title is required.");
        }
        else
        {
            validation.Check(
                title.Trim().Length is > 0 and <= TaskItem.TitleMaxLength,
                "title",
                $"The title has 1 to {TaskItem.TitleMaxLength} characters.");
        }

        var notes = Notes.Or(details.Notes);
        validation.Check(
            notes is null || notes.Trim().Length <= TaskItem.NotesMaxLength,
            "notes",
            $"The notes have up to {TaskItem.NotesMaxLength} characters.");

        var assigneeId = details.AssigneeId;
        if (AssigneeId.IsSet)
        {
            assigneeId = null;
            if (AssigneeId.Value is not null)
            {
                if (group is null)
                {
                    throw new InvalidOperationException("Assigning someone needs the group, to check they're a member.");
                }

                var valid = Guid.TryParse(AssigneeId.Value, out var parsed) && group.IsMember(parsed);
                validation.Check(valid, "assigneeId", "The assignee must be a member of the group.");
                assigneeId = valid ? parsed : null;
            }
        }

        var dueDate = details.DueDate;
        var dueDateValid = true;
        if (DueDate.IsSet)
        {
            dueDate = null;
            if (DueDate.Value is not null)
            {
                var parsedValid = TaskContract.TryParseDate(DueDate.Value, out var parsed);
                validation.Check(parsedValid, "dueDate", "The due date must be a date such as '2026-11-28'.");
                dueDateValid = parsedValid && parsed >= TaskItem.MinDueDate && parsed <= TaskItem.MaxDueDate;
                if (parsedValid)
                {
                    validation.Check(
                        dueDateValid,
                        "dueDate",
                        $"The due date must be between {TaskContract.Format(TaskItem.MinDueDate)} and "
                        + $"{TaskContract.Format(TaskItem.MaxDueDate)}.");
                }

                dueDate = dueDateValid ? parsed : null;
            }
        }

        var dueTime = details.DueTime;
        var dueTimeValid = true;
        if (DueTime.IsSet)
        {
            dueTime = null;
            if (DueTime.Value is not null)
            {
                dueTimeValid = TaskContract.TryParseTime(DueTime.Value, out var parsed);
                validation.Check(dueTimeValid, "dueTime", "The due time must be a time of day such as '17:30'.");
                dueTime = dueTimeValid ? parsed : null;
            }
        }

        var recurrence = details.Recurrence;
        var recurrenceValid = true;
        if (Recurrence.Value is not null)
        {
            var parsed = TaskContract.ParseRecurrence(Recurrence.Value);
            recurrenceValid = parsed is not null;
            validation.Check(
                recurrenceValid, "recurrence", "The recurrence must be 'none', 'daily', 'weekly' or 'monthly'.");
            recurrence = parsed ?? recurrence;
        }

        var reminder = ReminderMinutesBefore.Or(details.ReminderMinutesBefore);
        validation.Check(
            reminder is null or (>= 0 and <= TaskItem.ReminderMaxMinutes),
            "reminderMinutesBefore",
            $"The reminder is 0 to {TaskItem.ReminderMaxMinutes} minutes before the due time.");

        // Rules between fields, only when the fields themselves are fine (one error per mistake)
        if (dueDateValid && dueTimeValid)
        {
            validation.Check(dueTime is null || dueDate is not null, "dueTime", "A due time needs a due date.");
        }
        if (dueDateValid && recurrenceValid)
        {
            validation.Check(
                recurrence == TaskRecurrence.None || dueDate is not null, "recurrence", "A repeating task needs a due date.");
        }
        if (dueTimeValid)
        {
            validation.Check(
                reminder is null || dueTime is not null, "reminderMinutesBefore", "A reminder needs a due time.");
        }

        validation.ThrowIfInvalid();
        return new TaskDetails(title, notes, assigneeId, dueDate, dueTime, recurrence, reminder);
    }
}

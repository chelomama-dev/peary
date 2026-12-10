using Peary.Application.Common;
using Peary.Domain.Errands;
using Peary.Domain.Groups;

namespace Peary.Application.Errands;

/// <summary>
/// The fields of a create or PATCH body, as sent. Values are strings so a malformed one is a 400 with an
/// <c>errors</c> entry for its field instead of a body that doesn't bind.
/// </summary>
internal sealed record ErrandFields(
    Optional<string?> Title,
    Optional<string?> Category,
    Optional<string?> Notes,
    Optional<string?> AssigneeId,
    Optional<string?> Date,
    Optional<string?> StartTime,
    Optional<string?> EndTime,
    Optional<string?> Location,
    Optional<string?> Recurrence,
    Optional<string?> Reminder)
{
    /// <summary>It sets an assignee (not only clears it): checking them needs the group's members.</summary>
    public bool AssignsSomeone => AssigneeId is { IsSet: true, Value: not null };

    /// <summary>It sets a reminder (not only leaves or removes it): its instant needs the group's time zone.</summary>
    public bool SetsReminder => Reminder.Value is not null && Reminder.Value != ErrandContract.ToContract(ErrandReminder.None);

    /// <summary>
    /// The errand's details once these fields are applied on top of <paramref name="current"/> (null for a new
    /// errand), checked as a whole: e.g. clearing the start time of an errand with an end time is an error on
    /// <c>endTime</c>. Nothing is cleared for the caller.
    /// </summary>
    /// <param name="group">
    /// The errand's group: a new assignee must be one of its members. Only needed when <see cref="AssignsSomeone"/>.
    /// </param>
    /// <exception cref="ValidationException">With every error at once, by contract field name.</exception>
    public ErrandDetails Resolve(ErrandDetails? current, Group? group)
    {
        var validation = new Validation();
        var creating = current is null;

        // Title, category, date, recurrence and reminder aren't nullable: null means "not sent" in a PATCH
        var title = Title.Value ?? current?.Title ?? string.Empty;
        if (validation.Required(creating, Title.Value, "title"))
        {
            validation.Check(
                title.Trim().Length is > 0 and <= Errand.TitleMaxLength,
                "title",
                $"The title has 1 to {Errand.TitleMaxLength} characters.");
        }

        var category = current?.Category ?? ErrandCategory.Other;
        if (Category.Value is not null)
        {
            var parsed = ErrandContract.ParseCategory(Category.Value);
            validation.Check(parsed is not null, "category", $"The category must be {ErrandContract.CategoryList}.");
            category = parsed ?? category;
        }

        var notes = Notes.Or(current?.Notes);
        validation.Check(
            notes is null || notes.Trim().Length <= Errand.NotesMaxLength,
            "notes",
            $"The notes have up to {Errand.NotesMaxLength} characters.");

        var location = Location.Or(current?.Location);
        validation.Check(
            location is null || location.Trim().Length <= Errand.LocationMaxLength,
            "location",
            $"The location has up to {Errand.LocationMaxLength} characters.");

        var assigneeId = current?.AssigneeId;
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

        var date = current?.Date ?? default;
        if (validation.Required(creating, Date.Value, "date") && Date.Value is not null)
        {
            var parsedValid = ErrandContract.TryParseDate(Date.Value, out var parsed);
            validation.Check(parsedValid, "date", "The date must be a date such as '2026-11-28'.");
            if (parsedValid)
            {
                validation.Check(
                    parsed >= Errand.MinDate && parsed <= Errand.MaxDate,
                    "date",
                    $"The date must be between {ErrandContract.Format(Errand.MinDate)} and "
                    + $"{ErrandContract.Format(Errand.MaxDate)}.");
                date = parsed;
            }
        }

        var (startTime, startTimeValid) = validation.CheckTime(StartTime, current?.StartTime, "startTime");
        var (endTime, endTimeValid) = validation.CheckTime(EndTime, current?.EndTime, "endTime");

        var recurrence = current?.Recurrence ?? ErrandRecurrence.None;
        if (Recurrence.Value is not null)
        {
            var parsed = ErrandContract.ParseRecurrence(Recurrence.Value);
            validation.Check(
                parsed is not null, "recurrence", $"The recurrence must be {ErrandContract.RecurrenceList}.");
            recurrence = parsed ?? recurrence;
        }

        var reminder = current?.Reminder ?? ErrandReminder.None;
        var reminderValid = true;
        if (Reminder.Value is not null)
        {
            var parsed = ErrandContract.ParseReminder(Reminder.Value);
            reminderValid = validation.Passes(
                parsed is not null, "reminder", $"The reminder must be {ErrandContract.ReminderList}.");
            reminder = parsed ?? reminder;
        }

        // Rules between fields, only when the fields themselves are fine (one error per mistake)
        if (startTimeValid && endTimeValid && endTime is { } end)
        {
            validation.Check(startTime is not null, "endTime", "An end time needs a start time.");
            validation.Check(startTime is not { } start || end > start, "endTime", "The end time comes after the start time.");
        }

        if (startTimeValid && reminderValid)
        {
            validation.Check(
                ErrandReminders.IsAllowed(reminder, startTime is not null),
                "reminder",
                "A whole-day errand (with no start time) can only be reminded 'dayBefore', or not at all.");
        }

        validation.ThrowIfInvalid();
        return new ErrandDetails(
            title, category, notes, assigneeId, date, startTime, endTime, location, recurrence, reminder);
    }
}

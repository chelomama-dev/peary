using Peary.Application.Common;
using Peary.Domain.Calendar;
using Peary.Domain.Events;
using Peary.Domain.Groups;

namespace Peary.Application.Events;

/// <summary>
/// The fields of a create or PATCH body, as sent. Values are strings so a malformed one is a 400 with an
/// <c>errors</c> entry for its field instead of a body that doesn't bind.
/// </summary>
internal sealed record EventFields(
    Optional<string?> Title,
    Optional<string?> Notes,
    Optional<string?> Location,
    Optional<string?> StartDate,
    Optional<string?> StartTime,
    Optional<string?> EndDate,
    Optional<string?> EndTime,
    Optional<IReadOnlyList<string?>?> ParticipantIds,
    Optional<int?> ReminderMinutesBefore)
{
    /// <summary>It sets participants: checking them needs the group's members.</summary>
    public bool SetsParticipants => ParticipantIds is { IsSet: true, Value.Count: > 0 };

    /// <summary>It sets a reminder (not only clears it): its instant needs the group's time zone.</summary>
    public bool SetsReminder => ReminderMinutesBefore is { IsSet: true, Value: not null };

    /// <summary>
    /// The event's details once these fields are applied on top of <paramref name="current"/> (null for a new event),
    /// checked as a whole: nothing is cleared or moved for you.
    /// </summary>
    /// <param name="group">The event's group, only needed when <see cref="SetsParticipants"/>.</param>
    /// <exception cref="ValidationException">With every error at once, by contract field name.</exception>
    public CalendarEventDetails Resolve(CalendarEventDetails? current, Group? group)
    {
        var validation = new Validation();
        var creating = current is null;

        // Title, startDate, endDate and participantIds aren't nullable: null means "not sent" in a PATCH
        var title = Title.Value ?? current?.Title;
        if (validation.Required(creating, Title.Value, "title"))
        {
            validation.Check(
                title!.Trim().Length is > 0 and <= CalendarEvent.TitleMaxLength,
                "title",
                $"The title has 1 to {CalendarEvent.TitleMaxLength} characters.");
        }

        var notes = Notes.Or(current?.Notes);
        validation.Check(
            notes is null || notes.Trim().Length <= CalendarEvent.NotesMaxLength,
            "notes",
            $"The notes have up to {CalendarEvent.NotesMaxLength} characters.");

        var location = Location.Or(current?.Location);
        validation.Check(
            location is null || location.Trim().Length <= CalendarEvent.LocationMaxLength,
            "location",
            $"The location has up to {CalendarEvent.LocationMaxLength} characters.");

        var startDate = current?.StartDate;
        if (validation.Required(creating, StartDate.Value, "startDate") && StartDate.Value is not null)
        {
            startDate = null;
            if (validation.Passes(
                    ContractFormat.TryParseDate(StartDate.Value, out var parsed),
                    "startDate",
                    "The start date must be a date such as '2026-12-03'.")
                && validation.Passes(
                    CalendarDates.IsWritable(parsed),
                    "startDate",
                    $"The start date must be between {ContractFormat.Format(CalendarDates.MinDate)} and "
                    + $"{ContractFormat.Format(CalendarDates.MaxDate)}."))
            {
                startDate = parsed;
            }
        }

        // A new event ends on its start date unless it says otherwise
        var endDate = creating ? startDate : current!.EndDate;
        var endDateValid = true;
        if (EndDate.Value is not null)
        {
            endDateValid = validation.Passes(
                ContractFormat.TryParseDate(EndDate.Value, out var parsed),
                "endDate",
                "The end date must be a date such as '2026-12-03'.");
            endDate = endDateValid ? parsed : null;
        }

        var (startTime, startTimeValid) = validation.CheckTime(StartTime, current?.StartTime, "startTime");
        var (endTime, endTimeValid) = validation.CheckTime(EndTime, current?.EndTime, "endTime");

        var participantIds = current?.ParticipantIds ?? [];
        if (ParticipantIds.Value is { } sent)
        {
            participantIds = ResolveParticipants(validation, sent, group);
        }

        var reminder = ReminderMinutesBefore.Or(current?.ReminderMinutesBefore);
        validation.Check(
            reminder is null or (>= 0 and <= CalendarEvent.ReminderMaxMinutes),
            "reminderMinutesBefore",
            $"The reminder is 0 to {CalendarEvent.ReminderMaxMinutes} minutes before the start time.");

        // Rules between fields, only when the fields themselves are fine (one error per mistake)
        if (startDate is { } start && endDateValid && endDate is { } end)
        {
            validation.Check(
                CalendarDates.IsValidRange(start, end),
                "endDate",
                $"The end date is the start date or later, at most {CalendarDates.MaxDaysApart} days after it.");
        }

        if (startTimeValid && endTimeValid)
        {
            if (startTime is null != endTime is null)
            {
                validation.Check(false, startTime is null ? "startTime" : "endTime",
                    "An event has both a start and an end time, or neither.");
            }
            else if (startTime is { } from && endTime is { } to && startDate is not null && startDate == endDate)
            {
                validation.Check(to > from, "endTime", "The event must end after it starts.");
            }
        }

        if (startTimeValid)
        {
            validation.Check(
                reminder is null || startTime is not null, "reminderMinutesBefore", "A reminder needs a start time.");
        }

        validation.ThrowIfInvalid();
        return new CalendarEventDetails(
            title!, notes, location, startDate!.Value, startTime, endDate!.Value, endTime, participantIds, reminder);
    }

    private static IReadOnlyList<Guid> ResolveParticipants(Validation validation, IReadOnlyList<string?> sent, Group? group)
    {
        if (sent.Count == 0)
        {
            return [];
        }

        if (group is null)
        {
            throw new InvalidOperationException("Setting participants needs the group, to check they're members.");
        }

        var ids = new List<Guid>();
        var allValid = true;
        foreach (var value in sent)
        {
            var valid = Guid.TryParse(value, out var id) && group.IsMember(id);
            allValid &= valid;
            if (valid)
            {
                ids.Add(id);
            }
        }

        validation.Check(allValid, "participantIds", "Every participant must be a member of the group.");
        validation.Check(ids.Distinct().Count() == ids.Count, "participantIds", "Each participant can be sent only once.");
        validation.Check(
            sent.Count <= CalendarEvent.MaxParticipants,
            "participantIds",
            $"An event has up to {CalendarEvent.MaxParticipants} participants.");
        return ids;
    }
}

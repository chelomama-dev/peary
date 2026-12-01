using Peary.Application.Common;
using Peary.Application.Groups;
using Peary.Application.Reminders;
using Peary.Application.Shifts;
using Peary.Domain.Events;
using Peary.Domain.Groups;

namespace Peary.Application.Events;

/// <summary><c>title</c> and <c>startDate</c> are required; <c>endDate</c> defaults to <c>startDate</c>,
/// <c>participantIds</c> to <c>[]</c> and the rest to <c>null</c>.</summary>
public sealed record CreateEventRequest(
    string? Title,
    string? Notes,
    string? Location,
    string? StartDate,
    string? StartTime,
    string? EndDate,
    string? EndTime,
    IReadOnlyList<string?>? ParticipantIds,
    int? ReminderMinutesBefore);

/// <summary>Only the fields that change. Nullable fields are cleared with <c>null</c>; for <c>title</c>,
/// <c>startDate</c>, <c>endDate</c> and <c>participantIds</c>, which aren't nullable, <c>null</c> means "not sent".</summary>
public sealed record ChangeEventRequest(
    Optional<string?> Title,
    Optional<string?> Notes,
    Optional<string?> Location,
    Optional<string?> StartDate,
    Optional<string?> StartTime,
    Optional<string?> EndDate,
    Optional<string?> EndTime,
    Optional<IReadOnlyList<string?>?> ParticipantIds,
    Optional<int?> ReminderMinutesBefore);

/// <summary><c>GET /api/groups/{groupId}/events</c>: every event that overlaps the range, not paged.</summary>
public sealed class ListEventsHandler(GroupContext context, IEventRepository events, EventResponseBuilder responses)
{
    public async Task<EventListResponse> HandleAsync(DateRangeRequest request, CancellationToken cancellationToken)
    {
        var validation = new Validation();
        var (from, to) = validation.CheckRange(request.From, request.To, required: true);
        validation.ThrowIfInvalid();

        var found = await events.ListAsync(context.GroupId, from!.Value, to!.Value, cancellationToken);
        return new EventListResponse(await responses.BuildAsync(found, cancellationToken));
    }
}

/// <summary><c>POST /api/groups/{groupId}/events</c>.</summary>
public sealed class CreateEventHandler(
    GroupContext context,
    IGroupRepository groups,
    IEventRepository events,
    EventResponseBuilder responses,
    IReminderScheduler reminders,
    IUnitOfWork unitOfWork,
    TimeProvider time)
{
    public async Task<EventResponse> HandleAsync(CreateEventRequest request, CancellationToken cancellationToken)
    {
        var fields = new EventFields(
            request.Title,
            request.Notes,
            request.Location,
            request.StartDate,
            request.StartTime,
            request.EndDate,
            request.EndTime,
            new Optional<IReadOnlyList<string?>?>(request.ParticipantIds ?? []),
            request.ReminderMinutesBefore);
        var group = await NeededGroupAsync(fields, current: null, groups, context, cancellationToken);

        var calendarEvent = CalendarEvent.Create(
            context.GroupId, fields.Resolve(current: null, group), context.UserId, time.UtcNow(), group?.TimeZone);
        events.Add(calendarEvent);
        await unitOfWork.SaveChangesAsync(cancellationToken);
        await reminders.ScheduleAsync([Reminder.ToSchedule(calendarEvent)]);

        return await responses.BuildAsync(calendarEvent, cancellationToken);
    }

    /// <summary>
    /// The group only to set participants (to check they're members) or with a reminder (for its time zone), and
    /// tracked so its version is saved too and the change can't race with someone leaving or with the zone changing
    /// (PearyDbContext).
    /// </summary>
    internal static async Task<Group?> NeededGroupAsync(
        EventFields fields,
        CalendarEvent? current,
        IGroupRepository groups,
        GroupContext context,
        CancellationToken cancellationToken) =>
        fields.SetsParticipants || fields.SetsReminder || current?.ReminderMinutesBefore is not null
            ? await groups.GetAsync(context.GroupId, cancellationToken)
                ?? throw new NotFoundException($"Group {context.GroupId} was not found.")
            : null;
}

/// <summary><c>GET /api/groups/{groupId}/events/{eventId}</c>.</summary>
public sealed class GetEventHandler(GroupContext context, IEventRepository events, EventResponseBuilder responses)
{
    public async Task<EventResponse> HandleAsync(Guid eventId, CancellationToken cancellationToken)
    {
        var calendarEvent = await events.ReadAsync(context.GroupId, eventId, cancellationToken)
            ?? throw EventNotFound(eventId);

        return await responses.BuildAsync(calendarEvent, cancellationToken);
    }

    internal static NotFoundException EventNotFound(Guid eventId) => new($"Event {eventId} was not found.");
}

/// <summary><c>PATCH /api/groups/{groupId}/events/{eventId}</c>: any member changes any event of the group.</summary>
public sealed class ChangeEventHandler(
    GroupContext context,
    IGroupRepository groups,
    IEventRepository events,
    EventResponseBuilder responses,
    IReminderScheduler reminders,
    IUnitOfWork unitOfWork,
    TimeProvider time)
{
    public async Task<EventResponse> HandleAsync(
        Guid eventId, ChangeEventRequest request, CancellationToken cancellationToken)
    {
        var calendarEvent = await events.GetAsync(context.GroupId, eventId, cancellationToken)
            ?? throw GetEventHandler.EventNotFound(eventId);

        var fields = new EventFields(
            request.Title,
            request.Notes,
            request.Location,
            request.StartDate,
            request.StartTime,
            request.EndDate,
            request.EndTime,
            request.ParticipantIds,
            request.ReminderMinutesBefore);
        var group = await CreateEventHandler.NeededGroupAsync(
            fields, calendarEvent, groups, context, cancellationToken);

        calendarEvent.Change(fields.Resolve(calendarEvent.Details, group), time.UtcNow(), group?.TimeZone);
        await unitOfWork.SaveChangesAsync(cancellationToken);
        await reminders.ScheduleAsync([Reminder.ToSchedule(calendarEvent)]);

        return await responses.BuildAsync(calendarEvent, cancellationToken);
    }
}

/// <summary><c>DELETE /api/groups/{groupId}/events/{eventId}</c>.</summary>
public sealed class DeleteEventHandler(GroupContext context, IEventRepository events, IUnitOfWork unitOfWork)
{
    public async Task HandleAsync(Guid eventId, CancellationToken cancellationToken)
    {
        var calendarEvent = await events.GetAsync(context.GroupId, eventId, cancellationToken)
            ?? throw GetEventHandler.EventNotFound(eventId);

        events.Remove(calendarEvent);
        await unitOfWork.SaveChangesAsync(cancellationToken);
    }
}

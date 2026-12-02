using Peary.Application.Common;
using Peary.Domain.Events;

namespace Peary.Application.Events;

/// <summary>The event object of the contract.</summary>
public sealed record EventResponse(
    Guid EventId,
    string Title,
    string? Notes,
    string? Location,
    string StartDate,
    string? StartTime,
    string EndDate,
    string? EndTime,
    IReadOnlyList<EventPersonResponse> Participants,
    int? ReminderMinutesBefore,
    EventPersonResponse? CreatedBy,
    DateTime CreatedAt,
    DateTime UpdatedAt);

/// <summary>
/// Someone on an event. A creator who left the group keeps their name here; a deleted account is <c>null</c> instead
/// (ADR 0007).
/// </summary>
public sealed record EventPersonResponse(Guid UserId, string? Name);

public sealed record EventListResponse(IReadOnlyList<EventResponse> Items);

/// <summary>
/// The order of an event list (docs/api.md, "List events"): by start date; on the same date the whole-day events
/// first, then by start time; ties by creation (and ID).
/// </summary>
public static class EventOrder
{
    public static IEnumerable<CalendarEvent> Apply(IEnumerable<CalendarEvent> events) => events
        .OrderBy(e => e.StartDate)
        .ThenBy(e => e.StartTime is not null)
        .ThenBy(e => e.StartTime)
        .ThenBy(e => e.CreatedAt)
        .ThenBy(e => e.Id);
}

/// <summary>Builds event objects, looking up the names of everyone on them in one query.</summary>
public sealed class EventResponseBuilder(IUserRepository users)
{
    public async Task<EventResponse> BuildAsync(CalendarEvent calendarEvent, CancellationToken cancellationToken) =>
        (await BuildAsync([calendarEvent], cancellationToken))[0];

    public async Task<IReadOnlyList<EventResponse>> BuildAsync(
        IReadOnlyList<CalendarEvent> events, CancellationToken cancellationToken)
    {
        var people = events
            .SelectMany(e => e.Participants.Select(p => (Guid?)p.UserId).Append(e.CreatedById))
            .OfType<Guid>()
            .ToHashSet();
        var names = await users.GetNamesAsync(people, cancellationToken);

        EventPersonResponse Person(Guid userId) => new(userId, names.GetValueOrDefault(userId));

        return
        [
            .. events.Select(e => new EventResponse(
                e.Id,
                e.Title,
                e.Notes,
                e.Location,
                ContractFormat.Format(e.StartDate),
                e.StartTime is { } startTime ? ContractFormat.Format(startTime) : null,
                ContractFormat.Format(e.EndDate),
                e.EndTime is { } endTime ? ContractFormat.Format(endTime) : null,
                // The table keeps no order: by name, so the app shows them the same way every time
                [
                    .. e.Participants
                        .Select(p => Person(p.UserId))
                        .OrderBy(p => p.Name ?? string.Empty, StringComparer.InvariantCultureIgnoreCase)
                        .ThenBy(p => p.UserId),
                ],
                e.ReminderMinutesBefore,
                e.CreatedById is { } createdBy ? Person(createdBy) : null,
                e.CreatedAt,
                e.UpdatedAt)),
        ];
    }
}

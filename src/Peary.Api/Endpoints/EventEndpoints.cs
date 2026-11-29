using Peary.Application.Events;
using Peary.Application.Shifts;

namespace Peary.Api.Endpoints;

/// <summary>docs/api.md, "Events". Every member can do everything with the group's events (ADR 0002).</summary>
internal static class EventEndpoints
{
    /// <param name="group">The <c>/api/groups/{groupId}</c> route group, which already checks membership.</param>
    public static IEndpointRouteBuilder MapEventEndpoints(this IEndpointRouteBuilder api, RouteGroupBuilder group)
    {
        var events = group.MapGroup("/events").WithTags("Events");

        events.MapGet("", ([AsParameters] DateRangeRequest request, ListEventsHandler handler, CancellationToken ct) =>
            handler.HandleAsync(request, ct));

        events.MapPost("", async (Guid groupId, CreateEventRequest request, CreateEventHandler handler, CancellationToken ct) =>
        {
            var created = await handler.HandleAsync(request, ct);
            return TypedResults.Created($"/api/groups/{groupId}/events/{created.EventId}", created);
        });

        events.MapGet("/{eventId:guid}", (Guid eventId, GetEventHandler handler, CancellationToken ct) =>
            handler.HandleAsync(eventId, ct));

        events.MapPatch("/{eventId:guid}", (
                Guid eventId, ChangeEventRequest request, ChangeEventHandler handler, CancellationToken ct) =>
            handler.HandleAsync(eventId, request, ct));

        events.MapDelete("/{eventId:guid}", async (Guid eventId, DeleteEventHandler handler, CancellationToken ct) =>
        {
            await handler.HandleAsync(eventId, ct);
            return TypedResults.NoContent();
        });

        return api;
    }
}

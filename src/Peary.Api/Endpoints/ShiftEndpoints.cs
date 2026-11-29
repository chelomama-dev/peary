using Peary.Application.Shifts;

namespace Peary.Api.Endpoints;

/// <summary>
/// docs/api.md, "Shift types", "My shifts" and "The group's shifts". Shifts belong to the user and live under
/// <c>/api/me</c>; a group reads them only through the memberships that share them (ADR 0004).
/// </summary>
internal static class ShiftEndpoints
{
    /// <param name="api">The <c>/api</c> route group.</param>
    /// <param name="group">The <c>/api/groups/{groupId}</c> route group, which already checks membership.</param>
    public static IEndpointRouteBuilder MapShiftEndpoints(this IEndpointRouteBuilder api, RouteGroupBuilder group)
    {
        var types = api.MapGroup("/me/shift-types").WithTags("Shifts");

        types.MapGet("", (ListShiftTypesHandler handler, CancellationToken ct) => handler.HandleAsync(ct));

        types.MapPost("", async (CreateShiftTypeRequest request, CreateShiftTypeHandler handler, CancellationToken ct) =>
        {
            var created = await handler.HandleAsync(request, ct);
            return TypedResults.Created($"/api/me/shift-types/{created.ShiftTypeId}", created);
        });

        types.MapPatch("/{shiftTypeId:guid}", (
                Guid shiftTypeId, ChangeShiftTypeRequest request, ChangeShiftTypeHandler handler, CancellationToken ct) =>
            handler.HandleAsync(shiftTypeId, request, ct));

        types.MapDelete("/{shiftTypeId:guid}", async (
            Guid shiftTypeId, DeleteShiftTypeHandler handler, CancellationToken ct) =>
        {
            await handler.HandleAsync(shiftTypeId, ct);
            return TypedResults.NoContent();
        });

        var shifts = api.MapGroup("/me/shifts").WithTags("Shifts");

        shifts.MapGet("", ([AsParameters] DateRangeRequest request, ListMyShiftsHandler handler, CancellationToken ct) =>
            handler.HandleAsync(request, ct));

        shifts.MapPut("", async (PaintShiftsRequest request, PaintShiftsHandler handler, CancellationToken ct) =>
        {
            await handler.HandleAsync(request, ct);
            return TypedResults.NoContent();
        });

        group.MapGet("/shifts", (
                [AsParameters] DateRangeRequest request, ListGroupShiftsHandler handler, CancellationToken ct) =>
            handler.HandleAsync(request, ct))
            .WithTags("Shifts");

        return api;
    }
}

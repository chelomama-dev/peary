using Peary.Application.Errands;

namespace Peary.Api.Endpoints;

/// <summary>docs/api.md, "Errands". Every member can do everything with the group's errands (ADR 0002).</summary>
internal static class ErrandEndpoints
{
    /// <param name="group">The <c>/api/groups/{groupId}</c> route group, which already checks membership.</param>
    public static IEndpointRouteBuilder MapErrandEndpoints(this IEndpointRouteBuilder api, RouteGroupBuilder group)
    {
        var errands = group.MapGroup("/errands").WithTags("Errands");

        errands.MapGet("", ([AsParameters] ListErrandsRequest request, ListErrandsHandler handler, CancellationToken ct) =>
            handler.HandleAsync(request, ct));

        errands.MapPost("", async (Guid groupId, CreateErrandRequest request, CreateErrandHandler handler, CancellationToken ct) =>
        {
            var created = await handler.HandleAsync(request, ct);
            return TypedResults.Created($"/api/groups/{groupId}/errands/{created.ErrandId}", created);
        });

        errands.MapGet("/{errandId:guid}", (Guid errandId, GetErrandHandler handler, CancellationToken ct) =>
            handler.HandleAsync(errandId, ct));

        errands.MapPatch("/{errandId:guid}", (
                Guid errandId, ChangeErrandRequest request, ChangeErrandHandler handler, CancellationToken ct) =>
            handler.HandleAsync(errandId, request, ct));

        errands.MapDelete("/{errandId:guid}", async (Guid errandId, DeleteErrandHandler handler, CancellationToken ct) =>
        {
            await handler.HandleAsync(errandId, ct);
            return TypedResults.NoContent();
        });

        errands.MapPost("/{errandId:guid}/complete", (Guid errandId, CompleteErrandHandler handler, CancellationToken ct) =>
            handler.HandleAsync(errandId, ct));

        errands.MapPost("/{errandId:guid}/reopen", (Guid errandId, ReopenErrandHandler handler, CancellationToken ct) =>
            handler.HandleAsync(errandId, ct));

        return api;
    }
}

using Peary.Application.Groups;

namespace Peary.Api.Endpoints;

/// <summary>docs/api.md, "Groups".</summary>
internal static class GroupEndpoints
{
    /// <param name="api">The <c>/api</c> route group.</param>
    /// <param name="group">The <c>/api/groups/{groupId}</c> route group, which already checks membership.</param>
    public static IEndpointRouteBuilder MapGroupEndpoints(this IEndpointRouteBuilder api, RouteGroupBuilder group)
    {
        api.MapPost("/groups", async (CreateGroupRequest request, CreateGroupHandler handler, CancellationToken ct) =>
            {
                var created = await handler.HandleAsync(request, ct);
                return TypedResults.Created($"/api/groups/{created.GroupId}", created);
            })
            .WithTags("Groups");

        var ofGroup = group.MapGroup("").WithTags("Groups");

        ofGroup.MapGet("", (GetGroupHandler handler, CancellationToken ct) => handler.HandleAsync(ct));

        ofGroup.MapPatch("", (ChangeGroupRequest request, ChangeGroupHandler handler, CancellationToken ct) =>
                handler.HandleAsync(request, ct))
            .ForAdmins();

        ofGroup.MapPatch("/members/{userId:guid}", (
                Guid userId, ChangeMemberRoleRequest request, ChangeMemberRoleHandler handler, CancellationToken ct) =>
                handler.HandleAsync(userId, request, ct))
            .ForAdmins();

        // Each member changes only their own settings: the handler works on the caller's membership
        ofGroup.MapPatch("/membership", (
                ChangeMembershipRequest request, ChangeMembershipHandler handler, CancellationToken ct) =>
            handler.HandleAsync(request, ct));

        // Admins remove anyone; members only themselves, which the handler checks
        ofGroup.MapDelete("/members/{userId:guid}", async (Guid userId, RemoveMemberHandler handler, CancellationToken ct) =>
        {
            await handler.HandleAsync(userId, ct);
            return TypedResults.NoContent();
        });

        return api;
    }
}

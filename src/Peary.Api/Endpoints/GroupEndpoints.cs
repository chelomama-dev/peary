using Peary.Application.Groups;

namespace Peary.Api.Endpoints;

/// <summary>docs/api.md, "Groups".</summary>
internal static class GroupEndpoints
{
    public static IEndpointRouteBuilder MapGroupEndpoints(this IEndpointRouteBuilder app)
    {
        var groups = app.MapGroup("/api/groups").WithTags("Groups");

        groups.MapPost("/", async (CreateGroupRequest request, CreateGroupHandler handler, CancellationToken ct) =>
        {
            var group = await handler.HandleAsync(request, ct);
            return TypedResults.Created($"/api/groups/{group.GroupId}", group);
        });

        groups.MapGet("/{groupId:guid}", (GetGroupHandler handler, CancellationToken ct) => handler.HandleAsync(ct))
            .ForMembers();

        groups.MapPatch("/{groupId:guid}", (
                ChangeGroupRequest request, ChangeGroupHandler handler, CancellationToken ct) =>
                handler.HandleAsync(request, ct))
            .ForAdmins();

        groups.MapPatch("/{groupId:guid}/members/{userId:guid}", (
                Guid userId, ChangeMemberRoleRequest request, ChangeMemberRoleHandler handler, CancellationToken ct) =>
                handler.HandleAsync(userId, request, ct))
            .ForAdmins();

        // Admins remove anyone; members only themselves, which the handler checks
        groups.MapDelete("/{groupId:guid}/members/{userId:guid}", async (
                Guid userId, RemoveMemberHandler handler, CancellationToken ct) =>
            {
                await handler.HandleAsync(userId, ct);
                return TypedResults.NoContent();
            })
            .ForMembers();

        return app;
    }
}

using Peary.Application.Groups;

namespace Peary.Api.Endpoints;

/// <summary>
/// Runs before every <c>/api/groups/{groupId}/...</c> handler (ADR 0002): a caller who isn't a member gets 404, and
/// a member who isn't an admin gets 403 on admin endpoints. The handler then reads the checked <see cref="GroupContext"/>.
/// </summary>
internal sealed class GroupMembershipFilter(bool adminOnly) : IEndpointFilter
{
    public async ValueTask<object?> InvokeAsync(EndpointFilterInvocationContext context, EndpointFilterDelegate next)
    {
        var http = context.HttpContext;
        // The route constraint {groupId:guid} guarantees it parses
        var groupId = Guid.Parse((string)http.Request.RouteValues["groupId"]!);

        await http.RequestServices.GetRequiredService<GroupAccess>()
            .EnterAsync(groupId, adminOnly, http.RequestAborted);

        return await next(context);
    }
}

/// <summary>
/// Apply them to the <c>/api/groups/{groupId}</c> route group (<see cref="RouteGroupBuilder"/>) so every endpoint
/// under it is covered, or to a single endpoint (<see cref="RouteHandlerBuilder"/>). The membership is looked up once
/// per request, so <c>ForAdmins()</c> inside a <c>ForMembers()</c> group only adds the role check.
/// </summary>
internal static class GroupMembershipFilterExtensions
{
    /// <summary>Any member of the group; anyone else gets 404.</summary>
    public static RouteGroupBuilder ForMembers(this RouteGroupBuilder builder) =>
        builder.AddEndpointFilter(new GroupMembershipFilter(adminOnly: false));

    /// <summary>Admins of the group only; other members get 403, anyone else 404.</summary>
    public static RouteGroupBuilder ForAdmins(this RouteGroupBuilder builder) =>
        builder.AddEndpointFilter(new GroupMembershipFilter(adminOnly: true));

    /// <inheritdoc cref="ForMembers(RouteGroupBuilder)"/>
    public static RouteHandlerBuilder ForMembers(this RouteHandlerBuilder builder) =>
        builder.AddEndpointFilter(new GroupMembershipFilter(adminOnly: false));

    /// <inheritdoc cref="ForAdmins(RouteGroupBuilder)"/>
    public static RouteHandlerBuilder ForAdmins(this RouteHandlerBuilder builder) =>
        builder.AddEndpointFilter(new GroupMembershipFilter(adminOnly: true));
}

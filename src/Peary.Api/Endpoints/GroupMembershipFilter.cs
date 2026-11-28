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

internal static class GroupMembershipFilterExtensions
{
    /// <summary>Any member of the group.</summary>
    public static RouteHandlerBuilder ForMembers(this RouteHandlerBuilder builder) =>
        builder.AddEndpointFilter(new GroupMembershipFilter(adminOnly: false));

    /// <summary>Admins of the group only; other members get 403.</summary>
    public static RouteHandlerBuilder ForAdmins(this RouteHandlerBuilder builder) =>
        builder.AddEndpointFilter(new GroupMembershipFilter(adminOnly: true));
}

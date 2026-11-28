using Microsoft.AspNetCore.Http.HttpResults;
using Peary.Application.Invitations;

namespace Peary.Api.Endpoints;

/// <summary>docs/api.md, "Invitations".</summary>
internal static class InvitationEndpoints
{
    /// <param name="api">The <c>/api</c> route group.</param>
    /// <param name="group">The <c>/api/groups/{groupId}</c> route group, which already checks membership.</param>
    public static IEndpointRouteBuilder MapInvitationEndpoints(this IEndpointRouteBuilder api, RouteGroupBuilder group)
    {
        // A group's invitations are for its admins only
        var ofGroup = group.MapGroup("/invitations").WithTags("Invitations").ForAdmins();

        ofGroup.MapGet("", (ListInvitationsHandler handler, CancellationToken ct) => handler.HandleAsync(ct));

        ofGroup.MapPost("", async Task<Results<Created<InvitationResponse>, Ok<InvitationResponse>>> (
            Guid groupId, InviteRequest request, InviteHandler handler, CancellationToken ct) =>
        {
            var result = await handler.HandleAsync(request, ct);
            return result.Created
                ? TypedResults.Created(
                    $"/api/groups/{groupId}/invitations/{result.Invitation.InvitationId}", result.Invitation)
                : TypedResults.Ok(result.Invitation);
        });

        ofGroup.MapDelete("/{invitationId:guid}", async (
            Guid invitationId, CancelInvitationHandler handler, CancellationToken ct) =>
        {
            await handler.HandleAsync(invitationId, ct);
            return TypedResults.NoContent();
        });

        // The invited person isn't a member yet: these look the invitation up by its ID and their verified email
        var mine = api.MapGroup("/invitations/{invitationId:guid}").WithTags("Invitations");

        mine.MapPost("/accept", (Guid invitationId, AcceptInvitationHandler handler, CancellationToken ct) =>
            handler.HandleAsync(invitationId, ct));

        mine.MapPost("/decline", async (Guid invitationId, DeclineInvitationHandler handler, CancellationToken ct) =>
        {
            await handler.HandleAsync(invitationId, ct);
            return TypedResults.NoContent();
        });

        return api;
    }
}

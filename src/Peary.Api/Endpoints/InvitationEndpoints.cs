using Microsoft.AspNetCore.Http.HttpResults;
using Peary.Application.Invitations;

namespace Peary.Api.Endpoints;

/// <summary>docs/api.md, "Invitations".</summary>
internal static class InvitationEndpoints
{
    public static IEndpointRouteBuilder MapInvitationEndpoints(this IEndpointRouteBuilder app)
    {
        var ofGroup = app.MapGroup("/api/groups/{groupId:guid}/invitations").WithTags("Invitations");

        ofGroup.MapGet("/", (ListInvitationsHandler handler, CancellationToken ct) => handler.HandleAsync(ct))
            .ForAdmins();

        ofGroup.MapPost("/", async Task<Results<Created<InvitationResponse>, Ok<InvitationResponse>>> (
                Guid groupId, InviteRequest request, InviteHandler handler, CancellationToken ct) =>
            {
                var result = await handler.HandleAsync(request, ct);
                return result.Created
                    ? TypedResults.Created(
                        $"/api/groups/{groupId}/invitations/{result.Invitation.InvitationId}", result.Invitation)
                    : TypedResults.Ok(result.Invitation);
            })
            .ForAdmins();

        ofGroup.MapDelete("/{invitationId:guid}", async (
                Guid invitationId, CancelInvitationHandler handler, CancellationToken ct) =>
            {
                await handler.HandleAsync(invitationId, ct);
                return TypedResults.NoContent();
            })
            .ForAdmins();

        var mine = app.MapGroup("/api/invitations/{invitationId:guid}").WithTags("Invitations");

        mine.MapPost("/accept", (Guid invitationId, AcceptInvitationHandler handler, CancellationToken ct) =>
            handler.HandleAsync(invitationId, ct));

        mine.MapPost("/decline", async (Guid invitationId, DeclineInvitationHandler handler, CancellationToken ct) =>
        {
            await handler.HandleAsync(invitationId, ct);
            return TypedResults.NoContent();
        });

        return app;
    }
}

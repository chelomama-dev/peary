using Peary.Application.Abstractions;
using Peary.Application.Common;
using Peary.Application.Groups;
using Peary.Application.Users;
using Peary.Domain.Invitations;

namespace Peary.Application.Invitations;

/// <summary>
/// Finds an invitation the caller may answer: it exists, hasn't expired and was sent to the verified email of their
/// token (ADR 0002). Anything else is the same 404, cancelled and already answered invitations included.
/// </summary>
public sealed class ReceivedInvitations(ICurrentUser currentUser, IInvitationRepository invitations, TimeProvider time)
{
    public async Task<Invitation> GetAsync(Guid invitationId, CancellationToken cancellationToken)
    {
        var invitation = await invitations.GetAsync(invitationId, cancellationToken);
        if (invitation is null || invitation.IsExpired(time.UtcNow()) || !invitation.IsFor(currentUser.Email))
        {
            throw new NotFoundException($"Invitation {invitationId} was not found.");
        }

        return invitation;
    }
}

/// <summary><c>POST /api/invitations/{invitationId}/accept</c>: joins the group as a member.</summary>
public sealed class AcceptInvitationHandler(
    ReceivedInvitations received,
    CurrentUserProvisioner provisioner,
    IInvitationRepository invitations,
    IGroupRepository groups,
    GroupResponseBuilder responses,
    IUnitOfWork unitOfWork,
    TimeProvider time)
{
    public async Task<GroupResponse> HandleAsync(Guid invitationId, CancellationToken cancellationToken)
    {
        var invitation = await received.GetAsync(invitationId, cancellationToken);
        var group = await groups.GetAsync(invitation.GroupId, cancellationToken)
            ?? throw new NotFoundException($"Invitation {invitationId} was not found.");

        var me = await provisioner.EnsureAsync(cancellationToken);
        group.AddMember(me.Id, time.UtcNow());
        invitations.Remove(invitation);
        await unitOfWork.SaveChangesAsync(cancellationToken);

        return await responses.BuildAsync(group, me.Id, cancellationToken);
    }
}

/// <summary><c>POST /api/invitations/{invitationId}/decline</c>: the invitation is deleted.</summary>
public sealed class DeclineInvitationHandler(
    ReceivedInvitations received, IInvitationRepository invitations, IUnitOfWork unitOfWork)
{
    public async Task HandleAsync(Guid invitationId, CancellationToken cancellationToken)
    {
        var invitation = await received.GetAsync(invitationId, cancellationToken);
        invitations.Remove(invitation);
        await unitOfWork.SaveChangesAsync(cancellationToken);
    }
}

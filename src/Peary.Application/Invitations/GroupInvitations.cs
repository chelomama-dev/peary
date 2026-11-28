using Peary.Application.Common;
using Peary.Application.Groups;
using Peary.Application.Users;
using Peary.Domain.Common;
using Peary.Domain.Invitations;
using Peary.Domain.Users;

namespace Peary.Application.Invitations;

public sealed record InviteRequest(string? Email);

/// <summary>Whether the invitation is new (201) or an open one that was renewed (200).</summary>
public sealed record InviteResult(InvitationResponse Invitation, bool Created);

/// <summary><c>GET /api/groups/{groupId}/invitations</c> (admin): open invitations, newest first.</summary>
public sealed class ListInvitationsHandler(
    GroupContext context, IInvitationRepository invitations, IUserRepository users, TimeProvider time)
{
    public async Task<InvitationListResponse> HandleAsync(CancellationToken cancellationToken)
    {
        var open = await invitations.ListOpenAsync(context.GroupId, time.UtcNow(), cancellationToken);
        var inviters = await users.GetNamesAsync(
            [.. open.Select(i => i.InvitedById).OfType<Guid>().Distinct()], cancellationToken);

        return new InvitationListResponse(
        [
            .. open.Select(i => new InvitationResponse(
                i.Id, i.Email, i.InvitedById is { } by ? inviters.GetValueOrDefault(by) : null, i.CreatedAt, i.ExpiresAt)),
        ]);
    }
}

/// <summary>
/// <c>POST /api/groups/{groupId}/invitations</c> (admin). Renews the open invitation for the same address if
/// there is one, replaces an expired one; 409 if the address already belongs to a member. No email is sent (ADR 0002).
/// </summary>
public sealed class InviteHandler(
    GroupContext context,
    CurrentUserProvisioner provisioner,
    IGroupRepository groups,
    IInvitationRepository invitations,
    IUserRepository users,
    IUnitOfWork unitOfWork,
    TimeProvider time)
{
    public async Task<InviteResult> HandleAsync(InviteRequest request, CancellationToken cancellationToken)
    {
        new Validation()
            .Check(EmailAddress.IsValid(request.Email), "email", "The email address is not valid.")
            .ThrowIfInvalid();
        var email = EmailAddress.Normalize(request.Email)!;

        // First, so the member check below sees the caller's current email, and the person invited sees the
        // inviter's current name: both are copied from the token
        var me = await provisioner.EnsureAsync(cancellationToken);

        var group = await groups.GetAsync(context.GroupId, cancellationToken)
            ?? throw new NotFoundException($"Group {context.GroupId} was not found.");
        var others = await users.GetManyAsync(
            [.. group.Members.Select(m => m.UserId).Where(id => id != me.Id)], cancellationToken);
        if (me.Email == email || others.Any(u => u.Email == email))
        {
            throw new DomainException("Esa dirección ya pertenece a un miembro del grupo.");
        }

        var now = time.UtcNow();

        var invitation = await invitations.FindByEmailAsync(context.GroupId, email, cancellationToken);
        var created = invitation is null || invitation.IsExpired(now);
        if (created)
        {
            // An expired one is replaced in the same save (one invitation per address and group)
            if (invitation is not null)
            {
                invitations.Remove(invitation);
            }

            invitation = Invitation.Create(context.GroupId, email, me.Id, now);
            invitations.Add(invitation);
        }
        else
        {
            invitation!.Renew(me.Id, now);
        }

        await unitOfWork.SaveChangesAsync(cancellationToken);

        return new InviteResult(
            new InvitationResponse(invitation.Id, invitation.Email, me.Name, invitation.CreatedAt, invitation.ExpiresAt),
            created);
    }
}

/// <summary><c>DELETE /api/groups/{groupId}/invitations/{invitationId}</c> (admin).</summary>
public sealed class CancelInvitationHandler(
    GroupContext context, IInvitationRepository invitations, IUnitOfWork unitOfWork)
{
    public async Task HandleAsync(Guid invitationId, CancellationToken cancellationToken)
    {
        var invitation = await invitations.GetAsync(context.GroupId, invitationId, cancellationToken)
            ?? throw new NotFoundException($"Invitation {invitationId} was not found.");

        invitations.Remove(invitation);
        await unitOfWork.SaveChangesAsync(cancellationToken);
    }
}

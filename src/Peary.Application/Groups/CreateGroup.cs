using Peary.Application.Common;
using Peary.Application.Users;
using Peary.Domain.Groups;

namespace Peary.Application.Groups;

public sealed record CreateGroupRequest(string? Name, string? TimeZone);

/// <summary><c>POST /api/groups</c>: the caller becomes the new group's first admin.</summary>
public sealed class CreateGroupHandler(
    CurrentUserProvisioner provisioner,
    IGroupRepository groups,
    GroupResponseBuilder responses,
    IUnitOfWork unitOfWork,
    TimeProvider time)
{
    public async Task<GroupResponse> HandleAsync(CreateGroupRequest request, CancellationToken cancellationToken)
    {
        new Validation().CheckName(request.Name).CheckTimeZone(request.TimeZone).ThrowIfInvalid();

        var me = await provisioner.EnsureAsync(cancellationToken);
        var group = Group.Create(request.Name!, request.TimeZone!, me.Id, time.UtcNow());
        groups.Add(group);
        await unitOfWork.SaveChangesAsync(cancellationToken);

        return await responses.BuildAsync(group, me.Id, cancellationToken);
    }
}

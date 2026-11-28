using Peary.Application.Common;

namespace Peary.Application.Groups;

/// <summary>Only the fields that change; a missing (or null) field is left as it is.</summary>
public sealed record ChangeGroupRequest(string? Name, string? TimeZone);

/// <summary><c>PATCH /api/groups/{groupId}</c> (admin): rename the group or change its time zone.</summary>
public sealed class ChangeGroupHandler(
    GroupContext context, IGroupRepository groups, GroupResponseBuilder responses, IUnitOfWork unitOfWork)
{
    public async Task<GroupResponse> HandleAsync(ChangeGroupRequest request, CancellationToken cancellationToken)
    {
        var validation = new Validation();
        if (request.Name is not null)
        {
            validation.CheckName(request.Name);
        }
        if (request.TimeZone is not null)
        {
            validation.CheckTimeZone(request.TimeZone);
        }
        validation.ThrowIfInvalid();

        var group = await groups.GetAsync(context.GroupId, cancellationToken)
            ?? throw new NotFoundException($"Group {context.GroupId} was not found.");

        if (request.Name is not null)
        {
            group.Rename(request.Name);
        }
        if (request.TimeZone is not null)
        {
            group.ChangeTimeZone(request.TimeZone);
        }
        await unitOfWork.SaveChangesAsync(cancellationToken);

        return await responses.BuildAsync(group, context.UserId, cancellationToken);
    }
}

using Peary.Application.Attachments;
using Peary.Application.Common;
using Peary.Domain.Errands;

namespace Peary.Application.Errands;

/// <summary>The errand object of the contract.</summary>
public sealed record ErrandResponse(
    Guid ErrandId,
    string Title,
    string Category,
    string? Notes,
    ErrandPersonResponse? Assignee,
    string Date,
    string? StartTime,
    string? EndTime,
    string? Location,
    string Recurrence,
    string Reminder,
    int AttachmentCount,
    string Status,
    DateTime? CompletedAt,
    ErrandPersonResponse? CompletedBy,
    ErrandPersonResponse? CreatedBy,
    DateTime CreatedAt,
    DateTime UpdatedAt);

/// <summary>
/// Someone on an errand. A user who left the group keeps their name here; a deleted account is <c>null</c> instead
/// (ADR 0007).
/// </summary>
public sealed record ErrandPersonResponse(Guid UserId, string? Name);

public sealed record ErrandListResponse(IReadOnlyList<ErrandResponse> Items, string? NextCursor);

public sealed record CompleteErrandResponse(ErrandResponse Completed, ErrandResponse? Next);

/// <summary>Builds errand objects, looking up the names of everyone on them in one query.</summary>
public sealed class ErrandResponseBuilder(IUserRepository users, IAttachmentRepository attachments)
{
    public async Task<ErrandResponse> BuildAsync(Errand errand, CancellationToken cancellationToken) =>
        (await BuildAsync([errand], cancellationToken))[0];

    public async Task<IReadOnlyList<ErrandResponse>> BuildAsync(
        IReadOnlyList<Errand> errands, CancellationToken cancellationToken)
    {
        if (errands.Count == 0)
        {
            return [];
        }

        var people = errands
            .SelectMany(t => new[] { t.AssigneeId, t.CompletedById, t.CreatedById })
            .OfType<Guid>()
            .ToHashSet();
        var names = await users.GetNamesAsync(people, cancellationToken);
        var counts = await attachments.CountByErrandIdsAsync(
            errands[0].GroupId, [.. errands.Select(t => t.Id)], cancellationToken);

        ErrandPersonResponse Person(Guid userId) => new(userId, names.GetValueOrDefault(userId));

        return
        [
            .. errands.Select(t => new ErrandResponse(
                t.Id,
                t.Title,
                ErrandContract.ToContract(t.Category),
                t.Notes,
                t.AssigneeId is { } assignee ? Person(assignee) : null,
                ErrandContract.Format(t.Date),
                t.StartTime is { } start ? ErrandContract.Format(start) : null,
                t.EndTime is { } end ? ErrandContract.Format(end) : null,
                t.Location,
                ErrandContract.ToContract(t.Recurrence),
                ErrandContract.ToContract(t.Reminder),
                counts.GetValueOrDefault(t.Id),
                ErrandContract.ToContract(t.Status),
                t.CompletedAt,
                t.CompletedById is { } completedBy ? Person(completedBy) : null,
                t.CreatedById is { } createdBy ? Person(createdBy) : null,
                t.CreatedAt,
                t.UpdatedAt)),
        ];
    }
}

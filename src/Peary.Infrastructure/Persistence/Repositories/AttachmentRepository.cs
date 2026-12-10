using Microsoft.EntityFrameworkCore;
using Peary.Application.Attachments;
using Peary.Domain.Errands;

namespace Peary.Infrastructure.Persistence.Repositories;

internal sealed class AttachmentRepository(PearyDbContext db) : IAttachmentRepository
{
    public async Task<IReadOnlyList<ErrandAttachment>> ListForErrandAsync(
        Guid groupId, Guid errandId, CancellationToken cancellationToken) =>
        await db.ErrandAttachments
            .AsNoTracking()
            .Where(a => a.GroupId == groupId && a.ErrandId == errandId)
            .OrderBy(a => a.UploadedAt)
            .ThenBy(a => a.Id)
            .ToListAsync(cancellationToken);

    public Task<ErrandAttachment?> FindAsync(
        Guid groupId, Guid errandId, Guid attachmentId, CancellationToken cancellationToken) =>
        db.ErrandAttachments.SingleOrDefaultAsync(
            a => a.GroupId == groupId && a.ErrandId == errandId && a.Id == attachmentId,
            cancellationToken);

    public Task<int> CountForErrandAsync(
        Guid groupId, Guid errandId, CancellationToken cancellationToken) =>
        db.ErrandAttachments.CountAsync(
            a => a.GroupId == groupId && a.ErrandId == errandId,
            cancellationToken);

    public async Task<IReadOnlyDictionary<Guid, int>> CountByErrandIdsAsync(
        Guid groupId, IReadOnlyCollection<Guid> errandIds, CancellationToken cancellationToken)
    {
        if (errandIds.Count == 0)
        {
            return new Dictionary<Guid, int>();
        }

        return await db.ErrandAttachments
            .AsNoTracking()
            .Where(a => a.GroupId == groupId && errandIds.Contains(a.ErrandId))
            .GroupBy(a => a.ErrandId)
            .Select(g => new { g.Key, Count = g.Count() })
            .ToDictionaryAsync(x => x.Key, x => x.Count, cancellationToken);
    }

    public async Task<IReadOnlySet<Guid>> FindExistingIdsAsync(
        IReadOnlyCollection<Guid> attachmentIds, CancellationToken cancellationToken)
    {
        if (attachmentIds.Count == 0)
        {
            return new HashSet<Guid>();
        }

        var existing = await db.ErrandAttachments
            .AsNoTracking()
            .Where(a => attachmentIds.Contains(a.Id))
            .Select(a => a.Id)
            .ToListAsync(cancellationToken);

        return existing.ToHashSet();
    }

    public void Add(ErrandAttachment attachment) => db.ErrandAttachments.Add(attachment);

    public void Remove(ErrandAttachment attachment) => db.ErrandAttachments.Remove(attachment);
}

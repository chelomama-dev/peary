using Microsoft.EntityFrameworkCore;
using Peary.Application.Attachments;
using Peary.Domain.Tasks;

namespace Peary.Infrastructure.Persistence.Repositories;

internal sealed class AttachmentRepository(PearyDbContext db) : IAttachmentRepository
{
    public async Task<IReadOnlyList<TaskAttachment>> ListForTaskAsync(
        Guid groupId, Guid taskId, CancellationToken cancellationToken) =>
        await db.TaskAttachments
            .AsNoTracking()
            .Where(a => a.GroupId == groupId && a.TaskId == taskId)
            .OrderBy(a => a.UploadedAt)
            .ThenBy(a => a.Id)
            .ToListAsync(cancellationToken);

    public Task<TaskAttachment?> FindAsync(
        Guid groupId, Guid taskId, Guid attachmentId, CancellationToken cancellationToken) =>
        db.TaskAttachments.SingleOrDefaultAsync(
            a => a.GroupId == groupId && a.TaskId == taskId && a.Id == attachmentId,
            cancellationToken);

    public Task<int> CountForTaskAsync(
        Guid groupId, Guid taskId, CancellationToken cancellationToken) =>
        db.TaskAttachments.CountAsync(
            a => a.GroupId == groupId && a.TaskId == taskId,
            cancellationToken);

    public async Task<IReadOnlyDictionary<Guid, int>> CountByTaskIdsAsync(
        Guid groupId, IReadOnlyCollection<Guid> taskIds, CancellationToken cancellationToken)
    {
        if (taskIds.Count == 0)
        {
            return new Dictionary<Guid, int>();
        }

        return await db.TaskAttachments
            .AsNoTracking()
            .Where(a => a.GroupId == groupId && taskIds.Contains(a.TaskId))
            .GroupBy(a => a.TaskId)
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

        var existing = await db.TaskAttachments
            .AsNoTracking()
            .Where(a => attachmentIds.Contains(a.Id))
            .Select(a => a.Id)
            .ToListAsync(cancellationToken);

        return existing.ToHashSet();
    }

    public void Add(TaskAttachment attachment) => db.TaskAttachments.Add(attachment);

    public void Remove(TaskAttachment attachment) => db.TaskAttachments.Remove(attachment);
}

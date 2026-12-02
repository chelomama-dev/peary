using Peary.Domain.Tasks;

namespace Peary.Application.Attachments;

public interface IAttachmentRepository
{
    /// <summary>Oldest first.</summary>
    Task<IReadOnlyList<TaskAttachment>> ListForTaskAsync(
        Guid groupId, Guid taskId, CancellationToken cancellationToken);

    Task<TaskAttachment?> FindAsync(
        Guid groupId, Guid taskId, Guid attachmentId, CancellationToken cancellationToken);

    Task<int> CountForTaskAsync(
        Guid groupId, Guid taskId, CancellationToken cancellationToken);

    Task<IReadOnlyDictionary<Guid, int>> CountByTaskIdsAsync(
        Guid groupId, IReadOnlyCollection<Guid> taskIds, CancellationToken cancellationToken);

    Task<IReadOnlySet<Guid>> FindExistingIdsAsync(
        IReadOnlyCollection<Guid> attachmentIds, CancellationToken cancellationToken);

    void Add(TaskAttachment attachment);

    void Remove(TaskAttachment attachment);
}

public interface IAttachmentStorage
{
    Task UploadAsync(string blobName, Stream content, string contentType, CancellationToken cancellationToken);

    Task<Stream?> OpenReadAsync(string blobName, CancellationToken cancellationToken);

    Task DeleteIfExistsAsync(string blobName, CancellationToken cancellationToken);

    IAsyncEnumerable<string> ListBlobsOlderThanAsync(DateTime cutoffUtc, CancellationToken cancellationToken);
}

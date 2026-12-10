using Peary.Domain.Errands;

namespace Peary.Application.Attachments;

public interface IAttachmentRepository
{
    /// <summary>Oldest first.</summary>
    Task<IReadOnlyList<ErrandAttachment>> ListForErrandAsync(
        Guid groupId, Guid errandId, CancellationToken cancellationToken);

    Task<ErrandAttachment?> FindAsync(
        Guid groupId, Guid errandId, Guid attachmentId, CancellationToken cancellationToken);

    Task<int> CountForErrandAsync(
        Guid groupId, Guid errandId, CancellationToken cancellationToken);

    Task<IReadOnlyDictionary<Guid, int>> CountByErrandIdsAsync(
        Guid groupId, IReadOnlyCollection<Guid> errandIds, CancellationToken cancellationToken);

    Task<IReadOnlySet<Guid>> FindExistingIdsAsync(
        IReadOnlyCollection<Guid> attachmentIds, CancellationToken cancellationToken);

    void Add(ErrandAttachment attachment);

    void Remove(ErrandAttachment attachment);
}

public interface IAttachmentStorage
{
    Task UploadAsync(string blobName, Stream content, string contentType, CancellationToken cancellationToken);

    Task<Stream?> OpenReadAsync(string blobName, CancellationToken cancellationToken);

    Task DeleteIfExistsAsync(string blobName, CancellationToken cancellationToken);

    IAsyncEnumerable<string> ListBlobsOlderThanAsync(DateTime cutoffUtc, CancellationToken cancellationToken);
}

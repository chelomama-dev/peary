using System.Runtime.CompilerServices;
using Azure;
using Azure.Storage;
using Azure.Storage.Blobs;
using Azure.Storage.Blobs.Models;
using Peary.Application.Attachments;

namespace Peary.Infrastructure.Attachments;

/// <summary>
/// Private Azure Blob Storage container for task attachments (ADR 0006). No public access, no SAS.
/// </summary>
internal sealed class BlobAttachmentStorage(BlobContainerClient container) : IAttachmentStorage
{
    public const string ContainerName = "attachments";

    // An upload's length isn't known, so the SDK reads a piece before sending it: 8 MiB with its defaults, kept in
    // memory for every upload. One piece of this size at a time; a smaller file still takes a single request
    private const int PieceBytes = 1024 * 1024;

    private volatile bool _containerEnsured;

    public async Task UploadAsync(
        string blobName, Stream content, string contentType, CancellationToken cancellationToken)
    {
        await EnsureContainerAsync(cancellationToken);
        var blob = container.GetBlobClient(blobName);
        await blob.UploadAsync(
            content,
            new BlobUploadOptions
            {
                HttpHeaders = new BlobHttpHeaders { ContentType = contentType },
                TransferOptions = new StorageTransferOptions
                {
                    InitialTransferSize = PieceBytes,
                    MaximumTransferSize = PieceBytes,
                    MaximumConcurrency = 1,
                },
            },
            cancellationToken);
    }

    public async Task<Stream?> OpenReadAsync(string blobName, CancellationToken cancellationToken)
    {
        await EnsureContainerAsync(cancellationToken);
        var blob = container.GetBlobClient(blobName);
        try
        {
            // The response itself, read as it arrives (OpenReadAsync would fill a 4 MiB buffer for each download)
            var download = await blob.DownloadStreamingAsync(cancellationToken: cancellationToken);
            return download.Value.Content;
        }
        catch (RequestFailedException exception) when (exception.Status == 404)
        {
            return null;
        }
    }

    public async Task DeleteIfExistsAsync(string blobName, CancellationToken cancellationToken)
    {
        await EnsureContainerAsync(cancellationToken);
        await container.GetBlobClient(blobName).DeleteIfExistsAsync(
            DeleteSnapshotsOption.IncludeSnapshots, cancellationToken: cancellationToken);
    }

    public async IAsyncEnumerable<string> ListBlobsOlderThanAsync(
        DateTime cutoffUtc, [EnumeratorCancellation] CancellationToken cancellationToken)
    {
        await EnsureContainerAsync(cancellationToken);
        await foreach (var item in container.GetBlobsAsync(cancellationToken: cancellationToken))
        {
            var lastModified = item.Properties.LastModified?.UtcDateTime;
            if (lastModified is not null && lastModified <= cutoffUtc)
            {
                yield return item.Name;
            }
        }
    }

    private async Task EnsureContainerAsync(CancellationToken cancellationToken)
    {
        if (_containerEnsured)
        {
            return;
        }

        try
        {
            await container.CreateIfNotExistsAsync(PublicAccessType.None, cancellationToken: cancellationToken);
            _containerEnsured = true;
        }
        catch (RequestFailedException exception) when (exception.Status is 403 or 409)
        {
            // In Azure the container is created by Bicep and the managed identity may only have data-plane roles.
            _containerEnsured = true;
        }
    }
}

using Microsoft.Extensions.Logging;
using Peary.Application.Common;
using Peary.Application.Groups;
using Peary.Application.Errands;
using Peary.Domain.Common;
using Peary.Domain.Errands;

namespace Peary.Application.Attachments;

public sealed class ListAttachmentsHandler(
    GroupContext context,
    IErrandRepository errands,
    IAttachmentRepository attachments,
    IUserRepository users)
{
    public async Task<AttachmentListResponse> HandleAsync(Guid errandId, CancellationToken cancellationToken)
    {
        var errand = await errands.ReadAsync(context.GroupId, errandId, cancellationToken)
            ?? throw new NotFoundException("Errand not found.");

        var items = await attachments.ListForErrandAsync(errand.GroupId, errand.Id, cancellationToken);
        var uploaderIds = items.Select(a => a.UploadedById).OfType<Guid>().ToHashSet();
        var names = await users.GetNamesAsync(uploaderIds, cancellationToken);

        return new AttachmentListResponse(
        [
            .. items.Select(a => new AttachmentResponse(
                a.Id,
                a.FileName,
                a.ContentType,
                a.SizeBytes,
                a.UploadedById is { } uploadedBy
                    ? new ErrandPersonResponse(uploadedBy, names.GetValueOrDefault(uploadedBy))
                    : null,
                a.UploadedAt)),
        ]);
    }
}

public sealed class UploadAttachmentHandler(
    GroupContext context,
    IErrandRepository errands,
    IAttachmentRepository attachments,
    IAttachmentStorage storage,
    IUserRepository users,
    IUnitOfWork unitOfWork,
    TimeProvider time,
    ILogger<UploadAttachmentHandler> logger)
{
    private const int SniffLength = 12;

    public async Task<AttachmentResponse> HandleAsync(
        Guid errandId,
        string? rawFileName,
        Stream content,
        CancellationToken cancellationToken)
    {
        var errand = await errands.GetAsync(context.GroupId, errandId, cancellationToken)
            ?? throw new NotFoundException("Errand not found.");

        var existingCount = await attachments.CountForErrandAsync(errand.GroupId, errand.Id, cancellationToken);
        if (existingCount >= ErrandAttachment.MaxPerErrand)
        {
            throw new DomainException($"El recado ya tiene el máximo de {ErrandAttachment.MaxPerErrand} adjuntos.");
        }

        var header = new byte[SniffLength];
        var headerRead = await ReadHeaderAsync(content, header, cancellationToken);
        if (headerRead == 0)
        {
            throw new ValidationException("file", "The file is empty.");
        }

        var contentType = ErrandAttachment.DetectContentType(header.AsSpan(0, headerRead))
            ?? throw new ValidationException("file", "Only JPEG, PNG, WebP and PDF files are allowed.");

        var attachmentId = Guid.NewGuid();
        var blobName = ErrandAttachment.FormatBlobName(errand.GroupId, attachmentId);
        await using var bounded = new PrefixedBoundedStream(header, headerRead, content, ErrandAttachment.MaxSizeBytes);

        try
        {
            await storage.UploadAsync(blobName, bounded, contentType, cancellationToken);
        }
        catch
        {
            await BestEffortDeleteBlobAsync(blobName);
            throw;
        }

        var uploadedAt = time.UtcNow();
        var attachment = ErrandAttachment.Create(
            attachmentId,
            errand.GroupId,
            errand.Id,
            rawFileName,
            contentType,
            bounded.TotalBytesRead,
            context.UserId,
            uploadedAt);

        // Retry the save here: ConflictRetry would run the whole request again, and its body can't be read twice.
        // Uploads to the same errand take turns on its version, one winner at a time, and each lost attempt means another
        // save got in first. So losing once per attachment that fits, plus one try, always ends in a saved row or in
        // a full errand, however many upload at once: no waiting needed.
        const int maxSaveAttempts = ErrandAttachment.MaxPerErrand + 1;
        for (var attempt = 1; ; attempt++)
        {
            attachments.Add(attachment);
            try
            {
                await unitOfWork.SaveChangesAsync(cancellationToken);
                break;
            }
            catch (SaveConflictException exception)
            {
                unitOfWork.DiscardChanges();
                var reloadedErrand = await errands.GetAsync(context.GroupId, errandId, cancellationToken);
                if (reloadedErrand is null)
                {
                    await BestEffortDeleteBlobAsync(blobName);
                    throw new NotFoundException("Errand not found.");
                }

                var currentCount = await attachments.CountForErrandAsync(reloadedErrand.GroupId, reloadedErrand.Id, cancellationToken);
                if (currentCount >= ErrandAttachment.MaxPerErrand)
                {
                    await BestEffortDeleteBlobAsync(blobName);
                    throw new DomainException($"El recado ya tiene el máximo de {ErrandAttachment.MaxPerErrand} adjuntos.");
                }

                if (attempt >= maxSaveAttempts)
                {
                    await BestEffortDeleteBlobAsync(blobName);
                    throw new ConflictException(ConflictRetry.Detail, exception);
                }
            }
            catch
            {
                await BestEffortDeleteBlobAsync(blobName);
                throw;
            }
        }

        var names = await users.GetNamesAsync([context.UserId], cancellationToken);
        return new AttachmentResponse(
            attachment.Id,
            attachment.FileName,
            attachment.ContentType,
            attachment.SizeBytes,
            new ErrandPersonResponse(context.UserId, names.GetValueOrDefault(context.UserId)),
            attachment.UploadedAt);
    }

    private static async Task<int> ReadHeaderAsync(Stream stream, byte[] buffer, CancellationToken cancellationToken)
    {
        var total = 0;
        while (total < buffer.Length)
        {
            var read = await stream.ReadAsync(buffer.AsMemory(total, buffer.Length - total), cancellationToken);
            if (read == 0)
            {
                break;
            }

            total += read;
        }

        return total;
    }

    private async Task BestEffortDeleteBlobAsync(string blobName)
    {
        try
        {
            await storage.DeleteIfExistsAsync(blobName, CancellationToken.None);
        }
        catch (Exception exception)
        {
            logger.LogWarning(
                "Could not clean up blob after failed attachment upload: {ErrorType}.",
                exception.GetType().Name);
        }
    }
}

public sealed class DownloadAttachmentHandler(
    GroupContext context,
    IAttachmentRepository attachments,
    IAttachmentStorage storage)
{
    public async Task<AttachmentDownload> HandleAsync(
        Guid errandId, Guid attachmentId, CancellationToken cancellationToken)
    {
        var attachment = await attachments.FindAsync(context.GroupId, errandId, attachmentId, cancellationToken)
            ?? throw new NotFoundException("Attachment not found.");

        var stream = await storage.OpenReadAsync(attachment.BlobName, cancellationToken)
            ?? throw new NotFoundException("Attachment content not found.");

        return new AttachmentDownload(attachment.FileName, attachment.ContentType, attachment.SizeBytes, stream);
    }
}

public sealed class DeleteAttachmentHandler(
    GroupContext context,
    IAttachmentRepository attachments,
    IAttachmentStorage storage,
    IUnitOfWork unitOfWork,
    ILogger<DeleteAttachmentHandler> logger)
{
    public async Task HandleAsync(Guid errandId, Guid attachmentId, CancellationToken cancellationToken)
    {
        var attachment = await attachments.FindAsync(context.GroupId, errandId, attachmentId, cancellationToken)
            ?? throw new NotFoundException("Attachment not found.");

        attachments.Remove(attachment);
        await unitOfWork.SaveChangesAsync(cancellationToken);

        // Best effort after the row is gone: the orphan sweeper covers any blob left behind (ADR 0006)
        try
        {
            await storage.DeleteIfExistsAsync(attachment.BlobName, CancellationToken.None);
        }
        catch (Exception exception)
        {
            logger.LogWarning(
                "Deleting attachment blob failed; the orphan sweeper will retry ({ErrorType}).",
                exception.GetType().Name);
        }
    }
}

public sealed class SweepOrphanBlobsHandler(
    IAttachmentRepository attachments,
    IAttachmentStorage storage,
    TimeProvider time,
    ILogger<SweepOrphanBlobsHandler> logger)
{
    public static readonly TimeSpan OrphanAge = TimeSpan.FromHours(1);
    private const int BatchSize = 200;

    public async Task<int> HandleAsync(CancellationToken cancellationToken)
    {
        var cutoff = time.UtcNow() - OrphanAge;
        var batch = new List<(string BlobName, Guid AttachmentId)>(BatchSize);
        var deleted = 0;

        await foreach (var blobName in storage.ListBlobsOlderThanAsync(cutoff, cancellationToken))
        {
            if (!ErrandAttachment.TryParseBlobName(blobName, out _, out var attachmentId))
            {
                continue;
            }

            batch.Add((blobName, attachmentId));
            if (batch.Count >= BatchSize)
            {
                deleted += await SweepBatchAsync(batch, cancellationToken);
                batch.Clear();
            }
        }

        if (batch.Count > 0)
        {
            deleted += await SweepBatchAsync(batch, cancellationToken);
        }

        return deleted;
    }

    private async Task<int> SweepBatchAsync(
        List<(string BlobName, Guid AttachmentId)> batch, CancellationToken cancellationToken)
    {
        var existing = await attachments.FindExistingIdsAsync([.. batch.Select(b => b.AttachmentId)], cancellationToken);
        var deleted = 0;
        foreach (var (blobName, attachmentId) in batch)
        {
            if (existing.Contains(attachmentId))
            {
                continue;
            }

            try
            {
                await storage.DeleteIfExistsAsync(blobName, cancellationToken);
                deleted++;
            }
            catch (Exception exception)
            {
                logger.LogWarning(
                    "Could not delete orphan blob: {ErrorType}.",
                    exception.GetType().Name);
            }
        }

        return deleted;
    }
}

/// <summary>
/// Replays the sniffed header bytes and then streams the rest of the upload without buffering the file in memory,
/// failing with <see cref="PayloadTooLargeException"/> as soon as more than <paramref name="maxBytes"/> are read.
/// </summary>
internal sealed class PrefixedBoundedStream(
    byte[] prefix,
    int prefixLength,
    Stream inner,
    long maxBytes) : Stream
{
    private int _prefixOffset;

    public long TotalBytesRead { get; private set; }

    public override bool CanRead => true;
    public override bool CanSeek => false;
    public override bool CanWrite => false;
    public override long Length => throw new NotSupportedException();
    public override long Position
    {
        get => TotalBytesRead;
        set => throw new NotSupportedException();
    }

    public override int Read(byte[] buffer, int offset, int count) =>
        Read(buffer.AsSpan(offset, count));

    public override int Read(Span<byte> buffer)
    {
        if (buffer.IsEmpty)
        {
            return 0;
        }

        if (_prefixOffset < prefixLength)
        {
            var toCopy = Math.Min(buffer.Length, prefixLength - _prefixOffset);
            prefix.AsSpan(_prefixOffset, toCopy).CopyTo(buffer);
            _prefixOffset += toCopy;
            AdvanceAndCheckLimit(toCopy);
            return toCopy;
        }

        var read = inner.Read(buffer);
        AdvanceAndCheckLimit(read);
        return read;
    }

    public override async ValueTask<int> ReadAsync(
        Memory<byte> buffer, CancellationToken cancellationToken = default)
    {
        if (buffer.IsEmpty)
        {
            return 0;
        }

        if (_prefixOffset < prefixLength)
        {
            var toCopy = Math.Min(buffer.Length, prefixLength - _prefixOffset);
            prefix.AsSpan(_prefixOffset, toCopy).CopyTo(buffer.Span);
            _prefixOffset += toCopy;
            AdvanceAndCheckLimit(toCopy);
            return toCopy;
        }

        var read = await inner.ReadAsync(buffer, cancellationToken);
        AdvanceAndCheckLimit(read);
        return read;
    }

    public override Task<int> ReadAsync(
        byte[] buffer, int offset, int count, CancellationToken cancellationToken) =>
        ReadAsync(buffer.AsMemory(offset, count), cancellationToken).AsTask();

    private void AdvanceAndCheckLimit(int bytesRead)
    {
        TotalBytesRead += bytesRead;
        if (TotalBytesRead > maxBytes)
        {
            throw new PayloadTooLargeException("El archivo supera el límite de 10 MB.");
        }
    }

    public override void Flush() => throw new NotSupportedException();
    public override long Seek(long offset, SeekOrigin origin) => throw new NotSupportedException();
    public override void SetLength(long value) => throw new NotSupportedException();
    public override void Write(byte[] buffer, int offset, int count) => throw new NotSupportedException();
}

using Peary.Application.Tasks;

namespace Peary.Application.Attachments;

/// <summary>The attachment object of docs/api.md ("Attachments").</summary>
public sealed record AttachmentResponse(
    Guid AttachmentId,
    string FileName,
    string ContentType,
    long SizeBytes,
    TaskPersonResponse UploadedBy,
    DateTime UploadedAt);

public sealed record AttachmentListResponse(IReadOnlyList<AttachmentResponse> Items);

public sealed record AttachmentDownload(
    string FileName,
    string ContentType,
    long SizeBytes,
    Stream Content);

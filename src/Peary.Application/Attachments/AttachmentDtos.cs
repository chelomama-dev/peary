using Peary.Application.Errands;

namespace Peary.Application.Attachments;

/// <summary>The attachment object of docs/api.md ("Attachments").</summary>
public sealed record AttachmentResponse(
    Guid AttachmentId,
    string FileName,
    string ContentType,
    long SizeBytes,
    /// <summary>Null once the uploader's account was deleted (ADR 0007).</summary>
    ErrandPersonResponse? UploadedBy,
    DateTime UploadedAt);

public sealed record AttachmentListResponse(IReadOnlyList<AttachmentResponse> Items);

public sealed record AttachmentDownload(
    string FileName,
    string ContentType,
    long SizeBytes,
    Stream Content);

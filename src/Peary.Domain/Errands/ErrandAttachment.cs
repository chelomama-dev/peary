using Peary.Domain.Common;

namespace Peary.Domain.Errands;

/// <summary>
/// A photo or PDF attached to an errand (ADR 0006). Its bytes live in private Blob Storage under
/// <see cref="BlobName"/>, never under the original file name.
/// </summary>
public sealed class ErrandAttachment
{
    public const int MaxSizeBytes = 10 * 1024 * 1024;
    public const int MaxPerErrand = 10;
    public const int MaxFileNameLength = 200;

    private static readonly byte[] PngSignature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

    public Guid Id { get; private set; }

    public Guid GroupId { get; private set; }

    public Guid ErrandId { get; private set; }

    public string FileName { get; private set; } = string.Empty;

    public string ContentType { get; private set; } = string.Empty;

    public long SizeBytes { get; private set; }

    /// <summary>Null once the uploader's account was deleted (ADR 0007).</summary>
    public Guid? UploadedById { get; private set; }

    public DateTime UploadedAt { get; private set; }

    public string BlobName => FormatBlobName(GroupId, Id);

    private ErrandAttachment()
    {
    }

    public static ErrandAttachment Create(
        Guid id,
        Guid groupId,
        Guid errandId,
        string? rawFileName,
        string contentType,
        long sizeBytes,
        Guid uploadedById,
        DateTime uploadedAt)
    {
        if (sizeBytes is < 1 or > MaxSizeBytes)
        {
            throw new DomainException($"El tamaño del archivo debe estar entre 1 byte y {MaxSizeBytes} bytes.");
        }

        if (ExtensionFor(contentType) is null)
        {
            throw new DomainException("Tipo de archivo no permitido.");
        }

        return new ErrandAttachment
        {
            Id = id,
            GroupId = groupId,
            ErrandId = errandId,
            FileName = SanitizeFileName(rawFileName, contentType),
            ContentType = contentType,
            SizeBytes = sizeBytes,
            UploadedById = uploadedById,
            UploadedAt = uploadedAt,
        };
    }

    public static string FormatBlobName(Guid groupId, Guid attachmentId) => $"{groupId:D}/{attachmentId:D}";

    public static bool TryParseBlobName(string blobName, out Guid groupId, out Guid attachmentId)
    {
        groupId = Guid.Empty;
        attachmentId = Guid.Empty;
        var slash = blobName.IndexOf('/');
        if (slash <= 0 || slash == blobName.Length - 1 || blobName.IndexOf('/', slash + 1) >= 0)
        {
            return false;
        }

        return Guid.TryParseExact(blobName.AsSpan(0, slash), "D", out groupId)
            && Guid.TryParseExact(blobName.AsSpan(slash + 1), "D", out attachmentId);
    }

    /// <summary>
    /// Detects the media type from the file's magic bytes, never from its name or the client's Content-Type.
    /// Needs at least 12 bytes when available.
    /// </summary>
    public static string? DetectContentType(ReadOnlySpan<byte> header)
    {
        if (header.Length >= 3 && header[0] == 0xFF && header[1] == 0xD8 && header[2] == 0xFF)
        {
            return "image/jpeg";
        }

        if (header.Length >= 8 && header[..8].SequenceEqual(PngSignature))
        {
            return "image/png";
        }

        if (header.Length >= 12
            && header[..4].SequenceEqual("RIFF"u8)
            && header[8..12].SequenceEqual("WEBP"u8))
        {
            return "image/webp";
        }

        if (header.Length >= 5 && header[..5].SequenceEqual("%PDF-"u8))
        {
            return "application/pdf";
        }

        return null;
    }

    /// <summary>
    /// The name to keep and show (docs/api.md, "Attachments"): never a path, nothing invisible that changes how it
    /// reads, and <c>adjunto</c> plus the type's extension when that leaves nothing but dots.
    /// </summary>
    public static string SanitizeFileName(string? rawName, string contentType)
    {
        var raw = rawName ?? string.Empty;
        var leaf = raw[(raw.LastIndexOfAny(['/', '\\']) + 1)..];
        var cleaned = new string([.. leaf.Where(c => !char.IsControl(c) && !IsDirectionControl(c))]).Trim();
        var name = cleaned.Length <= MaxFileNameLength ? cleaned : Shorten(cleaned);

        return name.All(c => c == '.' || char.IsWhiteSpace(c))
            ? $"adjunto{ExtensionFor(contentType)}"
            : name;
    }

    // Embeddings, overrides and isolates: "fdp.exe" after a right-to-left override reads as "exe.pdf"
    private static bool IsDirectionControl(char c) => c is (>= '\u202A' and <= '\u202E') or (>= '\u2066' and <= '\u2069');

    /// <summary>Cuts a long name to <see cref="MaxFileNameLength"/>, keeping its extension.</summary>
    private static string Shorten(string name)
    {
        var dot = name.LastIndexOf('.');
        var extension = dot > 0 && dot < name.Length - 1 && name.Length - dot < MaxFileNameLength
            ? name[dot..]
            : string.Empty;
        var length = MaxFileNameLength - extension.Length;
        // Not between the two halves of a character such as an emoji
        if (char.IsHighSurrogate(name[length - 1]))
        {
            length--;
        }

        return name[..length] + extension;
    }

    private static string? ExtensionFor(string contentType) => contentType switch
    {
        "image/jpeg" => ".jpg",
        "image/png" => ".png",
        "image/webp" => ".webp",
        "application/pdf" => ".pdf",
        _ => null,
    };
}

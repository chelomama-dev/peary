using Peary.Domain.Common;
using Peary.Domain.Tasks;

namespace Peary.UnitTests.Domain;

public sealed class TaskAttachmentTests
{
    [Fact]
    public void DetectContentType_RecognisesJpegPngWebpAndPdfByMagicBytes()
    {
        Assert.Equal("image/jpeg", TaskAttachment.DetectContentType([0xFF, 0xD8, 0xFF, 0xE0]));
        Assert.Equal("image/png", TaskAttachment.DetectContentType([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]));
        Assert.Equal("image/webp", TaskAttachment.DetectContentType("RIFF\x00\x00\x00\x00WEBP"u8));
        Assert.Equal("application/pdf", TaskAttachment.DetectContentType("%PDF-1.7\n"u8));
    }

    [Fact]
    public void DetectContentType_RejectsUnknownOrShortBytes()
    {
        Assert.Null(TaskAttachment.DetectContentType([]));
        Assert.Null(TaskAttachment.DetectContentType([0xFF, 0xD8]));
        Assert.Null(TaskAttachment.DetectContentType("<html>not an image</html>"u8));
        Assert.Null(TaskAttachment.DetectContentType("RIFF\x00\x00\x00\x00AVI "u8));
    }

    [Fact]
    public void SanitizeFileName_StripsPathsControlCharsTruncatesPreservingExtensionAndFallsBack()
    {
        Assert.Equal("volante.pdf", TaskAttachment.SanitizeFileName("../../secret/volante.pdf", "application/pdf"));
        Assert.Equal("foto.jpg", TaskAttachment.SanitizeFileName(@"C:\Users\Ana\foto.jpg", "image/jpeg"));
        Assert.Equal("receta.png", TaskAttachment.SanitizeFileName("re\rceta\n\t.png", "image/png"));
        Assert.Equal("adjunto.pdf", TaskAttachment.SanitizeFileName("   \r\n  ", "application/pdf"));
        Assert.Equal("adjunto.jpg", TaskAttachment.SanitizeFileName(null, "image/jpeg"));

        var longName = new string('a', 250) + ".pdf";
        var truncated = TaskAttachment.SanitizeFileName(longName, "application/pdf");
        Assert.Equal(TaskAttachment.MaxFileNameLength, truncated.Length);
        Assert.EndsWith(".pdf", truncated);
    }

    // Not PDF without the dash: "%PDF" alone is any text that starts like one
    [Fact]
    public void DetectContentType_NeedsTheWholePdfSignature()
    {
        Assert.Null(TaskAttachment.DetectContentType("%PDF_1.7\n"u8));
        Assert.Null(TaskAttachment.DetectContentType("%PDF"u8));
    }

    // Not blank to string.IsNullOrWhiteSpace, but nothing left once cleaned: the name still needs its extension
    [Theory]
    [InlineData("\u0001\u0002\u007f")]
    [InlineData("fotos/")]
    [InlineData("a\\\u0001")]
    public void SanitizeFileName_WithNothingLeftAfterCleaning_FallsBackWithTheTypesExtension(string name)
    {
        Assert.Equal("adjunto.pdf", TaskAttachment.SanitizeFileName(name, "application/pdf"));
    }

    [Fact]
    public void BlobName_RoundTripsGroupAndAttachmentIds()
    {
        var groupId = Guid.NewGuid();
        var attachmentId = Guid.NewGuid();
        var blobName = TaskAttachment.FormatBlobName(groupId, attachmentId);

        Assert.True(TaskAttachment.TryParseBlobName(blobName, out var parsedGroup, out var parsedAttachment));
        Assert.Equal(groupId, parsedGroup);
        Assert.Equal(attachmentId, parsedAttachment);
        Assert.False(TaskAttachment.TryParseBlobName("not-a-guid/also-not", out _, out _));
        Assert.False(TaskAttachment.TryParseBlobName($"{groupId:D}/{attachmentId:D}/extra", out _, out _));
    }

    [Theory]
    [InlineData(0)]
    [InlineData(TaskAttachment.MaxSizeBytes + 1)]
    public void Create_RejectsOutOfRangeSizes(long size)
    {
        Assert.Throws<DomainException>(() => TaskAttachment.Create(
            Guid.NewGuid(),
            Guid.NewGuid(),
            Guid.NewGuid(),
            "doc.pdf",
            "application/pdf",
            size,
            Guid.NewGuid(),
            DateTime.UtcNow));
    }
}

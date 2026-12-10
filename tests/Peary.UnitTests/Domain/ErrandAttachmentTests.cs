using Peary.Domain.Common;
using Peary.Domain.Errands;

namespace Peary.UnitTests.Domain;

public sealed class ErrandAttachmentTests
{
    [Fact]
    public void DetectContentType_RecognisesJpegPngWebpAndPdfByMagicBytes()
    {
        Assert.Equal("image/jpeg", ErrandAttachment.DetectContentType([0xFF, 0xD8, 0xFF, 0xE0]));
        Assert.Equal("image/png", ErrandAttachment.DetectContentType([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]));
        Assert.Equal("image/webp", ErrandAttachment.DetectContentType("RIFF\x00\x00\x00\x00WEBP"u8));
        Assert.Equal("application/pdf", ErrandAttachment.DetectContentType("%PDF-1.7\n"u8));
    }

    [Fact]
    public void DetectContentType_RejectsUnknownOrShortBytes()
    {
        Assert.Null(ErrandAttachment.DetectContentType([]));
        Assert.Null(ErrandAttachment.DetectContentType([0xFF, 0xD8]));
        Assert.Null(ErrandAttachment.DetectContentType("<html>not an image</html>"u8));
        Assert.Null(ErrandAttachment.DetectContentType("RIFF\x00\x00\x00\x00AVI "u8));
    }

    [Fact]
    public void SanitizeFileName_StripsPathsControlCharsTruncatesPreservingExtensionAndFallsBack()
    {
        Assert.Equal("volante.pdf", ErrandAttachment.SanitizeFileName("../../secret/volante.pdf", "application/pdf"));
        Assert.Equal("foto.jpg", ErrandAttachment.SanitizeFileName(@"C:\Users\Ana\foto.jpg", "image/jpeg"));
        Assert.Equal("receta.png", ErrandAttachment.SanitizeFileName("re\rceta\n\t.png", "image/png"));
        Assert.Equal("adjunto.pdf", ErrandAttachment.SanitizeFileName("   \r\n  ", "application/pdf"));
        Assert.Equal("adjunto.jpg", ErrandAttachment.SanitizeFileName(null, "image/jpeg"));

        var longName = new string('a', 250) + ".pdf";
        var truncated = ErrandAttachment.SanitizeFileName(longName, "application/pdf");
        Assert.Equal(ErrandAttachment.MaxFileNameLength, truncated.Length);
        Assert.EndsWith(".pdf", truncated);
    }

    // Not PDF without the dash: "%PDF" alone is any text that starts like one
    [Fact]
    public void DetectContentType_NeedsTheWholePdfSignature()
    {
        Assert.Null(ErrandAttachment.DetectContentType("%PDF_1.7\n"u8));
        Assert.Null(ErrandAttachment.DetectContentType("%PDF"u8));
    }

    // Not blank to string.IsNullOrWhiteSpace, but nothing left once cleaned: the name still needs its extension
    [Theory]
    [InlineData("\u0001\u0002\u007f")]
    [InlineData("fotos/")]
    [InlineData("a\\\u0001")]
    public void SanitizeFileName_WithNothingLeftAfterCleaning_FallsBackWithTheTypesExtension(string name)
    {
        Assert.Equal("adjunto.pdf", ErrandAttachment.SanitizeFileName(name, "application/pdf"));
    }

    // "😀" is two UTF-16 characters: half of it is not a character, and SQL and JSON would mangle it
    [Theory]
    [InlineData(195, "bbbbbbbbbb.pdf", 195, ".pdf")]
    [InlineData(199, "bbbbbbbbbb", 199, "")]
    public void SanitizeFileName_DoesNotCutACharacterInHalf(int before, string after, int kept, string extension)
    {
        var name = new string('a', before) + "😀" + after;

        var cut = ErrandAttachment.SanitizeFileName(name, "application/pdf");

        Assert.Equal(new string('a', kept) + extension, cut);
    }

    // They reorder what is shown: "fdp.exe" after U+202E reads as "exe.pdf"
    [Theory]
    [InlineData('\u202A')]
    [InlineData('\u202B')]
    [InlineData('\u202C')]
    [InlineData('\u202D')]
    [InlineData('\u202E')]
    [InlineData('\u2066')]
    [InlineData('\u2067')]
    [InlineData('\u2068')]
    [InlineData('\u2069')]
    public void SanitizeFileName_RemovesDirectionControls(char control)
    {
        Assert.Equal("facturafdp.exe", ErrandAttachment.SanitizeFileName($"factura{control}fdp.exe", "application/pdf"));
        Assert.Equal("adjunto.pdf", ErrandAttachment.SanitizeFileName($"{control}{control}", "application/pdf"));
    }

    [Theory]
    [InlineData(".")]
    [InlineData("..")]
    [InlineData("....")]
    [InlineData("a/..")]
    [InlineData(" . . ")]
    [InlineData("\u202E..")]
    public void SanitizeFileName_OfOnlyDots_FallsBack(string name)
    {
        Assert.Equal("adjunto.pdf", ErrandAttachment.SanitizeFileName(name, "application/pdf"));
    }

    [Fact]
    public void BlobName_RoundTripsGroupAndAttachmentIds()
    {
        var groupId = Guid.NewGuid();
        var attachmentId = Guid.NewGuid();
        var blobName = ErrandAttachment.FormatBlobName(groupId, attachmentId);

        Assert.True(ErrandAttachment.TryParseBlobName(blobName, out var parsedGroup, out var parsedAttachment));
        Assert.Equal(groupId, parsedGroup);
        Assert.Equal(attachmentId, parsedAttachment);
        Assert.False(ErrandAttachment.TryParseBlobName("not-a-guid/also-not", out _, out _));
        Assert.False(ErrandAttachment.TryParseBlobName($"{groupId:D}/{attachmentId:D}/extra", out _, out _));
    }

    [Theory]
    [InlineData(0)]
    [InlineData(ErrandAttachment.MaxSizeBytes + 1)]
    public void Create_RejectsOutOfRangeSizes(long size)
    {
        Assert.Throws<DomainException>(() => ErrandAttachment.Create(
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

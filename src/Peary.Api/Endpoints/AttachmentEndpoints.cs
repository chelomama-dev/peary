using Microsoft.AspNetCore.Http.Features;
using Microsoft.AspNetCore.WebUtilities;
using Microsoft.Net.Http.Headers;
using Peary.Application.Attachments;
using Peary.Application.Common;
using Peary.Domain.Errands;

namespace Peary.Api.Endpoints;

/// <summary>
/// docs/api.md, "Attachments" (ADR 0006). Every member can add, see and delete attachments on open or done errands.
/// </summary>
internal static class AttachmentEndpoints
{
    // 10 MB file + multipart framing overhead
    private const long MaxMultipartRequestBytes = ErrandAttachment.MaxSizeBytes + (1024 * 1024);

    /// <param name="group">The <c>/api/groups/{groupId}</c> route group, which already checks membership.</param>
    public static IEndpointRouteBuilder MapAttachmentEndpoints(
        this IEndpointRouteBuilder api, RouteGroupBuilder group)
    {
        var attachments = group.MapGroup("/errands/{errandId:guid}/attachments").WithTags("Attachments");

        attachments.MapGet("", (Guid errandId, ListAttachmentsHandler handler, CancellationToken ct) =>
            handler.HandleAsync(errandId, ct));

        attachments.MapPost("", async (
            Guid groupId,
            Guid errandId,
            HttpRequest request,
            UploadAttachmentHandler handler,
            DeleteAttachmentHandler deleteHandler,
            CancellationToken ct) =>
        {
            var bodySizeFeature = request.HttpContext.Features.Get<IHttpMaxRequestBodySizeFeature>();
            if (bodySizeFeature is { IsReadOnly: false })
            {
                bodySizeFeature.MaxRequestBodySize = MaxMultipartRequestBytes;
            }

            if (request.ContentLength is > MaxMultipartRequestBytes)
            {
                throw TooLarge();
            }

            if (string.IsNullOrEmpty(request.ContentType)
                || !MediaTypeHeaderValue.TryParse(request.ContentType, out var mediaType)
                || !mediaType.MediaType.Equals("multipart/form-data", StringComparison.OrdinalIgnoreCase))
            {
                throw new ValidationException("file", "The request must be multipart/form-data.");
            }

            var boundary = HeaderUtilities.RemoveQuotes(mediaType.Boundary).Value;
            if (string.IsNullOrWhiteSpace(boundary))
            {
                throw new ValidationException("file", "Missing multipart boundary.");
            }

            var reader = new MultipartReader(boundary, request.Body);
            AttachmentResponse? created = null;

            try
            {
                while (await reader.ReadNextSectionAsync(ct) is { } section)
                {
                    if (!ContentDispositionHeaderValue.TryParse(section.ContentDisposition, out var disposition)
                        || !disposition.DispositionType.Equals("form-data", StringComparison.OrdinalIgnoreCase))
                    {
                        continue;
                    }

                    var fieldName = HeaderUtilities.RemoveQuotes(disposition.Name).Value;
                    if (!string.Equals(fieldName, "file", StringComparison.Ordinal))
                    {
                        continue;
                    }

                    if (created is not null)
                    {
                        // Contract: "exactly one file in the field `file`"
                        await TryDeleteCreatedAsync(deleteHandler, errandId, created.AttachmentId);
                        throw new ValidationException("file", "Send exactly one file in the 'file' field.");
                    }

                    var rawFileName = HeaderUtilities.RemoveQuotes(disposition.FileNameStar).Value;
                    if (string.IsNullOrWhiteSpace(rawFileName))
                    {
                        rawFileName = HeaderUtilities.RemoveQuotes(disposition.FileName).Value;
                    }

                    created = await handler.HandleAsync(errandId, rawFileName, section.Body, ct);
                }
            }
            catch (Exception exception) when (exception is InvalidDataException or IOException)
            {
                if (created is not null)
                {
                    await TryDeleteCreatedAsync(deleteHandler, errandId, created.AttachmentId);
                }

                // The server stops reading a request over MaxMultipartRequestBytes that didn't announce its length
                // (BadHttpRequestException is an IOException): that is too big, not malformed
                if (exception is BadHttpRequestException { StatusCode: StatusCodes.Status413PayloadTooLarge })
                {
                    throw TooLarge();
                }

                throw new ValidationException("file", "Malformed multipart/form-data request.");
            }

            if (created is null)
            {
                throw new ValidationException("file", "A file in the 'file' field is required.");
            }

            var location = $"/api/groups/{groupId}/errands/{errandId}/attachments/{created.AttachmentId}/content";
            return TypedResults.Created(location, created);
        }).DisableAntiforgery();

        attachments.MapGet("/{attachmentId:guid}/content", async (
            Guid errandId,
            Guid attachmentId,
            HttpContext httpContext,
            DownloadAttachmentHandler handler,
            CancellationToken ct) =>
        {
            var download = await handler.HandleAsync(errandId, attachmentId, ct);
            httpContext.Response.Headers.XContentTypeOptions = "nosniff";
            httpContext.Response.Headers.CacheControl = "private, no-store";
            // The stream comes straight from storage and doesn't know its length: the row does
            httpContext.Response.ContentLength = download.SizeBytes;
            return Results.File(
                download.Content,
                contentType: download.ContentType,
                fileDownloadName: download.FileName);
        });

        attachments.MapDelete("/{attachmentId:guid}", async (
            Guid errandId,
            Guid attachmentId,
            DeleteAttachmentHandler handler,
            CancellationToken ct) =>
        {
            await handler.HandleAsync(errandId, attachmentId, ct);
            return TypedResults.NoContent();
        });

        return api;
    }

    private static PayloadTooLargeException TooLarge() => new("El archivo supera el límite de 10 MB.");

    private static async Task TryDeleteCreatedAsync(
        DeleteAttachmentHandler deleteHandler, Guid errandId, Guid attachmentId)
    {
        try
        {
            await deleteHandler.HandleAsync(errandId, attachmentId, CancellationToken.None);
        }
        catch
        {
            // Never let a cleanup conflict bubble up to ConflictRetryFilter after the multipart stream was read.
        }
    }
}

using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using Peary.Api.Tests.Infrastructure;
using Peary.Application.Attachments;

namespace Peary.Api.Tests;

/// <summary>
/// The limit on the whole request when it doesn't announce its length. It is the server that enforces it, so these
/// run on Kestrel: the in-memory test server has no limit.
/// </summary>
[Collection(ApiCollection.Name)]
public sealed class AttachmentRequestLimitTests(PearyApiFactory factory)
{
    private static readonly byte[] SamplePdf = "%PDF-1.7\n%%EOF\n"u8.ToArray();

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public async Task ARequestMadeTooBigByOtherFields_Is413_AndLeavesNothingAttached(bool fileFirst)
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync("Casa");
        var task = await ana.CreateErrandAsync(group, new { title = "Recibos" });
        var path = $"/api/groups/{group.GroupId}/errands/{task.ErrandId}/attachments";
        await using var api = factory.WithWebHostBuilder(_ => { });
        api.UseKestrel(0);
        using var client = api.CreateClient();
        client.DefaultRequestHeaders.Authorization = ana.Client.DefaultRequestHeaders.Authorization;
        // Just over the 11 MB a request may take, so the little still unsent when the server stops fits the socket
        var filler = new ByteArrayContent(new byte[(11 * 1024 * 1024) + 1024]);
        var file = new ByteArrayContent(SamplePdf);
        file.Headers.ContentType = new MediaTypeHeaderValue("application/pdf");
        var form = new MultipartFormDataContent();
        if (fileFirst)
        {
            form.Add(file, "file", "a.pdf");
            form.Add(filler, "other");
        }
        else
        {
            form.Add(filler, "other");
            form.Add(file, "file", "a.pdf");
        }

        using var request = new HttpRequestMessage(HttpMethod.Post, path) { Content = form };
        request.Headers.TransferEncodingChunked = true;

        using var response = await client.SendAsync(request);

        await response.AssertProblemAsync(HttpStatusCode.RequestEntityTooLarge);
        var attached = await ana.Client.GetFromJsonAsync<AttachmentListResponse>(path);
        Assert.Empty(attached!.Items);
    }
}

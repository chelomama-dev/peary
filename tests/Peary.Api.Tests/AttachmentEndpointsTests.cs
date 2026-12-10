using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using Microsoft.AspNetCore.TestHost;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Peary.Api.Tests.Infrastructure;
using Peary.Application;
using Peary.Application.Attachments;
using Peary.Application.Errands;
using Peary.Domain.Errands;
using Peary.Infrastructure;

namespace Peary.Api.Tests;

[Collection(ApiCollection.Name)]
public sealed class AttachmentEndpointsTests(PearyApiFactory factory)
{
    private static readonly byte[] SampleJpeg = [0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01];
    private static readonly byte[] SamplePng = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x00];
    private static readonly byte[] SampleWebp = "RIFF\x10\x00\x00\x00WEBP\x00\x00\x00\x00"u8.ToArray();
    private static readonly byte[] SamplePdf = "%PDF-1.7\n1 0 obj\n<<>>\nendobj\n%%EOF\n"u8.ToArray();

    [Fact]
    public async Task UploadListDownloadDelete_FollowsContractAndUpdatesErrandCountWithoutTouchingUpdatedAt()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync("Casa");
        var createdTask = await CreateErrandAsync(ana.Client, group.GroupId, "Dentista de Pablo");

        // Upload a PDF with a spoofed Content-Type: API must detect application/pdf from bytes
        using var uploadResponse = await UploadAsync(
            ana.Client, group.GroupId, createdTask.ErrandId, "../../volante-dentista.pdf", SamplePdf, "text/plain");
        Assert.Equal(HttpStatusCode.Created, uploadResponse.StatusCode);

        var uploaded = await uploadResponse.Content.ReadFromJsonAsync<AttachmentResponse>();
        Assert.NotNull(uploaded);
        Assert.Equal("volante-dentista.pdf", uploaded.FileName);
        Assert.Equal("application/pdf", uploaded.ContentType);
        Assert.Equal(SamplePdf.Length, uploaded.SizeBytes);
        Assert.Equal(ana.Id, uploaded.UploadedBy?.UserId);
        Assert.Equal(
            $"/api/groups/{group.GroupId}/errands/{createdTask.ErrandId}/attachments/{uploaded.AttachmentId}/content",
            uploadResponse.Headers.Location?.ToString());

        // Upload a second attachment (JPEG) and verify oldest-first ordering
        using var secondResponse = await UploadAsync(
            ana.Client, group.GroupId, createdTask.ErrandId, "receta.jpg", SampleJpeg, "application/octet-stream");
        Assert.Equal(HttpStatusCode.Created, secondResponse.StatusCode);
        var second = await secondResponse.Content.ReadFromJsonAsync<AttachmentResponse>();
        Assert.NotNull(second);
        Assert.Equal("image/jpeg", second.ContentType);

        var list = await ana.Client.GetFromJsonAsync<AttachmentListResponse>(
            $"/api/groups/{group.GroupId}/errands/{createdTask.ErrandId}/attachments");
        Assert.NotNull(list);
        Assert.Equal([uploaded.AttachmentId, second.AttachmentId], list.Items.Select(i => i.AttachmentId));

        // Task shows attachmentCount = 2 and unchanged updatedAt
        var refreshedTask = await ana.Client.GetFromJsonAsync<ErrandResponse>(
            $"/api/groups/{group.GroupId}/errands/{createdTask.ErrandId}");
        Assert.NotNull(refreshedTask);
        Assert.Equal(2, refreshedTask.AttachmentCount);
        Assert.Equal(createdTask.UpdatedAt, refreshedTask.UpdatedAt);

        // Download verifies bytes and security headers
        using var downloadResponse = await ana.Client.GetAsync(
            $"/api/groups/{group.GroupId}/errands/{createdTask.ErrandId}/attachments/{uploaded.AttachmentId}/content");
        Assert.Equal(HttpStatusCode.OK, downloadResponse.StatusCode);
        Assert.Equal("application/pdf", downloadResponse.Content.Headers.ContentType?.MediaType);
        Assert.Equal("attachment", downloadResponse.Content.Headers.ContentDisposition?.DispositionType);
        Assert.Equal("nosniff", downloadResponse.Headers.GetValues("X-Content-Type-Options").Single());
        Assert.Equal("no-store, private", downloadResponse.Headers.CacheControl?.ToString());
        Assert.Equal(SamplePdf, await downloadResponse.Content.ReadAsByteArrayAsync());

        // Delete removes row & blob and decrements attachmentCount without touching updatedAt
        using var deleteResponse = await ana.Client.DeleteAsync(
            $"/api/groups/{group.GroupId}/errands/{createdTask.ErrandId}/attachments/{uploaded.AttachmentId}");
        Assert.Equal(HttpStatusCode.NoContent, deleteResponse.StatusCode);

        using var afterDeleteDownload = await ana.Client.GetAsync(
            $"/api/groups/{group.GroupId}/errands/{createdTask.ErrandId}/attachments/{uploaded.AttachmentId}/content");
        Assert.Equal(HttpStatusCode.NotFound, afterDeleteDownload.StatusCode);

        // The file goes with the row, not just at the next sweep
        Assert.Equal(
            [ErrandAttachment.FormatBlobName(group.GroupId, second.AttachmentId)],
            await BlobNamesAsync(group.GroupId));

        var afterDeleteTask = await ana.Client.GetFromJsonAsync<ErrandResponse>(
            $"/api/groups/{group.GroupId}/errands/{createdTask.ErrandId}");
        Assert.Equal(1, afterDeleteTask!.AttachmentCount);
        Assert.Equal(createdTask.UpdatedAt, afterDeleteTask.UpdatedAt);
    }

    [Fact]
    public async Task SupportedTypesAndDoneErrandAndRecurringCompletion_MatchContract()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync("Casa");
        var task = await CreateErrandAsync(
            ana.Client, group.GroupId, "Revisar caldera", date: "2026-12-10", recurrence: "monthly");

        // PNG and WebP accepted
        using var pngRes = await UploadAsync(ana.Client, group.GroupId, task.ErrandId, "a.png", SamplePng);
        Assert.Equal(HttpStatusCode.Created, pngRes.StatusCode);
        Assert.Equal("image/png", (await pngRes.Content.ReadFromJsonAsync<AttachmentResponse>())!.ContentType);

        using var webpRes = await UploadAsync(ana.Client, group.GroupId, task.ErrandId, "b.webp", SampleWebp);
        Assert.Equal(HttpStatusCode.Created, webpRes.StatusCode);
        Assert.Equal("image/webp", (await webpRes.Content.ReadFromJsonAsync<AttachmentResponse>())!.ContentType);

        // Complete recurring task -> next task starts with 0 attachments
        using var completeRes = await ana.Client.PostAsync(
            $"/api/groups/{group.GroupId}/errands/{task.ErrandId}/complete", null);
        Assert.Equal(HttpStatusCode.OK, completeRes.StatusCode);
        var completed = await completeRes.Content.ReadFromJsonAsync<CompleteErrandResponse>();
        Assert.NotNull(completed?.Next);
        Assert.Equal(2, completed.Completed.AttachmentCount);
        Assert.Equal(0, completed.Next.AttachmentCount);

        // Done task still allows adding and deleting attachments
        using var doneUpload = await UploadAsync(ana.Client, group.GroupId, task.ErrandId, "c.pdf", SamplePdf);
        Assert.Equal(HttpStatusCode.Created, doneUpload.StatusCode);
        var doneAttachment = await doneUpload.Content.ReadFromJsonAsync<AttachmentResponse>();
        using var doneDelete = await ana.Client.DeleteAsync(
            $"/api/groups/{group.GroupId}/errands/{task.ErrandId}/attachments/{doneAttachment!.AttachmentId}");
        Assert.Equal(HttpStatusCode.NoContent, doneDelete.StatusCode);
    }

    [Fact]
    public async Task InvalidFilesSizeLimitAndTenPerErrandLimit_Return400_413_409()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync("Casa");
        var task = await CreateErrandAsync(ana.Client, group.GroupId, "Recibos");

        // Unsupported content
        using var badType = await UploadAsync(ana.Client, group.GroupId, task.ErrandId, "fake.jpg", "hello"u8.ToArray());
        Assert.Equal(HttpStatusCode.BadRequest, badType.StatusCode);

        // Empty file
        using var emptyFile = await UploadAsync(ana.Client, group.GroupId, task.ErrandId, "empty.pdf", []);
        Assert.Equal(HttpStatusCode.BadRequest, emptyFile.StatusCode);

        // Missing 'file' field -> 400
        using var missingForm = new MultipartFormDataContent();
        missingForm.Add(new StringContent("hello"), "other");
        using var missingRes = await ana.Client.PostAsync(
            $"/api/groups/{group.GroupId}/errands/{task.ErrandId}/attachments", missingForm);
        Assert.Equal(HttpStatusCode.BadRequest, missingRes.StatusCode);

        // Two 'file' fields -> 400 and nothing left attached
        using var doubleForm = new MultipartFormDataContent();
        doubleForm.Add(new ByteArrayContent(SamplePdf), "file", "one.pdf");
        doubleForm.Add(new ByteArrayContent(SamplePdf), "file", "two.pdf");
        using var doubleRes = await ana.Client.PostAsync(
            $"/api/groups/{group.GroupId}/errands/{task.ErrandId}/attachments", doubleForm);
        Assert.Equal(HttpStatusCode.BadRequest, doubleRes.StatusCode);
        var afterDouble = await ana.Client.GetFromJsonAsync<AttachmentListResponse>(
            $"/api/groups/{group.GroupId}/errands/{task.ErrandId}/attachments");
        Assert.Empty(afterDouble!.Items);

        // Malformed multipart -> 400
        using var malformedContent = new StringContent("not-a-valid-multipart-body");
        malformedContent.Headers.ContentType = MediaTypeHeaderValue.Parse("multipart/form-data; boundary=abc");
        using var malformedRes = await ana.Client.PostAsync(
            $"/api/groups/{group.GroupId}/errands/{task.ErrandId}/attachments", malformedContent);
        Assert.Equal(HttpStatusCode.BadRequest, malformedRes.StatusCode);

        // Over 10 MB -> 413
        var oversized = new byte[ErrandAttachment.MaxSizeBytes + 1];
        SamplePdf.CopyTo(oversized, 0);
        using var tooLarge = await UploadAsync(ana.Client, group.GroupId, task.ErrandId, "huge.pdf", oversized);
        Assert.Equal(HttpStatusCode.RequestEntityTooLarge, tooLarge.StatusCode);

        // 10 attachments succeed, 11th -> 409
        for (var i = 0; i < ErrandAttachment.MaxPerErrand; i++)
        {
            using var res = await UploadAsync(ana.Client, group.GroupId, task.ErrandId, $"doc-{i}.pdf", SamplePdf);
            Assert.Equal(HttpStatusCode.Created, res.StatusCode);
        }

        using var eleventh = await UploadAsync(ana.Client, group.GroupId, task.ErrandId, "doc-10.pdf", SamplePdf);
        Assert.Equal(HttpStatusCode.Conflict, eleventh.StatusCode);
    }

    // Only one upload can win each round on the task's version: the others must keep trying until the task is full
    [Fact]
    public async Task ParallelUploadsUpToTheLimit_AllSucceed()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync("Casa");
        var task = await CreateErrandAsync(ana.Client, group.GroupId, "Recibos");

        var responses = await Task.WhenAll(Enumerable.Range(0, ErrandAttachment.MaxPerErrand)
            .Select(i => UploadAsync(ana.Client, group.GroupId, task.ErrandId, $"doc-{i}.pdf", SamplePdf)));

        Assert.All(responses, r => Assert.Equal(HttpStatusCode.Created, r.StatusCode));
        await AssertRowsAndBlobsMatchAsync(group.GroupId, task.ErrandId, ErrandAttachment.MaxPerErrand);
    }

    [Fact]
    public async Task ParallelUploadsOverTheLimit_TenSucceedAndTheRestAreToldTheErrandIsFull()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync("Casa");
        var task = await CreateErrandAsync(ana.Client, group.GroupId, "Recibos");

        var responses = await Task.WhenAll(Enumerable.Range(0, ErrandAttachment.MaxPerErrand + 4)
            .Select(i => UploadAsync(ana.Client, group.GroupId, task.ErrandId, $"doc-{i}.pdf", SamplePdf)));

        Assert.Equal(ErrandAttachment.MaxPerErrand, responses.Count(r => r.StatusCode == HttpStatusCode.Created));
        var rejected = responses.Where(r => r.StatusCode != HttpStatusCode.Created).ToList();
        Assert.Equal(4, rejected.Count);
        foreach (var response in rejected)
        {
            Assert.Equal("El recado ya tiene el máximo de 10 adjuntos.", await response.AssertConflictAsync());
        }

        await AssertRowsAndBlobsMatchAsync(group.GroupId, task.ErrandId, ErrandAttachment.MaxPerErrand);
    }

    // The app can show how much is left: the length is announced before the bytes
    [Fact]
    public async Task Download_AnnouncesTheFileSize()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync("Casa");
        var task = await CreateErrandAsync(ana.Client, group.GroupId, "Recibos");
        using var uploadResponse = await UploadAsync(ana.Client, group.GroupId, task.ErrandId, "a.pdf", SamplePdf);
        var location = uploadResponse.Headers.Location!.ToString();

        using var download = await ana.Client.GetAsync(location, HttpCompletionOption.ResponseHeadersRead);

        Assert.Equal(SamplePdf.Length, download.Content.Headers.ContentLength);
    }

    [Fact]
    public async Task AFileOfExactlyTheLimit_IsAccepted()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync("Casa");
        var task = await CreateErrandAsync(ana.Client, group.GroupId, "Recibos");
        var file = new byte[ErrandAttachment.MaxSizeBytes];
        SamplePdf.CopyTo(file, 0);

        using var response = await UploadAsync(ana.Client, group.GroupId, task.ErrandId, "justo.pdf", file);

        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        var attachment = await response.Content.ReadFromJsonAsync<AttachmentResponse>();
        Assert.Equal(10_485_760, attachment!.SizeBytes);
    }

    // The announced length is enough to refuse it: the file in it is small, and is never stored
    [Fact]
    public async Task ARequestThatAnnouncesTooMuch_IsRefusedBeforeReadingIt()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync("Casa");
        var task = await CreateErrandAsync(ana.Client, group.GroupId, "Recibos");
        using var form = new MultipartFormDataContent
        {
            { new ByteArrayContent(new byte[ErrandAttachment.MaxSizeBytes + (2 * 1024 * 1024)]), "other" },
            { new ByteArrayContent(SamplePdf), "file", "a.pdf" },
        };

        using var response = await ana.Client.PostAsync(AttachmentsPath(group.GroupId, task.ErrandId), form);

        var problem = await response.AssertProblemAsync(HttpStatusCode.RequestEntityTooLarge);
        Assert.Equal("El archivo supera el límite de 10 MB.", problem.GetProperty("detail").GetString());
        await AssertRowsAndBlobsMatchAsync(group.GroupId, task.ErrandId, 0);
    }

    [Fact]
    public async Task ABodyThatBreaksAfterTheFile_LeavesNothingAttached()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync("Casa");
        var task = await CreateErrandAsync(ana.Client, group.GroupId, "Recibos");
        // A whole file, then a second part cut off in its headers
        using var body = new ByteArrayContent(
        [
            .. "--abc\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a.pdf\"\r\n\r\n"u8,
            .. SamplePdf,
            .. "\r\n--abc\r\nContent-Disposition: form-da"u8,
        ]);
        body.Headers.ContentType = MediaTypeHeaderValue.Parse("multipart/form-data; boundary=abc");

        using var response = await ana.Client.PostAsync(AttachmentsPath(group.GroupId, task.ErrandId), body);

        await response.AssertValidationErrorAsync("file");
        await AssertRowsAndBlobsMatchAsync(group.GroupId, task.ErrandId, 0);
    }

    [Fact]
    public async Task AnErrandDeletedWhileItsFileUploads_Is404_AndTheFileIsRemoved()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync("Casa");
        var task = await CreateErrandAsync(ana.Client, group.GroupId, "Recibos");
        var storage = new StorageWithAnInterruption(
            factory.Services.GetRequiredService<IAttachmentStorage>(),
            async () =>
            {
                using var deleted = await ana.Client.DeleteAsync($"/api/groups/{group.GroupId}/errands/{task.ErrandId}");
                deleted.EnsureSuccessStatusCode();
            });
        await using var api = factory.WithWebHostBuilder(builder => builder.ConfigureTestServices(
            services => services.AddSingleton<IAttachmentStorage>(storage)));
        using var client = api.CreateClient();
        client.DefaultRequestHeaders.Authorization = ana.Client.DefaultRequestHeaders.Authorization;

        using var response = await UploadAsync(client, group.GroupId, task.ErrandId, "a.pdf", SamplePdf);

        await response.AssertProblemAsync(HttpStatusCode.NotFound);
        Assert.Equal(1, storage.Uploads);
        Assert.Empty(await BlobNamesAsync(group.GroupId));
    }

    [Fact]
    public async Task NonMemberAndWrongErrand_Get404()
    {
        var ana = factory.CreateUser("Ana");
        var outsider = factory.CreateUser("Outsider");
        var group = await ana.CreateGroupAsync("Casa");
        var taskA = await CreateErrandAsync(ana.Client, group.GroupId, "Recado A");
        var taskB = await CreateErrandAsync(ana.Client, group.GroupId, "Recado B");

        using var uploadedRes = await UploadAsync(ana.Client, group.GroupId, taskA.ErrandId, "a.pdf", SamplePdf);
        var attachment = (await uploadedRes.Content.ReadFromJsonAsync<AttachmentResponse>())!;

        // Outsider gets 404 (never 403)
        Assert.Equal(
            HttpStatusCode.NotFound,
            (await outsider.Client.GetAsync($"/api/groups/{group.GroupId}/errands/{taskA.ErrandId}/attachments")).StatusCode);
        Assert.Equal(
            HttpStatusCode.NotFound,
            (await outsider.Client.GetAsync(
                $"/api/groups/{group.GroupId}/errands/{taskA.ErrandId}/attachments/{attachment.AttachmentId}/content")).StatusCode);

        // Attachment of task A requested under task B -> 404
        Assert.Equal(
            HttpStatusCode.NotFound,
            (await ana.Client.GetAsync(
                $"/api/groups/{group.GroupId}/errands/{taskB.ErrandId}/attachments/{attachment.AttachmentId}/content")).StatusCode);
        Assert.Equal(
            HttpStatusCode.NotFound,
            (await ana.Client.DeleteAsync(
                $"/api/groups/{group.GroupId}/errands/{taskB.ErrandId}/attachments/{attachment.AttachmentId}")).StatusCode);
    }

    [Fact]
    public async Task OrphanBlobSweeper_DeletesOnlyBlobsWithoutRowOlderThanOneHour()
    {
        var ana = factory.CreateUser("Ana");
        var group = await ana.CreateGroupAsync("Casa");
        var deletedTask = await CreateErrandAsync(ana.Client, group.GroupId, "Borrar luego");
        var liveTask = await CreateErrandAsync(ana.Client, group.GroupId, "Sigue viva");

        using var orphanUploadRes = await UploadAsync(ana.Client, group.GroupId, deletedTask.ErrandId, "a.pdf", SamplePdf);
        var orphanAttachment = (await orphanUploadRes.Content.ReadFromJsonAsync<AttachmentResponse>())!;

        using var liveUploadRes = await UploadAsync(ana.Client, group.GroupId, liveTask.ErrandId, "b.pdf", SamplePdf);
        var liveAttachment = (await liveUploadRes.Content.ReadFromJsonAsync<AttachmentResponse>())!;

        // Delete the first task -> cascades SQL row, leaving its blob as an orphan
        using var deleteTaskRes = await ana.Client.DeleteAsync($"/api/groups/{group.GroupId}/errands/{deletedTask.ErrandId}");
        Assert.Equal(HttpStatusCode.NoContent, deleteTaskRes.StatusCode);

        var orphanBlobName = ErrandAttachment.FormatBlobName(group.GroupId, orphanAttachment.AttachmentId);
        var liveBlobName = ErrandAttachment.FormatBlobName(group.GroupId, liveAttachment.AttachmentId);
        await using var scope = factory.Services.CreateAsyncScope();
        var storage = scope.ServiceProvider.GetRequiredService<IAttachmentStorage>();
        var repo = scope.ServiceProvider.GetRequiredService<IAttachmentRepository>();

        // Sweeping right now (< 1 hour old) keeps the recent orphan and the live blob
        var nowClock = new Microsoft.Extensions.Time.Testing.FakeTimeProvider(DateTimeOffset.UtcNow);
        var earlySweeper = new SweepOrphanBlobsHandler(
            repo,
            storage,
            nowClock,
            Microsoft.Extensions.Logging.Abstractions.NullLogger<SweepOrphanBlobsHandler>.Instance);
        await earlySweeper.HandleAsync(CancellationToken.None);
        await using (var recentOrphan = await storage.OpenReadAsync(orphanBlobName, CancellationToken.None))
        {
            Assert.NotNull(recentOrphan);
        }

        // Running the sweeper with a clock 2 hours in the future removes the orphan blob, but keeps the live one
        var futureClock = new Microsoft.Extensions.Time.Testing.FakeTimeProvider(DateTimeOffset.UtcNow.AddHours(2));
        var sweeper = new SweepOrphanBlobsHandler(
            repo,
            storage,
            futureClock,
            Microsoft.Extensions.Logging.Abstractions.NullLogger<SweepOrphanBlobsHandler>.Instance);

        var deletedCount = await sweeper.HandleAsync(CancellationToken.None);
        Assert.True(deletedCount >= 1);
        Assert.Null(await storage.OpenReadAsync(orphanBlobName, CancellationToken.None));
        await using (var stillLive = await storage.OpenReadAsync(liveBlobName, CancellationToken.None))
        {
            Assert.NotNull(stillLive);
        }
    }

    [Fact]
    public void MissingAttachmentStorageConnection_StopsStartupWithoutLeakingSecrets()
    {
        var builder = Host.CreateEmptyApplicationBuilder(null);
        builder.Configuration.AddInMemoryCollection(new Dictionary<string, string?>
        {
            ["ConnectionStrings:pearydb"] = "Server=nowhere;Database=none;User Id=none;Password=none",
        });

        Assert.Throws<InvalidOperationException>(() => builder.AddInfrastructure());

        var badBuilder = Host.CreateEmptyApplicationBuilder(null);
        badBuilder.Configuration.AddInMemoryCollection(new Dictionary<string, string?>
        {
            ["ConnectionStrings:pearydb"] = "Server=nowhere;Database=none;User Id=none;Password=none",
            ["ConnectionStrings:attachments"] = "not-a-valid-secret-key-marker",
        });

        var error = Assert.Throws<InvalidOperationException>(() => badBuilder.AddInfrastructure());
        Assert.DoesNotContain("not-a-valid-secret-key-marker", error.ToString());
    }

    private static string AttachmentsPath(Guid groupId, Guid errandId) =>
        $"/api/groups/{groupId}/errands/{errandId}/attachments";

    /// <summary>The real storage, with something else happening right after a file is stored.</summary>
    private sealed class StorageWithAnInterruption(IAttachmentStorage storage, Func<Task> interruption)
        : IAttachmentStorage
    {
        public int Uploads { get; private set; }

        public async Task UploadAsync(
            string blobName, Stream content, string contentType, CancellationToken cancellationToken)
        {
            await storage.UploadAsync(blobName, content, contentType, cancellationToken);
            Uploads++;
            await interruption();
        }

        public Task<Stream?> OpenReadAsync(string blobName, CancellationToken cancellationToken) =>
            storage.OpenReadAsync(blobName, cancellationToken);

        public Task DeleteIfExistsAsync(string blobName, CancellationToken cancellationToken) =>
            storage.DeleteIfExistsAsync(blobName, cancellationToken);

        public IAsyncEnumerable<string> ListBlobsOlderThanAsync(DateTime cutoffUtc, CancellationToken cancellationToken) =>
            storage.ListBlobsOlderThanAsync(cutoffUtc, cancellationToken);
    }

    private async Task AssertRowsAndBlobsMatchAsync(Guid groupId, Guid errandId, int expected)
    {
        var rows = await factory.WithDbAsync(db => db.ErrandAttachments
            .Where(a => a.GroupId == groupId && a.ErrandId == errandId)
            .ToListAsync());

        Assert.Equal(expected, rows.Count);
        Assert.Equal(rows.Select(a => a.BlobName).Order(), (await BlobNamesAsync(groupId)).Order());
    }

    /// <summary>Every file the group has in the container.</summary>
    private async Task<List<string>> BlobNamesAsync(Guid groupId)
    {
        var storage = factory.Services.GetRequiredService<IAttachmentStorage>();
        var names = new List<string>();
        await foreach (var name in storage.ListBlobsOlderThanAsync(DateTime.UtcNow.AddHours(1), default))
        {
            if (name.StartsWith($"{groupId:D}/", StringComparison.Ordinal))
            {
                names.Add(name);
            }
        }

        return names;
    }

    private static async Task<ErrandResponse> CreateErrandAsync(
        HttpClient client, Guid groupId, string title, string date = TestUserExtensions.AnyDate, string recurrence = "none")
    {
        using var response = await client.PostAsJsonAsync(
            $"/api/groups/{groupId}/errands",
            new { title, date, recurrence });
        response.EnsureSuccessStatusCode();
        return (await response.Content.ReadFromJsonAsync<ErrandResponse>())!;
    }

    private static Task<HttpResponseMessage> UploadAsync(
        HttpClient client,
        Guid groupId,
        Guid errandId,
        string fileName,
        byte[] bytes,
        string contentType = "application/octet-stream")
    {
        var form = new MultipartFormDataContent();
        var fileContent = new ByteArrayContent(bytes);
        fileContent.Headers.ContentType = MediaTypeHeaderValue.Parse(contentType);
        form.Add(fileContent, "file", fileName);
        return client.PostAsync($"/api/groups/{groupId}/errands/{errandId}/attachments", form);
    }
}

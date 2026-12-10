using Azure.Core;
using Azure.Core.Pipeline;
using Azure.Storage.Blobs;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Peary.Api.Tests.Infrastructure;
using Peary.Application.Attachments;
using Peary.Domain.Errands;
using Peary.Infrastructure;

namespace Peary.Api.Tests;

/// <summary>
/// How the files move to and from storage (ADR 0006: without keeping them in memory), seen from the requests that
/// reach Azurite.
/// </summary>
[Collection(ApiCollection.Name)]
public sealed class BlobAttachmentStorageTests(PearyApiFactory factory)
{
    private const int MiB = 1024 * 1024;

    [Fact]
    public async Task Upload_SendsTheFileInSmallPieces_AsItReadsIt()
    {
        await using var storage = new SpiedStorage(factory.BlobStorageConnectionString);
        var blobName = ErrandAttachment.FormatBlobName(Guid.NewGuid(), Guid.NewGuid());
        var file = new UploadedFile(ErrandAttachment.MaxSizeBytes);
        storage.Spy.Watch(file);

        await storage.Storage.UploadAsync(blobName, file, "application/pdf", default);

        Assert.InRange(storage.Spy.ReadBeforeTheFirstPut, 1, MiB);
        Assert.InRange(storage.Spy.LargestPut, 1, MiB);
        await storage.Storage.DeleteIfExistsAsync(blobName, default);
    }

    [Fact]
    public async Task Download_IsOneRequest_ReadAsItArrives()
    {
        await using var storage = new SpiedStorage(factory.BlobStorageConnectionString);
        var blobName = ErrandAttachment.FormatBlobName(Guid.NewGuid(), Guid.NewGuid());
        await storage.Storage.UploadAsync(blobName, new UploadedFile(ErrandAttachment.MaxSizeBytes), "application/pdf", default);
        storage.Spy.Watch(null);

        var read = new MemoryStream();
        await using (var content = await storage.Storage.OpenReadAsync(blobName, default))
        {
            await content!.CopyToAsync(read);
        }

        Assert.Equal(ErrandAttachment.MaxSizeBytes, read.Length);
        Assert.Equal(1, storage.Spy.Gets);
        await storage.Storage.DeleteIfExistsAsync(blobName, default);
    }

    [Fact]
    public async Task Download_OfAFileThatIsGone_IsNothing()
    {
        await using var storage = new SpiedStorage(factory.BlobStorageConnectionString);

        Assert.Null(await storage.Storage.OpenReadAsync(
            ErrandAttachment.FormatBlobName(Guid.NewGuid(), Guid.NewGuid()), default));
    }

    /// <summary>The API's own storage service, with its requests to Azurite watched.</summary>
    private sealed class SpiedStorage : IAsyncDisposable
    {
        private readonly ServiceProvider _services;

        public SpiedStorage(string connectionString)
        {
            var builder = Host.CreateEmptyApplicationBuilder(null);
            builder.Configuration.AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["ConnectionStrings:pearydb"] = "Server=nowhere;Database=none;User Id=none;Password=none",
                ["ConnectionStrings:attachments"] = connectionString,
            });
            builder.AddInfrastructure();
            var options = new BlobClientOptions();
            options.AddPolicy(Spy, HttpPipelinePosition.PerCall);
            builder.Services.AddSingleton(
                new BlobServiceClient(connectionString, options).GetBlobContainerClient("attachments"));
            _services = builder.Services.BuildServiceProvider();
            Storage = _services.GetRequiredService<IAttachmentStorage>();
        }

        public RequestSpy Spy { get; } = new();

        public IAttachmentStorage Storage { get; }

        public ValueTask DisposeAsync() => _services.DisposeAsync();
    }

    private sealed class RequestSpy : HttpPipelinePolicy
    {
        private UploadedFile? _file;

        public long ReadBeforeTheFirstPut { get; private set; }

        public long LargestPut { get; private set; }

        public int Gets { get; private set; }

        public void Watch(UploadedFile? file)
        {
            _file = file;
            ReadBeforeTheFirstPut = 0;
            LargestPut = 0;
            Gets = 0;
        }

        public override void Process(HttpMessage message, ReadOnlyMemory<HttpPipelinePolicy> pipeline)
        {
            See(message.Request);
            ProcessNext(message, pipeline);
        }

        public override ValueTask ProcessAsync(HttpMessage message, ReadOnlyMemory<HttpPipelinePolicy> pipeline)
        {
            See(message.Request);
            return ProcessNextAsync(message, pipeline);
        }

        private void See(Request request)
        {
            // Not the container's own requests, such as creating it
            if (request.Uri.Query.Contains("restype=container", StringComparison.Ordinal))
            {
                return;
            }

            if (request.Method == RequestMethod.Get)
            {
                Gets++;
            }
            else if (request.Method == RequestMethod.Put && request.Content?.TryComputeLength(out var length) == true)
            {
                if (ReadBeforeTheFirstPut == 0)
                {
                    ReadBeforeTheFirstPut = _file?.BytesRead ?? 0;
                }

                LargestPut = Math.Max(LargestPut, length);
            }
        }
    }

    /// <summary>A file as a request body gives it: no length known, read once, a little at a time.</summary>
    private sealed class UploadedFile(long size) : Stream
    {
        public long BytesRead { get; private set; }

        public override bool CanRead => true;
        public override bool CanSeek => false;
        public override bool CanWrite => false;
        public override long Length => throw new NotSupportedException();

        public override long Position
        {
            get => throw new NotSupportedException();
            set => throw new NotSupportedException();
        }

        public override int Read(byte[] buffer, int offset, int count)
        {
            var read = (int)Math.Min(Math.Min(count, 32 * 1024), size - BytesRead);
            Array.Clear(buffer, offset, read);
            BytesRead += read;
            return read;
        }

        public override void Flush()
        {
        }

        public override long Seek(long offset, SeekOrigin origin) => throw new NotSupportedException();
        public override void SetLength(long value) => throw new NotSupportedException();
        public override void Write(byte[] buffer, int offset, int count) => throw new NotSupportedException();
    }
}

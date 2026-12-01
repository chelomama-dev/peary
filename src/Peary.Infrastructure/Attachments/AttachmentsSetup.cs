using Azure.Identity;
using Azure.Storage.Blobs;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Peary.Application.Attachments;
using Peary.Infrastructure.BackgroundJobs;

namespace Peary.Infrastructure.Attachments;

/// <summary>
/// Wires Blob Storage for task attachments (ADR 0006). Storage is required: the API refuses to start without the
/// <c>attachments</c> connection (a connection string locally for Azurite, or a blob service/container URI in Azure
/// using the managed identity).
/// </summary>
internal static class AttachmentsSetup
{
    public const string ConnectionName = BlobAttachmentStorage.ContainerName;
    private const string Setting = $"ConnectionStrings:{ConnectionName}";

    public static void AddBlobAttachments(this IHostApplicationBuilder builder)
    {
        var connection = builder.Configuration.GetConnectionString(ConnectionName);
        if (string.IsNullOrWhiteSpace(connection))
        {
            throw new InvalidOperationException(
                $"Missing '{Setting}'. Blob Storage is required for task attachments (ADR 0006).");
        }

        var container = CreateContainerClient(connection);
        builder.Services.AddSingleton(container);
        builder.Services.AddSingleton<IAttachmentStorage, BlobAttachmentStorage>();
        builder.Services.AddHostedService<OrphanBlobSweeper>();
    }

    private static BlobContainerClient CreateContainerClient(string connection)
    {
        try
        {
            if (connection.Contains("AccountName=", StringComparison.OrdinalIgnoreCase)
                || connection.Contains("UseDevelopmentStorage=", StringComparison.OrdinalIgnoreCase)
                || connection.Contains("DefaultEndpointsProtocol=", StringComparison.OrdinalIgnoreCase))
            {
                return new BlobServiceClient(connection).GetBlobContainerClient(BlobAttachmentStorage.ContainerName);
            }

            if (Uri.TryCreate(connection, UriKind.Absolute, out var uri)
                && uri.Scheme is "http" or "https")
            {
                var credential = new DefaultAzureCredential();
                var path = uri.AbsolutePath.Trim('/');
                if (path.Length > 0)
                {
                    return new BlobContainerClient(uri, credential);
                }

                return new BlobServiceClient(uri, credential).GetBlobContainerClient(BlobAttachmentStorage.ContainerName);
            }

            throw new InvalidOperationException("Unrecognised Blob Storage connection format.");
        }
        catch (Exception exception)
        {
            // Never quote the value: a connection string holds an account key
            throw new InvalidOperationException(
                $"{Setting} is neither a Blob Storage connection string nor a storage URI ({exception.GetType().Name}).");
        }
    }
}

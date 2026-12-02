using Azure.Identity;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Peary.Application.Abstractions;
using Peary.Infrastructure.BackgroundJobs;

namespace Peary.Infrastructure.Identity;

/// <summary>
/// Deletes the Entra users of deleted accounts (ADR 0007) when <see cref="GraphOptions"/> is complete. Without it the
/// API runs the same, the pending deletions wait in the database, and the startup says so.
/// </summary>
internal static class IdentityDeletionSetup
{
    public const string NotConfiguredWarning =
        "Entra:Graph is not configured: deleted accounts stay in Entra until it is.";

    public static void AddIdentityDeletion(this IHostApplicationBuilder builder)
    {
        var options = GraphOptions.From(builder.Configuration);
        if (options.IsComplete)
        {
            builder.Services.AddSingleton<IIdentityDirectory>(services => new GraphIdentityDirectory(
                // Its own client: the job already tries again, so no retry handler on top. New connections now and
                // then, so DNS changes are seen
                new HttpClient(new SocketsHttpHandler { PooledConnectionLifetime = TimeSpan.FromMinutes(15) })
                {
                    BaseAddress = GraphIdentityDirectory.BaseAddress,
                    Timeout = TimeSpan.FromSeconds(30),
                },
                new ClientSecretCredential(options.TenantId, options.ClientId, options.ClientSecret),
                services.GetRequiredService<ILogger<GraphIdentityDirectory>>()));
        }
        else
        {
            builder.Services.AddSingleton<IIdentityDirectory, NotConfiguredIdentityDirectory>();
            builder.Services.AddHostedService<IdentityDeletionOffNotice>();
        }

        builder.Services.AddHostedService<IdentityDeletionWorker>();
    }

    /// <summary>One line at startup, so a missing setting doesn't pass for an account that was deleted.</summary>
    private sealed class IdentityDeletionOffNotice(ILogger<IdentityDeletionOffNotice> logger) : IHostedService
    {
        public Task StartAsync(CancellationToken cancellationToken)
        {
            logger.LogWarning(NotConfiguredWarning);
            return Task.CompletedTask;
        }

        public Task StopAsync(CancellationToken cancellationToken) => Task.CompletedTask;
    }
}

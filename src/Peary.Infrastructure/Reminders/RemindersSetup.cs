using Azure.Identity;
using Azure.Messaging.ServiceBus;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Peary.Application;
using Peary.Application.Reminders;
using Peary.Infrastructure.BackgroundJobs;

namespace Peary.Infrastructure.Reminders;

/// <summary>
/// Turns reminders on when the <c>reminders</c> connection is set: a connection string locally (Aspire runs the
/// emulator), or in Azure the host name of the namespace, with the app's managed identity. Without it the API runs the
/// same and sends none.
/// </summary>
internal static class RemindersSetup
{
    public const string ConnectionName = ServiceBusReminderQueue.QueueName;
    private const string Setting = $"ConnectionStrings:{ConnectionName}";

    public static void AddServiceBusReminders(this IHostApplicationBuilder builder)
    {
        var connection = builder.Configuration.GetConnectionString(ConnectionName);
        if (string.IsNullOrWhiteSpace(connection))
        {
            builder.Services.AddHostedService<RemindersOffNotice>();
            return;
        }

        // Now, not on the first reminder: a wrong setting must stop the deployment. It doesn't connect yet, so the
        // API starts even if the queue is down. No health check either: that isn't a reason to take the API out
        var client = CreateClient(connection);
        // A factory, so the container disposes it
        builder.Services.AddSingleton(_ => client);
        builder.Services.AddSingleton<IReminderQueue, ServiceBusReminderQueue>();
        builder.Services.AddReminders();
        builder.Services.AddHostedService<ReminderWorker>();
        builder.Services.AddHostedService<RemindersRepairer>();
    }

    private static ServiceBusClient CreateClient(string connection)
    {
        try
        {
            if (connection.Contains("SharedAccessKey", StringComparison.OrdinalIgnoreCase))
            {
                return new ServiceBusClient(connection);
            }

            var host = Uri.TryCreate(connection, UriKind.Absolute, out var uri) && uri.Host.Length > 0
                ? uri.Host
                : connection;
            // The managed identity of the app (AZURE_TOKEN_CREDENTIALS + AZURE_CLIENT_ID), as in ServiceDefaults
            return new ServiceBusClient(host, new DefaultAzureCredential());
        }
        catch (Exception exception)
        {
            // Not the inner exception, nor the value: a connection string holds a key
            throw new InvalidOperationException(
                $"{Setting} is neither a Service Bus connection string nor the host name of a namespace " +
                $"({exception.GetType().Name}). Fix it, or remove it to run without reminders.");
        }
    }

    /// <summary>One line at startup, so a missing setting doesn't pass for a reminder that got lost.</summary>
    private sealed class RemindersOffNotice(ILogger<RemindersOffNotice> logger) : IHostedService
    {
        public Task StartAsync(CancellationToken cancellationToken)
        {
            logger.LogInformation("Reminders are off: {Setting} is not set.", Setting);
            return Task.CompletedTask;
        }

        public Task StopAsync(CancellationToken cancellationToken) => Task.CompletedTask;
    }
}

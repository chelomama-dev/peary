using FirebaseAdmin;
using FirebaseAdmin.Messaging;
using Google.Apis.Auth.OAuth2;
using Google.Apis.Http;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Peary.Application;
using Peary.Application.Notifications;

namespace Peary.Infrastructure.Notifications;

/// <summary>
/// Turns push notifications on when <c>Firebase:CredentialsPath</c> points to a service account JSON file, which is
/// a secret kept outside the repository. Without it the API runs the same and sends nothing.
/// </summary>
internal static class PushNotificationsSetup
{
    public const string CredentialsPathKey = "Firebase:CredentialsPath";

    public static void AddFirebasePushNotifications(this IHostApplicationBuilder builder)
    {
        var path = builder.Configuration[CredentialsPathKey];
        if (string.IsNullOrWhiteSpace(path))
        {
            builder.Services.AddHostedService<PushNotificationsOffNotice>();
            return;
        }

        // Now, not on the first push: a wrong path or file must stop the deployment, not fail quietly later
        var messaging = CreateMessaging(path);
        builder.Services.AddSingleton<IPushSender>(services =>
            new FcmPushSender(messaging, services.GetRequiredService<ILogger<FcmPushSender>>()));
        builder.Services.AddPushNotifications();
    }

    private static FirebaseMessaging CreateMessaging(string path)
    {
        try
        {
            // Only a service account: CredentialFactory refuses any other kind of credential file
            var account = CredentialFactory.FromFile<ServiceAccountCredential>(path);
            var projectId = string.IsNullOrEmpty(account.ProjectId)
                ? throw new InvalidDataException("The file has no project_id.")
                : account.ProjectId;

            // A name of its own: Firebase apps are global to the process
            var app = FirebaseApp.Create(
                new AppOptions
                {
                    Credential = account.ToGoogleCredential(),
                    ProjectId = projectId,
                    HttpClientFactory = new AttemptHttpClientFactory(),
                },
                $"peary-{Guid.NewGuid():N}");
            return FirebaseMessaging.GetMessaging(app);
        }
        catch (Exception exception)
        {
            // Not the inner exception: a parser's message can quote the file, and this one holds a private key
            throw new InvalidOperationException(
                $"{CredentialsPathKey} is set to '{path}', which can't be read as a service account JSON file " +
                $"({exception.GetType().Name}). Fix the path or the file, or remove the setting to run without push " +
                "notifications.");
        }
    }

    private sealed class AttemptHttpClientFactory : HttpClientFactory
    {
        protected override HttpMessageHandler CreateHandler(CreateHttpClientArgs args) =>
            new FcmAttemptHandler(base.CreateHandler(args));
    }

    /// <summary>One line at startup, so a missing setting doesn't pass for a push that got lost.</summary>
    private sealed class PushNotificationsOffNotice(ILogger<PushNotificationsOffNotice> logger) : IHostedService
    {
        public Task StartAsync(CancellationToken cancellationToken)
        {
            logger.LogInformation("Push notifications are off: {Setting} is not set.", CredentialsPathKey);
            return Task.CompletedTask;
        }

        public Task StopAsync(CancellationToken cancellationToken) => Task.CompletedTask;
    }
}

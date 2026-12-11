using System.Net.Http.Headers;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.IdentityModel.Protocols;
using Microsoft.IdentityModel.Protocols.OpenIdConnect;
using Peary.Application;
using Peary.Application.Notifications;
using Peary.Application.Reminders;
using Peary.Infrastructure;
using Peary.Infrastructure.Maps;
using Azure.Core;
using Testcontainers.Azurite;
using Testcontainers.MsSql;

namespace Peary.Api.Tests.Infrastructure;

/// <summary>
/// Boots the real API in memory (same Program.cs, DI and middleware) against a throwaway SQL Server container, with
/// Entra configured for a made-up tenant whose tokens the tests sign themselves.
/// </summary>
public sealed class PearyApiFactory : WebApplicationFactory<Program>, IAsyncLifetime
{
    private static readonly Guid TenantId = Guid.NewGuid();

    public static readonly string Authority = $"https://{TenantId}.ciamlogin.com/{TenantId}/v2.0";
    public static readonly string Audience = Guid.NewGuid().ToString();

    private readonly MsSqlContainer _container = new MsSqlBuilder("mcr.microsoft.com/mssql/server:2022-latest").Build();
    // Pinned so a new release can't change what the tests run against. 3.38.0: the newest tag on 2026-12-02
    private readonly AzuriteContainer _azurite = new AzuriteBuilder("mcr.microsoft.com/azure-storage/azurite:3.38.0").Build();

    /// <summary>The throwaway Blob Storage (Azurite), for tests that talk to it themselves.</summary>
    public string BlobStorageConnectionString => _azurite.GetConnectionString();

    /// <summary>What the API would have sent through FCM.</summary>
    public FakePushSender Push { get; } = new();

    /// <summary>What the API asked Azure Maps for.</summary>
    public FakeAzureMaps Maps { get; } = new();

    /// <summary>What the API would have put in the Service Bus queue.</summary>
    public FakeReminderQueue Reminders { get; } = new();

    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        // Replaces the connection string the AppHost injects when running under Aspire.
        // The environment stays Development, so Program.cs applies the real migrations on startup.
        builder.UseSetting($"ConnectionStrings:{Peary.Infrastructure.DependencyInjection.DatabaseName}", _container.GetConnectionString());
        builder.UseSetting("ConnectionStrings:attachments", _azurite.GetConnectionString());

        // The real Entra validation, not the development sign-in
        builder.UseSetting("Entra:Authority", Authority);
        builder.UseSetting("Entra:Audience", Audience);

        // Never the developer's own Firebase credential, whatever their user secrets say
        builder.UseSetting("Firebase:CredentialsPath", "");
        // Nor a queue: only the tests with the emulator set one
        builder.UseSetting("ConnectionStrings:reminders", "");

        // A made-up Azure Maps account, answered by FakeAzureMaps: never the developer's own
        builder.UseSetting(AzureMapsSetup.ClientIdKey, FakeAzureMaps.ClientId);

        // Trust the tests' signing key instead of downloading the tenant's keys (no network, no real users).
        // Only the keys change: issuer, audience, lifetime and scope are checked with the real configuration.
        builder.ConfigureTestServices(services =>
        {
            // The real push path, up to the sender
            services.AddPushNotifications();
            services.AddSingleton<IPushSender>(Push);

            // The real map proxy, up to Azure Maps (when configured; a test may turn it off)
            services.AddHttpClient(AzureMapsSetup.HttpClientName)
                .ConfigurePrimaryHttpMessageHandler(Maps.CreateHandler);
            services.AddKeyedSingleton(AzureMapsSetup.CredentialKey, Maps.Credential);

            // And the real scheduling, up to the queue
            if (!services.Any(s => s.ServiceType == typeof(IReminderQueue)))
            {
                services.AddReminders();
                services.AddSingleton<IReminderQueue>(Reminders);
            }

            services.PostConfigure<JwtBearerOptions>(JwtBearerDefaults.AuthenticationScheme, options =>
            {
                var configuration = new OpenIdConnectConfiguration { Issuer = options.Authority };
                configuration.SigningKeys.Add(TestTokens.SigningKey);
                options.ConfigurationManager = new StaticConfigurationManager<OpenIdConnectConfiguration>(configuration);
            });
        });
    }

    /// <summary>A valid token for the configured tenant and API, ready to tweak with <c>with</c>.</summary>
    public static TokenSettings ValidToken() => new(Authority, Audience);

    /// <summary>A client signed in as a brand-new user.</summary>
    public HttpClient CreateAuthenticatedClient() => CreateClient(TestTokens.Create(ValidToken()));

    public HttpClient CreateClient(string accessToken)
    {
        var client = CreateClient();
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", accessToken);
        return client;
    }

    public async Task InitializeAsync()
    {
        await Task.WhenAll(_container.StartAsync(), _azurite.StartAsync());
    }

    public new async Task DisposeAsync()
    {
        await base.DisposeAsync();
        await Task.WhenAll(_container.DisposeAsync().AsTask(), _azurite.DisposeAsync().AsTask());
    }
}

/// <summary>
/// Shares one API + container across every test class in the collection: starting SQL Server takes seconds.
/// </summary>
[CollectionDefinition(Name)]
public sealed class ApiCollection : ICollectionFixture<PearyApiFactory>
{
    public const string Name = "Api";
}

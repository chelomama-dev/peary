using System.Security.Cryptography;
using System.Text.Json;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Peary.Application;
using Peary.Application.Notifications;
using Peary.Application.Errands;
using Peary.Infrastructure;
using Peary.Infrastructure.Notifications;

namespace Peary.Api.Tests;

/// <summary>
/// What the <c>Firebase</c> configuration section turns on. The credential here is made up on the spot (a key that
/// belongs to no project) and nothing is sent. Needs no database.
/// </summary>
public sealed class PushNotificationsSetupTests : IDisposable
{
    private readonly string _directory = Directory.CreateTempSubdirectory("peary-firebase-").FullName;
    private readonly List<string> _logs = [];

    public void Dispose() => Directory.Delete(_directory, recursive: true);

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("  ")]
    public async Task WithoutACredentialsPath_NothingIsSent_AndTheStartupSaysSoOnce(string? path)
    {
        using var host = BuildHost(path);

        foreach (var service in host.Services.GetServices<IHostedService>()
            // The other hosted service needs the database
            .Where(s => s.GetType().Name != "ExpiredInvitationsPurger"))
        {
            await service.StartAsync(default);
        }

        using var scope = host.Services.CreateScope();
        Assert.Equal("NoErrandNotifications", scope.ServiceProvider.GetRequiredService<IErrandNotifier>().GetType().Name);
        Assert.Single(_logs, line => line.Contains("Firebase:CredentialsPath"));
    }

    [Fact]
    public void WithAServiceAccountFile_PushesGoThroughFcm()
    {
        using var host = BuildHost(WriteFile(ServiceAccountJson("peary-tests")));

        using var scope = host.Services.CreateScope();
        Assert.IsType<ErrandPushNotifier>(scope.ServiceProvider.GetRequiredService<IErrandNotifier>());
        Assert.IsType<FcmPushSender>(scope.ServiceProvider.GetRequiredService<IPushSender>());
    }

    [Fact]
    public void TwoHostsInOneProcess_EachSetUpTheirOwnFirebaseApp()
    {
        var path = WriteFile(ServiceAccountJson("peary-tests"));

        using var first = BuildHost(path);
        using var second = BuildHost(path);

        Assert.NotNull(second.Services.GetRequiredService<IPushSender>());
    }

    public static TheoryData<string?> UnusableFiles => new()
    {
        // Not there
        { null },
        { "not json" },
        { "{}" },
        // Another kind of credential
        { """{ "type": "authorized_user", "client_id": "a", "client_secret": "b", "refresh_token": "c" }""" },
        // No project to send to
        { ServiceAccountJson(projectId: null) },
    };

    [Theory]
    [MemberData(nameof(UnusableFiles))]
    public void WithAPathThatIsNotAUsableServiceAccount_TheStartupFails_SayingWhy(string? content)
    {
        var path = content is null ? Path.Combine(_directory, "missing.json") : WriteFile(content);

        var error = Assert.Throws<InvalidOperationException>(() => BuildHost(path));

        Assert.Contains("Firebase:CredentialsPath", error.Message);
        Assert.Contains(path, error.Message);
        Assert.Null(error.InnerException);
    }

    // A parser's message can quote the file, which holds a private key, and startup errors end up in the logs
    [Fact]
    public void AnUnusableFile_IsNeverQuotedInTheError()
    {
        var path = WriteFile("""{ "type": "service_account", "project_id": "p", "private_key": leaked-key-marker }""");

        var error = Assert.Throws<InvalidOperationException>(() => BuildHost(path));

        Assert.DoesNotContain("leaked-key-marker", error.ToString());
    }

    private IHost BuildHost(string? credentialsPath)
    {
        // Empty: no appsettings, user secrets or environment variables, so never a real credential
        var builder = Host.CreateEmptyApplicationBuilder(null);
        builder.Configuration.AddInMemoryCollection(new Dictionary<string, string?>
        {
            ["ConnectionStrings:pearydb"] = "Server=nowhere;Database=none;User Id=none;Password=none",
            ["ConnectionStrings:attachments"] = "UseDevelopmentStorage=true",
            ["Firebase:CredentialsPath"] = credentialsPath,
        });
        builder.Logging.AddProvider(new ListLoggerProvider(_logs));

        builder.AddInfrastructure();
        builder.Services.AddApplication();
        return builder.Build();
    }

    private string WriteFile(string content)
    {
        var path = Path.Combine(_directory, $"{Guid.NewGuid():N}.json");
        File.WriteAllText(path, content);
        return path;
    }

    private static string ServiceAccountJson(string? projectId)
    {
        using var key = RSA.Create(2048);
        var account = new Dictionary<string, string>
        {
            ["type"] = "service_account",
            ["private_key_id"] = "made-up",
            ["private_key"] = key.ExportPkcs8PrivateKeyPem(),
            ["client_email"] = "push@peary-tests.iam.gserviceaccount.com",
            ["client_id"] = "1",
            ["token_uri"] = "https://oauth2.googleapis.com/token",
        };
        if (projectId is not null)
        {
            account["project_id"] = projectId;
        }

        return JsonSerializer.Serialize(account);
    }

    private sealed class ListLoggerProvider(List<string> lines) : ILoggerProvider, ILogger
    {
        public ILogger CreateLogger(string categoryName) => this;

        public IDisposable? BeginScope<TState>(TState state)
            where TState : notnull => null;

        public bool IsEnabled(LogLevel logLevel) => true;

        public void Log<TState>(
            LogLevel logLevel, EventId eventId, TState state, Exception? exception,
            Func<TState, Exception?, string> formatter) => lines.Add(formatter(state, exception));

        public void Dispose()
        {
        }
    }
}

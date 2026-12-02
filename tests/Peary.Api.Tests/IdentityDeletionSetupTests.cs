using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Peary.Application;
using Peary.Application.Abstractions;
using Peary.Application.Users;
using Peary.Infrastructure;
using Peary.Infrastructure.Identity;

namespace Peary.Api.Tests;

/// <summary>What the <c>Entra:Graph</c> section turns on (ADR 0007). Made-up values; nothing is sent. Needs no database.</summary>
public sealed class IdentityDeletionSetupTests
{
    private readonly List<string> _logs = [];

    [Theory]
    [InlineData(null, null, null)]
    [InlineData("tenant", "client", "")]
    [InlineData("tenant", null, "secret")]
    [InlineData(" ", "client", "secret")]
    public async Task WithoutTheWholeSection_NothingIsDeletedInEntra_AndTheStartupWarnsOnce(
        string? tenantId, string? clientId, string? clientSecret)
    {
        using var host = BuildHost(tenantId, clientId, clientSecret);

        foreach (var notice in host.Services.GetServices<IHostedService>()
            .Where(s => s.GetType().Name == "IdentityDeletionOffNotice"))
        {
            await notice.StartAsync(default);
        }

        var directory = host.Services.GetRequiredService<IIdentityDirectory>();
        Assert.Equal(IdentityDeletionResult.NotConfigured, await directory.DeleteUserAsync(Guid.NewGuid(), default));
        Assert.Single(_logs, line => line.StartsWith("Entra:Graph is not configured", StringComparison.Ordinal));
    }

    [Fact]
    public void WithTheWholeSection_UsersAreDeletedThroughGraph_ByABackgroundJob()
    {
        using var host = BuildHost(Guid.NewGuid().ToString(), Guid.NewGuid().ToString(), "made-up-secret");

        Assert.IsType<GraphIdentityDirectory>(host.Services.GetRequiredService<IIdentityDirectory>());
        Assert.Contains(host.Services.GetServices<IHostedService>(), s => s.GetType().Name == "IdentityDeletionWorker");
        Assert.DoesNotContain(host.Services.GetServices<IHostedService>(), s => s.GetType().Name == "IdentityDeletionOffNotice");
        using var scope = host.Services.CreateScope();
        Assert.NotNull(scope.ServiceProvider.GetRequiredService<ProcessIdentityDeletionsHandler>());
    }

    private IHost BuildHost(string? tenantId, string? clientId, string? clientSecret)
    {
        // Empty: no appsettings, user secrets or environment variables, so never a real app registration
        var builder = Host.CreateEmptyApplicationBuilder(null);
        builder.Configuration.AddInMemoryCollection(new Dictionary<string, string?>
        {
            ["ConnectionStrings:pearydb"] = "Server=nowhere;Database=none;User Id=none;Password=none",
            ["ConnectionStrings:attachments"] = "UseDevelopmentStorage=true",
            ["Entra:Graph:TenantId"] = tenantId,
            ["Entra:Graph:ClientId"] = clientId,
            ["Entra:Graph:ClientSecret"] = clientSecret,
        });
        builder.Logging.AddProvider(new ListLoggerProvider(_logs));

        builder.AddInfrastructure();
        builder.Services.AddApplication();
        return builder.Build();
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

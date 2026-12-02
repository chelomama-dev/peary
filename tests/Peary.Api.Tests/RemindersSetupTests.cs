using Azure.Messaging.ServiceBus;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Diagnostics.HealthChecks;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using Peary.Application;
using Peary.Application.Reminders;
using Peary.Infrastructure;
using Peary.Infrastructure.Reminders;

namespace Peary.Api.Tests;

/// <summary>What the <c>reminders</c> connection turns on. Nothing is connected to. Needs no database.</summary>
public sealed class RemindersSetupTests
{
    private const string Emulator =
        "Endpoint=sb://localhost;SharedAccessKeyName=RootManageSharedAccessKey;SharedAccessKey=SAS_KEY_VALUE;UseDevelopmentEmulator=true;EntityPath=reminders";

    private readonly List<string> _logs = [];

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("  ")]
    public async Task WithoutAQueue_NothingIsScheduled_AndTheStartupSaysSoOnce(string? connection)
    {
        using var host = BuildHost(connection);

        foreach (var service in host.Services.GetServices<IHostedService>()
            // The other hosted services need the database
            .Where(s => s.GetType().Name.EndsWith("OffNotice", StringComparison.Ordinal)))
        {
            await service.StartAsync(default);
        }

        using var scope = host.Services.CreateScope();
        Assert.Equal("NoReminders", scope.ServiceProvider.GetRequiredService<IReminderScheduler>().GetType().Name);
        Assert.Single(_logs, line => line.Contains("ConnectionStrings:reminders"));
        Assert.DoesNotContain("ReminderWorker", HostedServices(host));
        Assert.DoesNotContain("RemindersRepairer", HostedServices(host));
    }

    [Theory]
    [InlineData(Emulator, "localhost")]
    [InlineData("peary-tests.servicebus.windows.net", "peary-tests.servicebus.windows.net")]
    [InlineData("https://peary-tests.servicebus.windows.net:443/", "peary-tests.servicebus.windows.net")]
    public void WithAConnectionString_OrANamespace_RemindersAreOn(string connection, string expectedNamespace)
    {
        using var host = BuildHost(connection);

        Assert.Equal(expectedNamespace, host.Services.GetRequiredService<ServiceBusClient>().FullyQualifiedNamespace);
        using var scope = host.Services.CreateScope();
        Assert.IsType<ReminderScheduler>(scope.ServiceProvider.GetRequiredService<IReminderScheduler>());
        Assert.IsType<ServiceBusReminderQueue>(scope.ServiceProvider.GetRequiredService<IReminderQueue>());
        Assert.NotNull(scope.ServiceProvider.GetRequiredService<SendReminderHandler>());
        Assert.Contains("ReminderWorker", HostedServices(host));
        Assert.Contains("RemindersRepairer", HostedServices(host));
        Assert.DoesNotContain(_logs, line => line.Contains("ConnectionStrings:reminders"));
    }

    // Reading the queue in every probe would be calls for nothing, and an outage of it isn't one of the API
    [Fact]
    public void TheQueue_IsNotPartOfTheHealthCheck()
    {
        using var without = BuildHost(null);
        using var with = BuildHost(Emulator);

        Assert.Equal(HealthChecks(without), HealthChecks(with));
    }

    // It holds a key, and startup errors end up in the logs
    [Theory]
    [InlineData("Endpoint=nowhere;SharedAccessKey=leaked-key-marker")]
    [InlineData("leaked-key-marker not a host")]
    public void AnUnusableConnection_StopsTheStartup_WithoutQuotingIt(string connection)
    {
        var error = Assert.Throws<InvalidOperationException>(() => BuildHost(connection));

        Assert.Contains("ConnectionStrings:reminders", error.Message);
        Assert.DoesNotContain("leaked-key-marker", error.ToString());
    }

    private static IEnumerable<string> HostedServices(IHost host) =>
        host.Services.GetServices<IHostedService>().Select(s => s.GetType().Name);

    private static IEnumerable<string> HealthChecks(IHost host) => host.Services
        .GetRequiredService<IOptions<HealthCheckServiceOptions>>().Value.Registrations.Select(r => r.Name).Order();

    private IHost BuildHost(string? connection)
    {
        var builder = Host.CreateEmptyApplicationBuilder(null);
        builder.Configuration.AddInMemoryCollection(new Dictionary<string, string?>
        {
            ["ConnectionStrings:pearydb"] = "Server=nowhere;Database=none;User Id=none;Password=none",
            ["ConnectionStrings:attachments"] = "UseDevelopmentStorage=true",
            ["ConnectionStrings:reminders"] = connection,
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

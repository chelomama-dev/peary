using Testcontainers.ServiceBus;

namespace Peary.Api.Tests.Infrastructure;

/// <summary>
/// A throwaway Service Bus emulator (and the SQL Server it needs) with the queue <c>reminders</c>, only for the tests
/// that prove what the real queue does. Accepts Microsoft's licence terms for that use, as the SQL Server container
/// does.
/// </summary>
public sealed class ServiceBusEmulator : IAsyncLifetime
{
    public const string QueueName = "reminders";

    private readonly string _configPath = Path.Combine(Path.GetTempPath(), $"peary-servicebus-{Guid.NewGuid():N}.json");
    private ServiceBusContainer? _container;

    public string ConnectionString => _container!.GetConnectionString();

    public async Task InitializeAsync()
    {
        // An hour to live, the most the emulator takes, and 10 deliveries, the limit of the ADR
        await File.WriteAllTextAsync(_configPath, $$"""
            {
              "UserConfig": {
                "Namespaces": [
                  {
                    "Name": "sbemulatorns",
                    "Queues": [
                      {
                        "Name": "{{QueueName}}",
                        "Properties": {
                          "DefaultMessageTimeToLive": "PT1H",
                          "LockDuration": "PT1M",
                          "MaxDeliveryCount": 10
                        }
                      }
                    ]
                  }
                ],
                "Logging": { "Type": "File" }
              }
            }
            """);
        // Pinned: the version Aspire runs locally (checked 2026-12-01)
        _container = new ServiceBusBuilder("mcr.microsoft.com/azure-messaging/servicebus-emulator:2.0.1")
            .WithAcceptLicenseAgreement(true)
            .WithConfig(_configPath)
            .Build();
        await _container.StartAsync();
    }

    public async Task DisposeAsync()
    {
        if (_container is not null)
        {
            await _container.DisposeAsync();
        }

        File.Delete(_configPath);
    }
}

/// <summary>Apart from <see cref="ApiCollection"/>: only its tests need the emulator.</summary>
[CollectionDefinition(Name)]
public sealed class ServiceBusCollection : ICollectionFixture<ServiceBusEmulator>
{
    public const string Name = "ServiceBus";
}

var builder = DistributedApplication.CreateBuilder(args);

// Fixed port, apart from Plumy's (14330), so both can run at once
var sql = builder.AddSqlServer("sql", port: 14331)
    .WithLifetime(ContainerLifetime.Persistent)
    .WithDataVolume();

var db = sql.AddDatabase("pearydb");

// The queue of reminders (ADR 0005), in the Service Bus emulator and a SQL Server of its own, with random ports for
// everything but AMQP. Persistent like the database: the emulator forgets its messages when its container stops.
// Using it accepts Microsoft's licence terms for local development
var reminders = builder.AddAzureServiceBus("servicebus")
    .RunAsEmulator(emulator => emulator
        .WithHostPort(5673)
        .WithLifetime(ContainerLifetime.Persistent))
    .AddServiceBusQueue("reminders");

// Private blob container for task attachments (ADR 0006), backed by Azurite locally.
var attachments = builder.AddAzureStorage("storage")
    .RunAsEmulator(emulator => emulator
        .WithLifetime(ContainerLifetime.Persistent)
        .WithDataVolume())
    .AddBlobs("attachments");

// The API keeps its own port (launchSettings, 5080): the Android emulator reaches it at http://10.0.2.2:5080.
// Without the Entra section it runs with the development sign-in (see Peary.Api/Common/Authentication.cs)
builder.AddDotnetProject("api", "../Peary.Api/Peary.Api.csproj")
    .WithReference(db)
    .WaitFor(db)
    .WithReference(reminders)
    .WaitFor(reminders)
    .WithReference(attachments)
    .WaitFor(attachments);

builder.Build().Run();

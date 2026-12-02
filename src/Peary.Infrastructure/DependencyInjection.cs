using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Peary.Application.Attachments;
using Peary.Application.Common;
using Peary.Application.Reminders;
using Peary.Infrastructure.Attachments;
using Peary.Infrastructure.BackgroundJobs;
using Peary.Infrastructure.Identity;
using Peary.Infrastructure.Notifications;
using Peary.Infrastructure.Persistence;
using Peary.Infrastructure.Persistence.Repositories;
using Peary.Infrastructure.Reminders;

namespace Peary.Infrastructure;

public static class DependencyInjection
{
    public const string DatabaseName = "pearydb";

    public static IHostApplicationBuilder AddInfrastructure(this IHostApplicationBuilder builder)
    {
        // A plain (not pooled) registration, so the context can take scoped services later, like the current
        // group. Aspire then adds retries, the health check and telemetry on top
        var connectionString = builder.Configuration.GetConnectionString(DatabaseName)
            ?? throw new InvalidOperationException($"Missing the '{DatabaseName}' connection string.");
        builder.Services.AddDbContext<PearyDbContext>(options => options.UseSqlServer(connectionString));
        builder.EnrichSqlServerDbContext<PearyDbContext>();

        builder.Services.AddScoped<IUnitOfWork>(services => services.GetRequiredService<PearyDbContext>());
        builder.Services.AddScoped<IUserRepository, UserRepository>();
        builder.Services.AddScoped<IAccountRepository, AccountRepository>();
        builder.Services.AddScoped<IGroupRepository, GroupRepository>();
        builder.Services.AddScoped<IInvitationRepository, InvitationRepository>();
        builder.Services.AddScoped<IDeviceRepository, DeviceRepository>();
        builder.Services.AddScoped<ITaskRepository, TaskRepository>();
        builder.Services.AddScoped<IAttachmentRepository, AttachmentRepository>();
        builder.Services.AddScoped<IShiftTypeRepository, ShiftTypeRepository>();
        builder.Services.AddScoped<IShiftRepository, ShiftRepository>();
        builder.Services.AddScoped<IEventRepository, EventRepository>();
        builder.Services.AddScoped<IReminderRepository, ReminderRepository>();

        builder.Services.AddHostedService<ExpiredInvitationsPurger>();

        builder.AddBlobAttachments();
        builder.AddFirebasePushNotifications();
        builder.AddServiceBusReminders();
        builder.AddIdentityDeletion();

        return builder;
    }
}

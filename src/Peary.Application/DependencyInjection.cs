using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using Peary.Application.Attachments;
using Peary.Application.Common;
using Peary.Application.Devices;
using Peary.Application.Events;
using Peary.Application.Groups;
using Peary.Application.Invitations;
using Peary.Application.Notifications;
using Peary.Application.Reminders;
using Peary.Application.Shifts;
using Peary.Application.Tasks;
using Peary.Application.Users;

namespace Peary.Application;

public static class DependencyInjection
{
    public static IServiceCollection AddApplication(this IServiceCollection services)
    {
        // Real clock in production; tests pass a fixed one. TryAdd lets the host register its own first
        services.TryAddSingleton(TimeProvider.System);

        services.AddScoped<ConflictRetry>();
        services.AddScoped<CurrentUserProvisioner>();
        services.AddScoped<GetMeHandler>();
        services.AddScoped<DeleteAccountHandler>();
        // Needs an IIdentityDirectory from the host (Infrastructure registers one, configured or not)
        services.AddScoped<ProcessIdentityDeletionsHandler>();
        services.AddScoped<RegisterDeviceHandler>();
        services.AddScoped<UnregisterDeviceHandler>();

        // One per request: set by GroupAccess, read by the group-scoped handlers
        services.AddScoped<GroupContext>();
        services.AddScoped<GroupAccess>();
        services.AddScoped<GroupResponseBuilder>();
        services.AddScoped<CreateGroupHandler>();
        services.AddScoped<GetGroupHandler>();
        services.AddScoped<ChangeGroupHandler>();
        services.AddScoped<ChangeMemberRoleHandler>();
        services.AddScoped<RemoveMemberHandler>();
        services.AddScoped<ChangeMembershipHandler>();

        services.AddScoped<ReceivedInvitations>();
        services.AddScoped<ListInvitationsHandler>();
        services.AddScoped<InviteHandler>();
        services.AddScoped<CancelInvitationHandler>();
        services.AddScoped<AcceptInvitationHandler>();
        services.AddScoped<DeclineInvitationHandler>();
        services.AddScoped<PurgeExpiredInvitationsHandler>();

        services.AddScoped<TaskResponseBuilder>();
        services.AddScoped<ListTasksHandler>();
        services.AddScoped<CreateTaskHandler>();
        services.AddScoped<GetTaskHandler>();
        services.AddScoped<ChangeTaskHandler>();
        services.AddScoped<DeleteTaskHandler>();
        services.AddScoped<CompleteTaskHandler>();
        services.AddScoped<ReopenTaskHandler>();

        services.AddScoped<ListAttachmentsHandler>();
        services.AddScoped<UploadAttachmentHandler>();
        services.AddScoped<DownloadAttachmentHandler>();
        services.AddScoped<DeleteAttachmentHandler>();
        services.AddScoped<SweepOrphanBlobsHandler>();

        services.AddScoped<ListShiftTypesHandler>();
        services.AddScoped<CreateShiftTypeHandler>();
        services.AddScoped<ChangeShiftTypeHandler>();
        services.AddScoped<DeleteShiftTypeHandler>();
        services.AddScoped<ListMyShiftsHandler>();
        services.AddScoped<PaintShiftsHandler>();
        services.AddScoped<ListGroupShiftsHandler>();

        services.AddScoped<EventResponseBuilder>();
        services.AddScoped<ListEventsHandler>();
        services.AddScoped<CreateEventHandler>();
        services.AddScoped<GetEventHandler>();
        services.AddScoped<ChangeEventHandler>();
        services.AddScoped<DeleteEventHandler>();

        // Sends nothing unless the host has a push service (AddPushNotifications), registered before this
        services.TryAddScoped<ITaskNotifier, NoTaskNotifications>();

        // Schedules nothing unless the host has a queue (AddReminders), registered before this
        services.TryAddScoped<IReminderScheduler, NoReminders>();

        return services;
    }

    /// <summary>
    /// Real push notifications. The host must also register an <see cref="IPushSender"/>.
    /// </summary>
    public static IServiceCollection AddPushNotifications(this IServiceCollection services)
    {
        services.AddScoped<UserPush>();
        services.AddScoped<ITaskNotifier, TaskPushNotifier>();
        return services;
    }

    /// <summary>
    /// Real reminders. The host must also register an <see cref="IReminderQueue"/> and run
    /// <see cref="SendReminderHandler"/> for its messages and <see cref="RepairRemindersHandler"/> now and then, and when
    /// <see cref="RepairSignal"/> asks.
    /// </summary>
    public static IServiceCollection AddReminders(this IServiceCollection services)
    {
        services.AddSingleton<RepairSignal>();
        services.AddScoped<IReminderScheduler, ReminderScheduler>();
        services.AddScoped<SendReminderHandler>();
        services.AddScoped<RepairRemindersHandler>();
        return services;
    }
}

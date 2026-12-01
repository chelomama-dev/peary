using Peary.Application.Common;
using Peary.Application.Reminders;
using Peary.Domain.Groups;

namespace Peary.Application.Groups;

/// <summary>Only the fields that change; a missing (or null) field is left as it is.</summary>
public sealed record ChangeGroupRequest(string? Name, string? TimeZone);

/// <summary><c>PATCH /api/groups/{groupId}</c> (admin): rename the group or change its time zone.</summary>
public sealed class ChangeGroupHandler(
    GroupContext context,
    IGroupRepository groups,
    ITaskRepository tasks,
    IEventRepository events,
    GroupResponseBuilder responses,
    IReminderScheduler reminders,
    IUnitOfWork unitOfWork,
    TimeProvider time)
{
    public async Task<GroupResponse> HandleAsync(ChangeGroupRequest request, CancellationToken cancellationToken)
    {
        var validation = new Validation();
        if (request.Name is not null)
        {
            validation.CheckName(request.Name);
        }
        if (request.TimeZone is not null)
        {
            validation.CheckTimeZone(request.TimeZone);
        }
        validation.ThrowIfInvalid();

        var group = await groups.GetAsync(context.GroupId, cancellationToken)
            ?? throw new NotFoundException($"Group {context.GroupId} was not found.");

        if (request.Name is not null)
        {
            group.Rename(request.Name);
        }
        IReadOnlyList<Reminder?> moved = [];
        if (request.TimeZone is not null && request.TimeZone != group.TimeZone)
        {
            group.ChangeTimeZone(request.TimeZone);
            moved = await MoveRemindersAsync(group, cancellationToken);
        }
        await unitOfWork.SaveChangesAsync(cancellationToken);
        await reminders.ScheduleAsync(moved);

        return await responses.BuildAsync(group, context.UserId, cancellationToken);
    }

    /// <summary>
    /// Dates and times are in the group's time zone, so its reminders ring at another instant now. In the same save:
    /// a task or event that gets a reminder meanwhile conflicts with the group (PearyDbContext).
    /// </summary>
    private async Task<IReadOnlyList<Reminder?>> MoveRemindersAsync(Group group, CancellationToken cancellationToken)
    {
        // Nothing can ring for a date before yesterday, whatever the zones
        var from = DateOnly.FromDateTime(time.UtcNow()).AddDays(-1);
        var openTasks = await tasks.ListOpenWithReminderAsync(group.Id, from, cancellationToken);
        foreach (var task in openTasks)
        {
            task.RecomputeReminder(group.TimeZone);
        }

        var upcoming = await events.ListWithReminderAsync(group.Id, from, cancellationToken);
        foreach (var calendarEvent in upcoming)
        {
            calendarEvent.RecomputeReminder(group.TimeZone);
        }

        return [.. openTasks.Select(Reminder.ToSchedule), .. upcoming.Select(Reminder.ToSchedule)];
    }
}

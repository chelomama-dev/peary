using System.Globalization;
using Peary.Application.Common;
using Peary.Application.Groups;
using Peary.Application.Reminders;
using Peary.Domain.Groups;
using Peary.Domain.Errands;

namespace Peary.Application.Errands;

/// <summary><c>title</c> and <c>date</c> are required; <c>category</c> defaults to <c>other</c>,
/// <c>recurrence</c> and <c>reminder</c> to <c>none</c>, and the rest to <c>null</c>.</summary>
public sealed record CreateErrandRequest(
    string? Title,
    string? Category,
    string? Notes,
    string? AssigneeId,
    string? Date,
    string? StartTime,
    string? EndTime,
    string? Location,
    string? Recurrence,
    string? Reminder);

/// <summary>Only the fields that change. Nullable fields are cleared with <c>null</c>; for <c>title</c>,
/// <c>category</c>, <c>date</c>, <c>recurrence</c> and <c>reminder</c>, which aren't nullable, <c>null</c> means
/// "not sent".</summary>
public sealed record ChangeErrandRequest(
    Optional<string?> Title,
    Optional<string?> Category,
    Optional<string?> Notes,
    Optional<string?> AssigneeId,
    Optional<string?> Date,
    Optional<string?> StartTime,
    Optional<string?> EndTime,
    Optional<string?> Location,
    Optional<string?> Recurrence,
    Optional<string?> Reminder);

/// <summary>The query string of <c>GET /api/groups/{groupId}/errands</c>, as sent.</summary>
public sealed record ListErrandsRequest(
    string? Status,
    string? Assignee,
    string? Cursor,
    string? Limit,
    string? From = null,
    string? To = null,
    string? Category = null);

/// <summary><c>GET /api/groups/{groupId}/errands</c>: a page of the group's errands, filtered.</summary>
public sealed class ListErrandsHandler(GroupContext context, IErrandRepository errands, ErrandResponseBuilder responses)
{
    public const int DefaultLimit = 50;
    public const int MaxLimit = 100;

    public async Task<ErrandListResponse> HandleAsync(ListErrandsRequest request, CancellationToken cancellationToken)
    {
        var validation = new Validation();

        // null: every errand (status=all)
        ErrandStatus? status = ErrandStatus.Open;
        var statusValid = true;
        if (request.Status is not null && request.Status != ErrandContract.All)
        {
            status = ErrandContract.ParseStatus(request.Status);
            statusValid = validation.Passes(
                status is not null, "status", "The status must be 'open', 'done' or 'all'.");
        }
        else if (request.Status == ErrandContract.All)
        {
            status = null;
        }

        var (from, to) = validation.CheckRange(request.From, request.To, required: false);

        var assignee = ErrandAssigneeFilter.Anyone;
        Guid? assigneeId = null;
        switch (request.Assignee)
        {
            case null:
                break;
            case "me":
                // Mine to do: assigned to me, or to everyone
                assignee = ErrandAssigneeFilter.UserOrEveryone;
                assigneeId = context.UserId;
                break;
            case "everyone":
                assignee = ErrandAssigneeFilter.Everyone;
                break;
            default:
                var valid = Guid.TryParse(request.Assignee, out var userId);
                validation.Check(valid, "assignee", "The assignee must be 'me', 'everyone' or a userId.");
                assignee = ErrandAssigneeFilter.User;
                assigneeId = userId;
                break;
        }

        ErrandCategory? category = null;
        if (request.Category is not null)
        {
            category = ErrandContract.ParseCategory(request.Category);
            validation.Check(
                category is not null, "category", $"The category must be {ErrandContract.CategoryList}.");
        }

        var limit = DefaultLimit;
        if (request.Limit is not null)
        {
            validation.Check(
                int.TryParse(request.Limit, NumberStyles.None, CultureInfo.InvariantCulture, out limit)
                && limit is >= 1 and <= MaxLimit,
                "limit",
                $"The limit is 1 to {MaxLimit}.");
        }

        ErrandListPosition? after = null;
        if (request.Cursor is not null)
        {
            // An invalid status is reported on its own: a cursor can't be checked against it
            validation.Check(
                ErrandListPosition.TryParse(request.Cursor, out after!) && (!statusValid || after.Status == status),
                "cursor",
                "The cursor must be the nextCursor of the previous page, with the same status.");
        }

        validation.ThrowIfInvalid();

        // One more than the page, to know whether there's another one
        var page = await errands.ListAsync(
            new ErrandListQuery(context.GroupId, status, assignee, assigneeId, after, limit + 1, from, to, category),
            cancellationToken);
        var items = page.Take(limit).ToList();
        var nextCursor = page.Count > limit ? ErrandListPosition.Of(items[^1], status).ToCursor() : null;

        return new ErrandListResponse(await responses.BuildAsync(items, cancellationToken), nextCursor);
    }
}

/// <summary><c>POST /api/groups/{groupId}/errands</c>. Notifies the assignee if it isn't the caller.</summary>
public sealed class CreateErrandHandler(
    GroupContext context,
    IGroupRepository groups,
    IErrandRepository errands,
    ErrandResponseBuilder responses,
    IErrandNotifier notifier,
    IReminderScheduler reminders,
    IUnitOfWork unitOfWork,
    TimeProvider time)
{
    public async Task<ErrandResponse> HandleAsync(CreateErrandRequest request, CancellationToken cancellationToken)
    {
        // Tracked: assigning someone, or setting a reminder, saves the group's version too, so it can't race with them
        // leaving or with a change of the group's time zone (PearyDbContext)
        var group = await groups.GetAsync(context.GroupId, cancellationToken)
            ?? throw new NotFoundException($"Group {context.GroupId} was not found.");

        var fields = new ErrandFields(
            request.Title,
            request.Category,
            request.Notes,
            request.AssigneeId,
            request.Date,
            request.StartTime,
            request.EndTime,
            request.Location,
            request.Recurrence,
            request.Reminder);
        var details = fields.Resolve(current: null, group);

        var errand = Errand.Create(context.GroupId, details, context.UserId, time.UtcNow(), group.TimeZone);
        errands.Add(errand);
        await unitOfWork.SaveChangesAsync(cancellationToken);

        if (errand.AssigneeId is { } assignee && assignee != context.UserId)
        {
            await notifier.ErrandAssignedAsync(errand, context.UserId, cancellationToken);
        }

        // Last, so a queue that is down doesn't delay the push
        await reminders.ScheduleAsync([Reminder.ToSchedule(errand)]);

        return await responses.BuildAsync(errand, cancellationToken);
    }
}

/// <summary><c>GET /api/groups/{groupId}/errands/{errandId}</c>.</summary>
public sealed class GetErrandHandler(GroupContext context, IErrandRepository errands, ErrandResponseBuilder responses)
{
    public async Task<ErrandResponse> HandleAsync(Guid errandId, CancellationToken cancellationToken)
    {
        var errand = await errands.ReadAsync(context.GroupId, errandId, cancellationToken)
            ?? throw ErrandNotFound(errandId);

        return await responses.BuildAsync(errand, cancellationToken);
    }

    internal static NotFoundException ErrandNotFound(Guid errandId) => new($"Errand {errandId} was not found.");
}

/// <summary>
/// <c>PATCH /api/groups/{groupId}/errands/{errandId}</c>: 409 if it's done. Notifies a new assignee who isn't the caller.
/// </summary>
public sealed class ChangeErrandHandler(
    GroupContext context,
    IGroupRepository groups,
    IErrandRepository errands,
    ErrandResponseBuilder responses,
    IErrandNotifier notifier,
    IReminderScheduler reminders,
    IUnitOfWork unitOfWork,
    TimeProvider time)
{
    public async Task<ErrandResponse> HandleAsync(
        Guid errandId, ChangeErrandRequest request, CancellationToken cancellationToken)
    {
        var errand = await errands.GetAsync(context.GroupId, errandId, cancellationToken)
            ?? throw GetErrandHandler.ErrandNotFound(errandId);
        // Before validating: whatever was sent, a done errand can't change
        errand.EnsureOpen();

        var assigneeBefore = errand.AssigneeId;
        var fields = new ErrandFields(
            request.Title,
            request.Category,
            request.Notes,
            request.AssigneeId,
            request.Date,
            request.StartTime,
            request.EndTime,
            request.Location,
            request.Recurrence,
            request.Reminder);

        // The group only to assign someone (to check they're a member) or with a reminder (for its time zone), and
        // tracked so its version is saved too and the change can't race with them leaving or with the zone changing
        // (PearyDbContext). Unassigning or any other change needs neither
        Group? group = null;
        if (fields.AssignsSomeone || fields.SetsReminder || errand.Reminder != ErrandReminder.None)
        {
            group = await groups.GetAsync(context.GroupId, cancellationToken)
                ?? throw new NotFoundException($"Group {context.GroupId} was not found.");
        }

        errand.Change(fields.Resolve(errand.Details, group), time.UtcNow(), group?.TimeZone);
        await unitOfWork.SaveChangesAsync(cancellationToken);

        if (errand.AssigneeId is { } assignee && assignee != assigneeBefore && assignee != context.UserId)
        {
            await notifier.ErrandAssignedAsync(errand, context.UserId, cancellationToken);
        }

        // Last, so a queue that is down doesn't delay the push
        await reminders.ScheduleAsync([Reminder.ToSchedule(errand)]);

        return await responses.BuildAsync(errand, cancellationToken);
    }
}

/// <summary><c>DELETE /api/groups/{groupId}/errands/{errandId}</c>.</summary>
public sealed class DeleteErrandHandler(GroupContext context, IErrandRepository errands, IUnitOfWork unitOfWork)
{
    public async Task HandleAsync(Guid errandId, CancellationToken cancellationToken)
    {
        var errand = await errands.GetAsync(context.GroupId, errandId, cancellationToken)
            ?? throw GetErrandHandler.ErrandNotFound(errandId);

        errands.Remove(errand);
        await unitOfWork.SaveChangesAsync(cancellationToken);
    }
}

/// <summary>
/// <c>POST /api/groups/{groupId}/errands/{errandId}/complete</c>: done by the caller; a repeating errand gets its next
/// one, due on the next date that isn't already past in the group's time zone. 409 if it's already done.
/// </summary>
public sealed class CompleteErrandHandler(
    GroupContext context,
    IGroupRepository groups,
    IErrandRepository errands,
    ErrandResponseBuilder responses,
    IReminderScheduler reminders,
    IUnitOfWork unitOfWork,
    TimeProvider time)
{
    public async Task<CompleteErrandResponse> HandleAsync(Guid errandId, CancellationToken cancellationToken)
    {
        var errand = await errands.GetAsync(context.GroupId, errandId, cancellationToken)
            ?? throw GetErrandHandler.ErrandNotFound(errandId);
        var now = time.UtcNow();

        // The group only for its time zone, when a next errand is created. No need to track it against members
        // leaving (PearyDbContext): the next errand copies this one's assignee, and their leaving unassigns this errand
        // too, so the two saves conflict on this errand's version whichever goes first. The next errand's reminder does
        // need it: the zone could change meanwhile
        DateOnly? today = null;
        Group? group = null;
        if (errand.CompletionCreatesNext)
        {
            group = (errand.Reminder == ErrandReminder.None
                    ? await groups.ReadAsync(context.GroupId, cancellationToken)
                    : await groups.GetAsync(context.GroupId, cancellationToken))
                ?? throw new NotFoundException($"Group {context.GroupId} was not found.");
            today = GroupTimeZone.Today(group.TimeZone, now);
        }

        var next = errand.Complete(context.UserId, now, today, group?.TimeZone);
        if (next is not null)
        {
            errands.Add(next);
        }

        await unitOfWork.SaveChangesAsync(cancellationToken);
        if (next is not null)
        {
            await reminders.ScheduleAsync([Reminder.ToSchedule(next)]);
        }

        // Completed again after a reopen: the next errand is the one the first completion created, if it's still there.
        // Changing the series in between clears it (Errand.NextErrandId), so it's never one of an old series
        if (next is null && errand.NextErrandId is { } existing)
        {
            next = await errands.ReadAsync(context.GroupId, existing, cancellationToken);
        }

        IReadOnlyList<Errand> both = next is null ? [errand] : [errand, next];
        var built = await responses.BuildAsync(both, cancellationToken);
        return new CompleteErrandResponse(built[0], next is null ? null : built[1]);
    }
}

/// <summary>
/// <c>POST /api/groups/{groupId}/errands/{errandId}/reopen</c>: undoes a completion (the next errand it created stays).
/// 409 if it's already open.
/// </summary>
public sealed class ReopenErrandHandler(
    GroupContext context,
    IGroupRepository groups,
    IErrandRepository errands,
    ErrandResponseBuilder responses,
    IReminderScheduler reminders,
    IUnitOfWork unitOfWork,
    TimeProvider time)
{
    public async Task<ErrandResponse> HandleAsync(Guid errandId, CancellationToken cancellationToken)
    {
        var errand = await errands.GetAsync(context.GroupId, errandId, cancellationToken)
            ?? throw GetErrandHandler.ErrandNotFound(errandId);

        // The group only for the reminder, which is computed again: the zone may have changed while it was done.
        // Tracked, as when changing an errand
        var group = errand.Reminder == ErrandReminder.None
            ? null
            : await groups.GetAsync(context.GroupId, cancellationToken)
                ?? throw new NotFoundException($"Group {context.GroupId} was not found.");

        errand.Reopen(time.UtcNow(), group?.TimeZone);
        await unitOfWork.SaveChangesAsync(cancellationToken);
        await reminders.ScheduleAsync([Reminder.ToSchedule(errand)]);

        return await responses.BuildAsync(errand, cancellationToken);
    }
}

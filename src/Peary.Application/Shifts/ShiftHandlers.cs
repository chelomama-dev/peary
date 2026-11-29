using Peary.Application.Abstractions;
using Peary.Application.Common;
using Peary.Application.Groups;
using Peary.Domain.Calendar;
using Peary.Domain.Shifts;

namespace Peary.Application.Shifts;

/// <summary>The body of the paint mode.</summary>
public sealed record PaintShiftsRequest(IReadOnlyList<PaintDayRequest?>? Days);

/// <summary>
/// One day: its new type, or an explicit <c>null</c> to clear it. A missing <c>shiftTypeId</c> is a 400, so a client
/// bug can't wipe shifts by accident.
/// </summary>
public sealed record PaintDayRequest(string? Date, Optional<string?> ShiftTypeId);

/// <summary><c>GET /api/me/shifts</c>: the caller's shifts in a range, by date.</summary>
public sealed class ListMyShiftsHandler(ICurrentUser currentUser, IShiftRepository shifts)
{
    public async Task<ShiftListResponse> HandleAsync(DateRangeRequest request, CancellationToken cancellationToken)
    {
        var validation = new Validation();
        var (from, to) = validation.CheckRange(request.From, request.To, required: true);
        validation.ThrowIfInvalid();

        var mine = await shifts.ListAsync(currentUser.ObjectId, from!.Value, to!.Value, cancellationToken);
        return new ShiftListResponse([.. mine.Select(ShiftResponse.Of)]);
    }
}

/// <summary>
/// <c>PUT /api/me/shifts</c>: sets (or clears) the shift of each day sent, all or nothing. Days not sent don't change.
/// </summary>
public sealed class PaintShiftsHandler(
    ICurrentUser currentUser, IShiftTypeRepository types, IShiftRepository shifts, IUnitOfWork unitOfWork)
{
    public const int MaxDays = CalendarDates.MaxDaysApart;

    public async Task HandleAsync(PaintShiftsRequest request, CancellationToken cancellationToken)
    {
        var userId = currentUser.ObjectId;
        var myTypes = (await types.ListAsync(userId, cancellationToken)).Select(t => t.Id).ToHashSet();

        var validation = new Validation();
        var days = request.Days ?? [];
        validation.Check(days.Count is >= 1 and <= MaxDays, "days", $"Send 1 to {MaxDays} days.");
        validation.ThrowIfInvalid();

        var painted = new Dictionary<DateOnly, Guid?>();
        for (var i = 0; i < days.Count; i++)
        {
            var day = days[i];
            var field = $"days[{i}]";
            if (!validation.Passes(day is not null, field, "A day is an object with a date and a shiftTypeId."))
            {
                continue;
            }

            var dateValid = validation.Passes(
                    ContractFormat.TryParseDate(day!.Date, out var date),
                    $"{field}.date",
                    "The date must be a date such as '2026-12-01'.")
                && validation.Passes(
                    CalendarDates.IsWritable(date),
                    $"{field}.date",
                    $"The date must be between {ContractFormat.Format(CalendarDates.MinDate)} and "
                    + $"{ContractFormat.Format(CalendarDates.MaxDate)}.")
                && validation.Passes(!painted.ContainsKey(date), $"{field}.date", "Each date can be sent only once.");

            Guid? typeId = null;
            if (!day.ShiftTypeId.IsSet)
            {
                validation.Check(false, $"{field}.shiftTypeId", "Send a shift type, or null to clear the day.");
            }
            else if (day.ShiftTypeId.Value is not null)
            {
                var typeValid = Guid.TryParse(day.ShiftTypeId.Value, out var parsed) && myTypes.Contains(parsed);
                validation.Check(typeValid, $"{field}.shiftTypeId", "The shift type must be one of yours.");
                typeId = parsed;
            }

            if (dateValid)
            {
                painted[date] = typeId;
            }
        }

        validation.ThrowIfInvalid();

        var existing = (await shifts.GetOnDatesAsync(userId, painted.Keys, cancellationToken))
            .ToDictionary(s => s.Date);
        foreach (var (date, typeId) in painted)
        {
            var shift = existing.GetValueOrDefault(date);
            switch (shift, typeId)
            {
                case (null, null):
                    break;
                case (null, { } newType):
                    shifts.Add(Shift.Paint(userId, date, newType));
                    break;
                case ({ } old, null):
                    shifts.Remove(old);
                    break;
                case ({ } old, { } newType):
                    old.Repaint(newType);
                    break;
            }
        }

        await unitOfWork.SaveChangesAsync(cancellationToken);
    }
}

/// <summary>
/// <c>GET /api/groups/{groupId}/shifts</c>: the shifts of the members who share them with the group (ADR 0004),
/// members in the order of the group object, each with only the types they use in the range.
/// </summary>
public sealed class ListGroupShiftsHandler(
    GroupContext context, IGroupRepository groups, IShiftRepository shifts, IUserRepository users)
{
    public async Task<GroupShiftsResponse> HandleAsync(DateRangeRequest request, CancellationToken cancellationToken)
    {
        var validation = new Validation();
        var (from, to) = validation.CheckRange(request.From, request.To, required: true);
        validation.ThrowIfInvalid();

        var group = await groups.ReadAsync(context.GroupId, cancellationToken)
            ?? throw new NotFoundException($"Group {context.GroupId} was not found.");
        var sharing = group.Members
            .Where(m => m.SharesShifts)
            .OrderBy(m => m.JoinedAt)
            .ThenBy(m => m.UserId)
            .ToList();
        if (sharing.Count == 0)
        {
            return new GroupShiftsResponse([]);
        }

        var shared = await shifts.ListSharedWithGroupAsync(context.GroupId, from!.Value, to!.Value, cancellationToken);
        var byUser = shared.ToLookup(s => s.Shift.UserId);
        var names = await users.GetNamesAsync([.. sharing.Select(m => m.UserId)], cancellationToken);

        return new GroupShiftsResponse(
        [
            .. sharing.Select(m =>
            {
                // The shifts come only through the memberships that share (ADR 0004); a member with none in the range
                // (or who stopped sharing in between) comes with empty lists
                var theirs = byUser[m.UserId].ToList();
                return new MemberShiftsResponse(
                    m.UserId,
                    names.GetValueOrDefault(m.UserId),
                    [
                        .. theirs.Select(s => s.Type)
                            .DistinctBy(t => t.Id)
                            .OrderBy(t => t.Name, StringComparer.InvariantCultureIgnoreCase)
                            .ThenBy(t => t.Id)
                            .Select(ShiftTypeResponse.Of),
                    ],
                    [.. theirs.Select(s => s.Shift).OrderBy(s => s.Date).Select(ShiftResponse.Of)]);
            }),
        ]);
    }
}

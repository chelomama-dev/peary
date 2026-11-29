using Peary.Application.Common;
using Peary.Domain.Shifts;

namespace Peary.Application.Shifts;

/// <summary>The shift type object of the contract.</summary>
public sealed record ShiftTypeResponse(
    Guid ShiftTypeId, string Name, string Code, string Color, string? StartTime, string? EndTime)
{
    public static ShiftTypeResponse Of(ShiftType type) => new(
        type.Id,
        type.Name,
        type.Code,
        type.Color,
        type.StartTime is { } start ? ContractFormat.Format(start) : null,
        type.EndTime is { } end ? ContractFormat.Format(end) : null);
}

public sealed record ShiftTypeListResponse(IReadOnlyList<ShiftTypeResponse> Items);

/// <summary>A painted day.</summary>
public sealed record ShiftResponse(string Date, Guid ShiftTypeId)
{
    public static ShiftResponse Of(Shift shift) => new(ContractFormat.Format(shift.Date), shift.ShiftTypeId);
}

public sealed record ShiftListResponse(IReadOnlyList<ShiftResponse> Items);

/// <summary>The query string of the shift lists: required dates, both included.</summary>
public sealed record DateRangeRequest(string? From, string? To);

/// <summary>The shifts a member shares with a group.</summary>
public sealed record MemberShiftsResponse(
    Guid UserId, string? Name, IReadOnlyList<ShiftTypeResponse> ShiftTypes, IReadOnlyList<ShiftResponse> Days);

public sealed record GroupShiftsResponse(IReadOnlyList<MemberShiftsResponse> Members);

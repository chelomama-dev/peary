using Peary.Application.Abstractions;
using Peary.Application.Common;
using Peary.Application.Users;
using Peary.Domain.Shifts;

namespace Peary.Application.Shifts;

/// <summary>Every field but the id; <c>startTime</c> and <c>endTime</c> both or neither.</summary>
public sealed record CreateShiftTypeRequest(
    string? Name, string? Code, string? Color, string? StartTime, string? EndTime);

/// <summary>Only the fields that change. <c>name</c>, <c>code</c> and <c>color</c> aren't nullable (<c>null</c> means
/// "not sent"); the times are cleared with <c>null</c>, both at once.</summary>
public sealed record ChangeShiftTypeRequest(
    Optional<string?> Name,
    Optional<string?> Code,
    Optional<string?> Color,
    Optional<string?> StartTime,
    Optional<string?> EndTime);

/// <summary><c>GET /api/me/shift-types</c>: the caller's types, by name.</summary>
public sealed class ListShiftTypesHandler(ICurrentUser currentUser, IShiftTypeRepository types)
{
    public async Task<ShiftTypeListResponse> HandleAsync(CancellationToken cancellationToken) =>
        new([.. (await types.ListAsync(currentUser.ObjectId, cancellationToken)).Select(ShiftTypeResponse.Of)]);
}

/// <summary><c>POST /api/me/shift-types</c>. 409 on the 21st type.</summary>
public sealed class CreateShiftTypeHandler(
    CurrentUserProvisioner provisioner, IShiftTypeRepository types, IUnitOfWork unitOfWork, TimeProvider time)
{
    public async Task<ShiftTypeResponse> HandleAsync(CreateShiftTypeRequest request, CancellationToken cancellationToken)
    {
        var me = await provisioner.EnsureAsync(cancellationToken);
        var mine = await types.ListAsync(me.Id, cancellationToken);

        var fields = new ShiftTypeFields(request.Name, request.Code, request.Color, request.StartTime, request.EndTime);
        var details = fields.Resolve(current: null, mine);

        var type = ShiftType.Create(me.Id, details, mine.Count, time.UtcNow());
        types.Add(type);
        await unitOfWork.SaveChangesAsync(cancellationToken);

        return ShiftTypeResponse.Of(type);
    }
}

/// <summary><c>PATCH /api/me/shift-types/{shiftTypeId}</c>. The days painted with it change with it.</summary>
public sealed class ChangeShiftTypeHandler(ICurrentUser currentUser, IShiftTypeRepository types, IUnitOfWork unitOfWork)
{
    public async Task<ShiftTypeResponse> HandleAsync(
        Guid shiftTypeId, ChangeShiftTypeRequest request, CancellationToken cancellationToken)
    {
        var type = await types.GetAsync(currentUser.ObjectId, shiftTypeId, cancellationToken)
            ?? throw ShiftTypeNotFound(shiftTypeId);
        var mine = await types.ListAsync(currentUser.ObjectId, cancellationToken);

        var fields = new ShiftTypeFields(request.Name, request.Code, request.Color, request.StartTime, request.EndTime);
        type.Change(fields.Resolve(type, mine));
        await unitOfWork.SaveChangesAsync(cancellationToken);

        return ShiftTypeResponse.Of(type);
    }

    internal static NotFoundException ShiftTypeNotFound(Guid shiftTypeId) => new($"Shift type {shiftTypeId} was not found.");
}

/// <summary><c>DELETE /api/me/shift-types/{shiftTypeId}</c>: the type and every shift of it.</summary>
public sealed class DeleteShiftTypeHandler(ICurrentUser currentUser, IShiftTypeRepository types, IUnitOfWork unitOfWork)
{
    public async Task HandleAsync(Guid shiftTypeId, CancellationToken cancellationToken)
    {
        var type = await types.GetAsync(currentUser.ObjectId, shiftTypeId, cancellationToken)
            ?? throw ChangeShiftTypeHandler.ShiftTypeNotFound(shiftTypeId);

        types.Remove(type);
        await unitOfWork.SaveChangesAsync(cancellationToken);
    }
}

/// <summary>The fields of a create or PATCH body, as sent, checked as a whole (one 400 with every error).</summary>
internal sealed record ShiftTypeFields(
    Optional<string?> Name,
    Optional<string?> Code,
    Optional<string?> Color,
    Optional<string?> StartTime,
    Optional<string?> EndTime)
{
    /// <param name="current">The type being changed; null for a new one.</param>
    /// <param name="mine">All the user's types, for the unique name.</param>
    /// <exception cref="ValidationException">With every error at once, by contract field name.</exception>
    public ShiftTypeDetails Resolve(ShiftType? current, IReadOnlyList<ShiftType> mine)
    {
        var validation = new Validation();
        var creating = current is null;

        // Name, code and color aren't nullable: null means "not sent" in a PATCH
        var name = (Name.Value ?? current?.Name)?.Trim();
        if (validation.Required(creating, Name.Value, "name")
            && validation.Passes(
                name?.Length is > 0 and <= ShiftType.NameMaxLength,
                "name",
                $"The name has 1 to {ShiftType.NameMaxLength} characters."))
        {
            validation.Check(
                !mine.Any(t => t.Id != current?.Id && string.Equals(t.Name, name, StringComparison.OrdinalIgnoreCase)),
                "name",
                "You already have a shift type with that name.");
        }

        var code = (Code.Value ?? current?.Code)?.Trim();
        if (validation.Required(creating, Code.Value, "code"))
        {
            validation.Check(
                code?.Length is > 0 and <= ShiftType.CodeMaxLength,
                "code",
                $"The code has 1 to {ShiftType.CodeMaxLength} characters.");
        }

        var color = Color.Value ?? current?.Color;
        if (validation.Required(creating, Color.Value, "color"))
        {
            validation.Check(ShiftType.IsColor(color), "color", "The color must be '#RRGGBB', such as '#F4A261'.");
        }

        var (startTime, startValid) = validation.CheckTime(StartTime, current?.StartTime, "startTime");
        var (endTime, endValid) = validation.CheckTime(EndTime, current?.EndTime, "endTime");
        if (startValid && endValid && startTime is null != endTime is null)
        {
            validation.Check(false, startTime is null ? "startTime" : "endTime",
                "A shift type has both a start and an end time, or neither.");
        }

        validation.ThrowIfInvalid();
        return new ShiftTypeDetails(name!, code!, color!, startTime, endTime);
    }
}

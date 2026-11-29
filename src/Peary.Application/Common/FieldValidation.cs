namespace Peary.Application.Common;

/// <summary>Checks shared by the create and PATCH bodies.</summary>
internal static class FieldValidation
{
    /// <summary>
    /// When creating, a missing (or null) required field is an error. Returns whether to go on checking it.
    /// </summary>
    public static bool Required(this Validation validation, bool creating, string? sent, string field) =>
        validation.Passes(!creating || sent is not null, field, $"'{field}' is required.");

    /// <summary>
    /// A nullable time of day of a PATCH (or create) body: <paramref name="current"/> if not sent, null if sent as
    /// <c>null</c>. Returns whether it was valid.
    /// </summary>
    public static (TimeOnly? Time, bool Valid) CheckTime(
        this Validation validation, Optional<string?> field, TimeOnly? current, string name)
    {
        if (!field.IsSet)
        {
            return (current, true);
        }

        if (field.Value is null)
        {
            return (null, true);
        }

        var valid = validation.Passes(
            ContractFormat.TryParseTime(field.Value, out var time),
            name,
            $"'{name}' must be a time of day such as '17:30'.");
        return (valid ? time : null, valid);
    }
}

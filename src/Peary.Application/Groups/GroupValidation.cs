using Peary.Application.Common;
using Peary.Domain.Groups;

namespace Peary.Application.Groups;

internal static class GroupValidation
{
    public static Validation CheckName(this Validation validation, string? name) => validation.Check(
        !string.IsNullOrWhiteSpace(name) && name.Trim().Length <= Group.NameMaxLength,
        "name",
        $"The name has 1 to {Group.NameMaxLength} characters.");

    public static Validation CheckTimeZone(this Validation validation, string? timeZone) => validation.Check(
        GroupTimeZone.IsValid(timeZone),
        "timeZone",
        "The time zone must be an IANA name, such as 'Europe/Madrid'.");
}

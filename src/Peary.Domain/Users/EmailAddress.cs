using System.Net.Mail;

namespace Peary.Domain.Users;

/// <summary>Email addresses are compared trimmed and lowercased everywhere (ADR 0002).</summary>
public static class EmailAddress
{
    public static string? Normalize(string? email)
    {
        var normalized = email?.Trim().ToLowerInvariant();
        return string.IsNullOrEmpty(normalized) ? null : normalized;
    }

    /// <summary>A plain address (<c>name@domain</c>), with no display name, that fits in the column.</summary>
    public static bool IsValid(string? email)
    {
        var normalized = Normalize(email);
        return normalized is not null
            && normalized.Length <= User.EmailMaxLength
            && MailAddress.TryCreate(normalized, out var address)
            && address.Address == normalized
            && address.Host.Contains('.', StringComparison.Ordinal);
    }
}

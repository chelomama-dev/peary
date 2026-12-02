using Microsoft.Extensions.Configuration;

namespace Peary.Infrastructure.Identity;

/// <summary>
/// The app registration that may delete users in the Entra External ID tenant through Microsoft Graph (ADR 0007):
/// application permissions <c>User.ReadWrite.All</c> and <c>User.DeleteRestore.All</c>, with admin consent. The
/// <c>Entra:Graph</c> section, from user secrets or the environment: never in the repository.
/// </summary>
public sealed record GraphOptions(string? TenantId, string? ClientId, string? ClientSecret)
{
    public const string SectionName = "Entra:Graph";

    public bool IsComplete =>
        !string.IsNullOrWhiteSpace(TenantId)
        && !string.IsNullOrWhiteSpace(ClientId)
        && !string.IsNullOrWhiteSpace(ClientSecret);

    public static GraphOptions From(IConfiguration configuration)
    {
        var section = configuration.GetSection(SectionName);
        return new GraphOptions(section["TenantId"], section["ClientId"], section["ClientSecret"]);
    }
}

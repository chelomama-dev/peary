namespace Peary.Application.Invitations;

/// <summary>An invitation as the group's admins see it.</summary>
public sealed record InvitationResponse(
    Guid InvitationId, string Email, string? InvitedBy, DateTime CreatedAt, DateTime ExpiresAt);

public sealed record InvitationListResponse(IReadOnlyList<InvitationResponse> Items);

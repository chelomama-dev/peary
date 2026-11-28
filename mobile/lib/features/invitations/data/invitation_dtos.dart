import 'package:json_annotation/json_annotation.dart';

import '../../../core/api/api_exception.dart';

part 'invitation_dtos.g.dart';

/// User-facing Spanish message when accepting or declining an invitation fails.
///
/// Per `docs/api.md`, `404` means the invitation does not exist, expired, was
/// cancelled, or does not belong to the caller's email.
String invitationActionErrorMessage(Object error) {
  if (error is ApiException && error.isNotFound) {
    return 'Esta invitación ya no está disponible.';
  }
  return userErrorMessage(error);
}

final RegExp _invitationEmailRegex = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');

/// Validates an invitation email address and returns a Spanish error message,
/// or `null` when valid.
String? validateInvitationEmail(String? value) {
  final trimmed = value?.trim() ?? '';
  if (trimmed.isEmpty) {
    return 'Introduce un correo electrónico.';
  }
  if (trimmed.length > 254 ||
      trimmed.contains('..') ||
      trimmed.startsWith('.') ||
      trimmed.endsWith('.') ||
      !_invitationEmailRegex.hasMatch(trimmed)) {
    return 'Introduce un correo electrónico válido.';
  }
  return null;
}

/// An open invitation to a group, as seen by the group's admins.
@JsonSerializable()
class GroupInvitation {
  const GroupInvitation({
    required this.invitationId,
    required this.email,
    required this.invitedBy,
    required this.createdAt,
    required this.expiresAt,
  });

  factory GroupInvitation.fromJson(Map<String, dynamic> json) =>
      _$GroupInvitationFromJson(json);

  final String invitationId;
  final String email;
  final String? invitedBy;
  final DateTime createdAt;
  final DateTime expiresAt;

  String get inviterDisplayName {
    final trimmed = invitedBy?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      return trimmed;
    }
    return 'Alguien';
  }

  Map<String, dynamic> toJson() => _$GroupInvitationToJson(this);
}

@JsonSerializable()
class GroupInvitationsResponse {
  const GroupInvitationsResponse({
    required this.items,
  });

  factory GroupInvitationsResponse.fromJson(Map<String, dynamic> json) =>
      _$GroupInvitationsResponseFromJson(json);

  final List<GroupInvitation> items;

  Map<String, dynamic> toJson() => _$GroupInvitationsResponseToJson(this);
}

@JsonSerializable()
class CreateInvitationRequest {
  const CreateInvitationRequest({
    required this.email,
  });

  factory CreateInvitationRequest.fromJson(Map<String, dynamic> json) =>
      _$CreateInvitationRequestFromJson(json);

  final String email;

  Map<String, dynamic> toJson() => _$CreateInvitationRequestToJson(this);
}

/// Result of `POST /api/groups/{groupId}/invitations`.
///
/// `isRenewed` is `true` when the API returned `200 OK` (renewing an existing
/// open invitation) and `false` when it returned `201 Created`.
class CreateInvitationResult {
  const CreateInvitationResult({
    required this.invitation,
    required this.isRenewed,
  });

  final GroupInvitation invitation;
  final bool isRenewed;
}

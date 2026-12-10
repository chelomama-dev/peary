import 'package:json_annotation/json_annotation.dart';

part 'user_ref.g.dart';

/// `{ userId, name }`, as the API names a person (`assignee`, `createdBy`,
/// `completedBy`, `uploadedBy`).
@JsonSerializable()
class UserRef {
  const UserRef({
    required this.userId,
    required this.name,
  });

  factory UserRef.fromJson(Map<String, dynamic> json) =>
      _$UserRefFromJson(json);

  final String userId;
  final String? name;

  String get displayName {
    final trimmed = name?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      return trimmed;
    }
    return 'Sin nombre';
  }

  Map<String, dynamic> toJson() => _$UserRefToJson(this);
}

/// The author of something (`createdBy`, `completedBy`, `uploadedBy`), who is
/// `null` once they delete their account.
extension AuthorName on UserRef? {
  String get authorName => this?.displayName ?? 'Cuenta eliminada';
}

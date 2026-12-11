import 'package:json_annotation/json_annotation.dart';

part 'group_dtos.g.dart';

enum GroupRole {
  @JsonValue('admin')
  admin,
  @JsonValue('member')
  member;

  String get apiValue => switch (this) {
        GroupRole.admin => 'admin',
        GroupRole.member => 'member',
      };

  String get labelEs => switch (this) {
        GroupRole.admin => 'Administrador',
        GroupRole.member => 'Miembro',
      };
}

@JsonSerializable()
class GroupMember {
  const GroupMember({
    required this.userId,
    required this.name,
    required this.email,
    required this.role,
    required this.joinedAt,
    this.sharesShifts = false,
    this.sharesLocation = false,
  });

  factory GroupMember.fromJson(Map<String, dynamic> json) =>
      _$GroupMemberFromJson(json);

  final String userId;
  final String? name;
  final String? email;
  final GroupRole role;
  final DateTime joinedAt;

  /// Whether this member shares their work shifts with the group (v0.2).
  @JsonKey(defaultValue: false)
  final bool sharesShifts;

  /// Whether this member shares their location with the group (v0.4).
  @JsonKey(defaultValue: false)
  final bool sharesLocation;

  GroupMember copyWith({
    GroupRole? role,
    bool? sharesShifts,
    bool? sharesLocation,
  }) =>
      GroupMember(
        userId: userId,
        name: name,
        email: email,
        role: role ?? this.role,
        joinedAt: joinedAt,
        sharesShifts: sharesShifts ?? this.sharesShifts,
        sharesLocation: sharesLocation ?? this.sharesLocation,
      );

  String get displayName {
    final trimmedName = name?.trim();
    if (trimmedName != null && trimmedName.isNotEmpty) {
      return trimmedName;
    }
    final trimmedEmail = email?.trim();
    if (trimmedEmail != null && trimmedEmail.isNotEmpty) {
      return trimmedEmail;
    }
    return 'Sin nombre';
  }

  Map<String, dynamic> toJson() => _$GroupMemberToJson(this);
}

@JsonSerializable()
class GroupDetail {
  const GroupDetail({
    required this.groupId,
    required this.name,
    required this.timeZone,
    required this.myRole,
    required this.members,
    required this.createdAt,
  });

  factory GroupDetail.fromJson(Map<String, dynamic> json) =>
      _$GroupDetailFromJson(json);

  final String groupId;
  final String name;
  final String timeZone;
  final GroupRole myRole;
  final List<GroupMember> members;
  final DateTime createdAt;

  bool get isAdmin => myRole == GroupRole.admin;

  Map<String, dynamic> toJson() => _$GroupDetailToJson(this);
}

@JsonSerializable()
class CreateGroupRequest {
  const CreateGroupRequest({
    required this.name,
    required this.timeZone,
  });

  factory CreateGroupRequest.fromJson(Map<String, dynamic> json) =>
      _$CreateGroupRequestFromJson(json);

  final String name;
  final String timeZone;

  Map<String, dynamic> toJson() => _$CreateGroupRequestToJson(this);
}

/// PATCH payload for `PATCH /api/groups/{groupId}`.
///
/// Only fields that change are included in [toJson].
class UpdateGroupRequest {
  const UpdateGroupRequest({
    this.name,
    this.timeZone,
  });

  final String? name;
  final String? timeZone;

  bool get isEmpty => name == null && timeZone == null;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      if (name != null) 'name': name,
      if (timeZone != null) 'timeZone': timeZone,
    };
  }
}

@JsonSerializable()
class UpdateMemberRoleRequest {
  const UpdateMemberRoleRequest({
    required this.role,
  });

  factory UpdateMemberRoleRequest.fromJson(Map<String, dynamic> json) =>
      _$UpdateMemberRoleRequestFromJson(json);

  final GroupRole role;

  Map<String, dynamic> toJson() => _$UpdateMemberRoleRequestToJson(this);
}

/// PATCH payload for `PATCH /api/groups/{groupId}/membership`: the caller's
/// own settings in the group. Only the fields that change are sent; neither
/// is nullable, so a missing one means "not sent".
@JsonSerializable(includeIfNull: false)
class UpdateMembershipRequest {
  const UpdateMembershipRequest({this.sharesShifts, this.sharesLocation});

  factory UpdateMembershipRequest.fromJson(Map<String, dynamic> json) =>
      _$UpdateMembershipRequestFromJson(json);

  final bool? sharesShifts;
  final bool? sharesLocation;

  Map<String, dynamic> toJson() => _$UpdateMembershipRequestToJson(this);
}

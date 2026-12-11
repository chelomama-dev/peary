import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;

import '../api/api_exception.dart';
import '../formatting/date_formatting.dart';
import '../models/patch_field.dart';
import '../models/user_ref.dart';
import '../../features/attachments/data/attachment_dtos.dart';
import '../../features/calendar/data/shift_dtos.dart';
import '../../features/calendar/data/shift_validation.dart';
import '../../features/errands/data/errand_dtos.dart';
import '../../features/errands/data/errand_grouping.dart';
import '../../features/errands/data/errand_validation.dart';
import '../../features/errands/data/errands_repository.dart';
import '../../features/groups/data/group_dtos.dart';
import '../../features/invitations/data/invitation_dtos.dart';
import '../../features/location/data/location_dtos.dart';
import '../../features/me/data/me_dtos.dart';

part 'demo_attachments.dart';
part 'demo_calendar.dart';
part 'demo_errands.dart';
part 'demo_location.dart';

/// Shared in-memory store backing the demo repositories when `DEMO=true`.
///
/// All fixtures are made up and shaped after the examples in `docs/api.md`.
class DemoStore
    with _DemoCalendar, _DemoErrands, _DemoAttachments, _DemoLocation {
  DemoStore({
    DateTime? now,
    DateTime Function()? clock,
    bool startWithoutGroups = false,
  })  : _fixedNow = now,
        _clockProvider = clock {
    _seed(startWithoutGroups: startWithoutGroups);
    _seedErrands(withGroups: !startWithoutGroups);
    _seedAttachments();
    _seedCalendar();
    _seedLocations();
  }

  static const String currentUserId = '6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c';
  static const String currentUserName = 'Roberto';
  static const String currentUserEmail = 'roberto@example.com';

  static const String luciaUserId = '7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d';
  static const String pabloUserId = '8d3f4e0a-7b2c-4e3a-9c9d-4f5a6b7c8d9e';

  static const String casaGroupId = '0c9a7e52-3b1f-4d6a-8e2c-1f2a3b4c5d6e';
  static const String playaGroupId = '2e3f4a5b-6c7d-4e8f-9a0b-1c2d3e4f5a6b';
  static const String abuelaGroupId = '1d2e3f4a-5b6c-4d7e-8f9a-0b1c2d3e4f5a';
  static const String abuelaInvitationId =
      '9e8d7c6b-5a4f-4e3d-2c1b-0a9f8e7d6c5b';
  static const String martaInvitationId =
      'a1b2c3d4-5e6f-4a7b-8c9d-0e1f2a3b4c5d';

  @override
  final Map<String, GroupDetail> _groups = {};

  final DateTime? _fixedNow;
  final DateTime Function()? _clockProvider;
  int _idCounter = 1;

  final Map<String, GroupDetail> _invitedGroups = {};
  final List<PendingInvitation> _invitations = [];
  final Map<String, List<GroupInvitation>> _groupInvitationsByGroup = {};

  @override
  DateTime get _now => _clockProvider?.call() ?? _fixedNow ?? DateTime.now();

  @override
  String _nextId(String prefix) {
    final n = (_idCounter++).toString().padLeft(4, '0');
    return '00000000-0000-4000-8000-$prefix$n';
  }

  void _seed({required bool startWithoutGroups}) {
    final nowUtc = _now.toUtc();
    if (!startWithoutGroups) {
      _groups[casaGroupId] = GroupDetail(
        groupId: casaGroupId,
        name: 'Casa',
        timeZone: 'Europe/Madrid',
        myRole: GroupRole.admin,
        createdAt: nowUtc.subtract(const Duration(days: 30)),
        members: [
          GroupMember(
            userId: currentUserId,
            name: currentUserName,
            email: currentUserEmail,
            role: GroupRole.admin,
            joinedAt: nowUtc.subtract(const Duration(days: 30)),
          ),
          GroupMember(
            userId: luciaUserId,
            name: 'Lucía',
            email: 'lucia@example.com',
            role: GroupRole.member,
            joinedAt: nowUtc.subtract(const Duration(days: 29)),
            sharesShifts: true,
            sharesLocation: true,
          ),
          GroupMember(
            userId: pabloUserId,
            name: 'Pablo',
            email: 'pablo@example.com',
            role: GroupRole.member,
            joinedAt: nowUtc.subtract(const Duration(days: 20)),
            sharesLocation: true,
          ),
        ],
      );

      _groups[playaGroupId] = GroupDetail(
        groupId: playaGroupId,
        name: 'Casa de la playa',
        timeZone: 'Europe/Madrid',
        myRole: GroupRole.member,
        createdAt: nowUtc.subtract(const Duration(days: 14)),
        members: [
          GroupMember(
            userId: luciaUserId,
            name: 'Lucía',
            email: 'lucia@example.com',
            role: GroupRole.admin,
            joinedAt: nowUtc.subtract(const Duration(days: 14)),
          ),
          GroupMember(
            userId: currentUserId,
            name: currentUserName,
            email: currentUserEmail,
            role: GroupRole.member,
            joinedAt: nowUtc.subtract(const Duration(days: 13)),
          ),
        ],
      );

      _groupInvitationsByGroup[casaGroupId] = [
        GroupInvitation(
          invitationId: martaInvitationId,
          email: 'marta@example.com',
          invitedBy: currentUserName,
          createdAt: nowUtc.subtract(const Duration(days: 1)),
          expiresAt: nowUtc.add(const Duration(days: 6)),
        ),
      ];
      _groupInvitationsByGroup[playaGroupId] = [];

    }

    _invitations.add(
      PendingInvitation(
        invitationId: abuelaInvitationId,
        group: const InvitationGroup(
          groupId: abuelaGroupId,
          name: 'Piso de la abuela',
        ),
        invitedBy: 'Lucía',
        expiresAt: nowUtc.add(const Duration(days: 7)),
      ),
    );

    _invitedGroups[abuelaGroupId] = GroupDetail(
      groupId: abuelaGroupId,
      name: 'Piso de la abuela',
      timeZone: 'Europe/Madrid',
      myRole: GroupRole.member,
      createdAt: nowUtc.subtract(const Duration(days: 10)),
      members: [
        GroupMember(
          userId: luciaUserId,
          name: 'Lucía',
          email: 'lucia@example.com',
          role: GroupRole.admin,
          joinedAt: nowUtc.subtract(const Duration(days: 10)),
        ),
      ],
    );
  }

  MeResponse getMe() {
    final nowUtc = _now.toUtc();
    final memberGroups = _groups.values
        .where((g) => g.members.any((m) => m.userId == currentUserId))
        .toList();
    final memberGroupIds = memberGroups.map((g) => g.groupId).toSet();
    final summaries = memberGroups
        .map(
          (g) => GroupSummary(
            groupId: g.groupId,
            name: g.name,
            role: g.myRole,
            memberCount: g.members.length,
            sharesLocation: g.members.any(
              (m) => m.userId == currentUserId && m.sharesLocation,
            ),
          ),
        )
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    final openInvitations = _invitations
        .where(
          (inv) =>
              inv.expiresAt.isAfter(nowUtc) &&
              !memberGroupIds.contains(inv.group.groupId),
        )
        .toList()
      ..sort((a, b) => b.expiresAt.compareTo(a.expiresAt));

    return MeResponse(
      userId: currentUserId,
      name: currentUserName,
      email: currentUserEmail,
      groups: summaries,
      invitations: List.unmodifiable(openInvitations),
    );
  }

  @override
  GroupDetail getGroup(String groupId) {
    final group = _groups[groupId];
    if (group == null || !group.members.any((m) => m.userId == currentUserId)) {
      throw const ApiException(
        statusCode: 404,
        message: 'No se ha encontrado el grupo.',
      );
    }
    return group;
  }

  @visibleForTesting
  GroupDetail? debugPeekGroup(String groupId) => _groups[groupId];

  GroupDetail createGroup(CreateGroupRequest request) {
    final trimmedName = request.name.trim();
    if (trimmedName.isEmpty || trimmedName.length > 60) {
      throw const ApiException(
        statusCode: 400,
        message: 'El nombre del grupo debe tener entre 1 y 60 caracteres.',
      );
    }
    final nowUtc = _now.toUtc();
    final groupId = _nextId('00001000');
    final created = GroupDetail(
      groupId: groupId,
      name: trimmedName,
      timeZone: request.timeZone,
      myRole: GroupRole.admin,
      createdAt: nowUtc,
      members: [
        GroupMember(
          userId: currentUserId,
          name: currentUserName,
          email: currentUserEmail,
          role: GroupRole.admin,
          joinedAt: nowUtc,
        ),
      ],
    );
    _groups[groupId] = created;
    _groupInvitationsByGroup[groupId] = [];
    return created;
  }

  GroupDetail updateGroup(String groupId, UpdateGroupRequest request) {
    final group = getGroup(groupId);
    _requireAdmin(group);

    String nextName = group.name;
    if (request.name != null) {
      final trimmed = request.name!.trim();
      if (trimmed.isEmpty || trimmed.length > 60) {
        throw const ApiException(
          statusCode: 400,
          message: 'El nombre del grupo debe tener entre 1 y 60 caracteres.',
        );
      }
      nextName = trimmed;
    }

    String nextTimeZone = group.timeZone;
    if (request.timeZone != null) {
      final trimmedTz = request.timeZone!.trim();
      if (trimmedTz.isEmpty) {
        throw const ApiException(
          statusCode: 400,
          message: 'La zona horaria no es válida.',
        );
      }
      nextTimeZone = trimmedTz;
    }

    final updated = GroupDetail(
      groupId: group.groupId,
      name: nextName,
      timeZone: nextTimeZone,
      myRole: group.myRole,
      members: group.members,
      createdAt: group.createdAt,
    );
    _groups[groupId] = updated;
    return updated;
  }

  GroupDetail updateMemberRole(
    String groupId,
    String userId,
    UpdateMemberRoleRequest request,
  ) {
    final group = getGroup(groupId);
    _requireAdmin(group);

    final index = group.members.indexWhere((m) => m.userId == userId);
    if (index == -1) {
      throw const ApiException(
        statusCode: 404,
        message: 'No se ha encontrado el miembro en el grupo.',
      );
    }

    final target = group.members[index];
    if (target.role == GroupRole.admin && request.role == GroupRole.member) {
      final adminCount =
          group.members.where((m) => m.role == GroupRole.admin).length;
      if (adminCount <= 1) {
        throw const ApiException(
          statusCode: 409,
          detail: 'No puedes dejar el grupo sin administradores.',
          message: 'No puedes dejar el grupo sin administradores.',
        );
      }
    }

    final updatedMembers = [...group.members];
    updatedMembers[index] = target.copyWith(role: request.role);

    final updated = GroupDetail(
      groupId: group.groupId,
      name: group.name,
      timeZone: group.timeZone,
      myRole: userId == currentUserId ? request.role : group.myRole,
      members: updatedMembers,
      createdAt: group.createdAt,
    );
    _groups[groupId] = updated;
    return updated;
  }

  void removeMember(String groupId, String userId) {
    final group = getGroup(groupId);
    final isSelf = userId == currentUserId;
    if (!isSelf) {
      _requireAdmin(group);
    }

    final index = group.members.indexWhere((m) => m.userId == userId);
    if (index == -1) {
      throw const ApiException(
        statusCode: 404,
        message: 'No se ha encontrado el miembro en el grupo.',
      );
    }

    // If the last member leaves, delete the group and all its data.
    if (group.members.length == 1) {
      _deleteGroup(groupId);
      return;
    }

    final target = group.members[index];
    if (target.role == GroupRole.admin) {
      final adminCount =
          group.members.where((m) => m.role == GroupRole.admin).length;
      if (adminCount <= 1) {
        throw const ApiException(
          statusCode: 409,
          detail:
              'Eres el último administrador. Haz administrador a otro miembro antes de salir.',
          message:
              'Eres el último administrador. Haz administrador a otro miembro antes de salir.',
        );
      }
    }

    _leaveGroup(group, userId);
  }

  void _deleteGroup(String groupId) {
    _groups.remove(groupId);
    _forgetMyLocationIfNotShared();
    _groupInvitationsByGroup.remove(groupId);
    for (final errand in _errandsByGroup.remove(groupId) ?? const <Errand>[]) {
      _forgetErrand(errand.errandId);
    }
  }

  /// [userId] stops being a member of [group], which keeps other members.
  void _leaveGroup(GroupDetail group, String userId) {
    final groupId = group.groupId;
    _unassignErrands(groupId, userId);

    final remainingMembers = [
      for (final member in group.members)
        if (member.userId != userId) member,
    ];
    _groups[groupId] = GroupDetail(
      groupId: group.groupId,
      name: group.name,
      timeZone: group.timeZone,
      myRole: group.myRole,
      members: remainingMembers,
      createdAt: group.createdAt,
    );
    _forgetMyLocationIfNotShared();
  }

  /// Deletes the demo user's account as `docs/api.md` says: their own data
  /// goes, and what they created in shared groups stays without an author.
  void deleteAccount() {
    for (final group in _groups.values.toList()) {
      if (!group.members.any((m) => m.userId == currentUserId)) continue;
      if (group.members.length == 1) {
        _deleteGroup(group.groupId);
      } else {
        _leaveGroup(_withAnotherAdmin(group), currentUserId);
      }
    }
    _anonymiseErrands();
    _anonymiseInvitations();
    _anonymiseUploads();
    _deleteMyCalendarData();
    deleteMyLocation();
  }

  /// If the current user is the only admin of [group], the member who has been
  /// in it the longest becomes one (on a tie, the lowest `userId`).
  GroupDetail _withAnotherAdmin(GroupDetail group) {
    final others = [
      for (final member in group.members)
        if (member.userId != currentUserId) member,
    ];
    if (others.any((m) => m.role == GroupRole.admin)) return group;
    others.sort((a, b) {
      final byJoin = a.joinedAt.compareTo(b.joinedAt);
      return byJoin != 0 ? byJoin : a.userId.compareTo(b.userId);
    });
    final heir = others.first.userId;
    return _groups[group.groupId] = GroupDetail(
      groupId: group.groupId,
      name: group.name,
      timeZone: group.timeZone,
      myRole: group.myRole,
      createdAt: group.createdAt,
      members: [
        for (final member in group.members)
          member.userId == heir
              ? member.copyWith(role: GroupRole.admin)
              : member,
      ],
    );
  }

  void _anonymiseInvitations() {
    for (final invitations in _groupInvitationsByGroup.values) {
      for (var i = 0; i < invitations.length; i++) {
        final invitation = invitations[i];
        if (invitation.invitedBy != currentUserName) continue;
        invitations[i] = GroupInvitation(
          invitationId: invitation.invitationId,
          email: invitation.email,
          invitedBy: null,
          createdAt: invitation.createdAt,
          expiresAt: invitation.expiresAt,
        );
      }
    }
  }

  List<GroupInvitation> listGroupInvitations(String groupId) {
    final group = getGroup(groupId);
    _requireAdmin(group);
    final nowUtc = _now.toUtc();
    final items = (_groupInvitationsByGroup[groupId] ?? const <GroupInvitation>[])
        .where((inv) => inv.expiresAt.isAfter(nowUtc))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return List.unmodifiable(items);
  }

  CreateInvitationResult createInvitation(
    String groupId,
    CreateInvitationRequest request,
  ) {
    final group = getGroup(groupId);
    _requireAdmin(group);

    final validationError = validateInvitationEmail(request.email);
    if (validationError != null) {
      throw ApiException(statusCode: 400, message: validationError);
    }

    final email = request.email.trim().toLowerCase();
    if (group.members.any((m) => m.email?.toLowerCase() == email)) {
      throw const ApiException(
        statusCode: 409,
        detail: 'Esa persona ya es miembro del grupo.',
        message: 'Esa persona ya es miembro del grupo.',
      );
    }

    final nowUtc = _now.toUtc();
    final list = _groupInvitationsByGroup.putIfAbsent(groupId, () => []);
    final existingIndex = list.indexWhere(
      (inv) => inv.email.toLowerCase() == email && inv.expiresAt.isAfter(nowUtc),
    );
    if (existingIndex != -1) {
      final existing = list[existingIndex];
      final renewed = GroupInvitation(
        invitationId: existing.invitationId,
        email: existing.email,
        invitedBy: currentUserName,
        createdAt: existing.createdAt,
        expiresAt: nowUtc.add(const Duration(days: 7)),
      );
      list[existingIndex] = renewed;
      return CreateInvitationResult(invitation: renewed, isRenewed: true);
    }

    list.removeWhere(
      (inv) => inv.email.toLowerCase() == email && !inv.expiresAt.isAfter(nowUtc),
    );
    final created = GroupInvitation(
      invitationId: _nextId('00004000'),
      email: email,
      invitedBy: currentUserName,
      createdAt: nowUtc,
      expiresAt: nowUtc.add(const Duration(days: 7)),
    );
    list.add(created);
    return CreateInvitationResult(invitation: created, isRenewed: false);
  }

  void cancelInvitation(String groupId, String invitationId) {
    final group = getGroup(groupId);
    _requireAdmin(group);
    final list = _groupInvitationsByGroup[groupId];
    if (list == null) {
      throw const ApiException(
        statusCode: 404,
        message: 'No se ha encontrado la invitación.',
      );
    }
    final index = list.indexWhere((inv) => inv.invitationId == invitationId);
    if (index == -1) {
      throw const ApiException(
        statusCode: 404,
        message: 'No se ha encontrado la invitación.',
      );
    }
    list.removeAt(index);
  }

  void _requireAdmin(GroupDetail group) {
    if (!group.isAdmin) {
      throw const ApiException(
        statusCode: 403,
        message: 'No tienes permisos para hacer esta acción.',
      );
    }
  }

  GroupDetail acceptInvitation(String invitationId) {
    final index =
        _invitations.indexWhere((inv) => inv.invitationId == invitationId);
    if (index == -1) {
      throw const ApiException(
        statusCode: 404,
        message: 'Esta invitación ya no está disponible.',
      );
    }
    final invitation = _invitations.removeAt(index);
    final template = _invitedGroups.remove(invitation.group.groupId);
    final nowUtc = _now.toUtc();

    final members = [
      ...(template?.members ?? const <GroupMember>[]),
      GroupMember(
        userId: currentUserId,
        name: currentUserName,
        email: currentUserEmail,
        role: GroupRole.member,
        joinedAt: nowUtc,
      ),
    ];

    final joined = GroupDetail(
      groupId: invitation.group.groupId,
      name: invitation.group.name,
      timeZone: template?.timeZone ?? 'Europe/Madrid',
      myRole: GroupRole.member,
      members: members,
      createdAt: template?.createdAt ?? nowUtc,
    );

    _groups[joined.groupId] = joined;
    return joined;
  }

  void declineInvitation(String invitationId) {
    final index =
        _invitations.indexWhere((inv) => inv.invitationId == invitationId);
    if (index == -1) {
      throw const ApiException(
        statusCode: 404,
        message: 'Esta invitación ya no está disponible.',
      );
    }
    _invitations.removeAt(index);
  }

}

final demoStoreProvider = Provider<DemoStore>((ref) {
  return DemoStore();
});

part of 'demo_store.dart';

/// The calendar half of the demo store: the user's shift types and shifts,
/// and the shifts of other members who share them.
///
/// Made-up data shaped after the examples in `docs/api.md` (v0.2).
mixin _DemoCalendar {
  DateTime get _now;
  String _nextId(String prefix);
  GroupDetail getGroup(String groupId);
  Map<String, GroupDetail> get _groups;
  void _forgetMyLocationIfNotShared();

  static const String mananaTypeId = '2b3c4d5e-6f7a-4b8c-9d0e-1f2a3b4c5d6e';
  static const String tardeTypeId = '4d5e6f7a-8b9c-4d0e-9f1a-2b3c4d5e6f70';
  static const String nocheTypeId = '5e6f7a8b-9c0d-4e1f-8a2b-3c4d5e6f7a81';
  static const String libreTypeId = '6f7a8b9c-0d1e-4f2a-9b3c-4d5e6f7a8b92';
  static const String luciaNocheTypeId = '3c4d5e6f-7a8b-4c9d-0e1f-2a3b4c5d6e7f';
  static const String luciaMananaTypeId =
      '7a8b9c0d-1e2f-4a3b-8c4d-5e6f7a8b9ca3';

  final List<ShiftType> _myShiftTypes = [];

  /// The signed-in user's shifts by date (`yyyy-MM-dd`).
  final Map<String, String> _myShifts = {};

  /// Other users' shift types and shifts, by user ID.
  final Map<String, List<ShiftType>> _otherShiftTypes = {};
  final Map<String, Map<String, String>> _otherShifts = {};

  void _seedCalendar() {
    final today = DateTime(_now.year, _now.month, _now.day);

    _myShiftTypes.addAll(const [
      ShiftType(
        shiftTypeId: mananaTypeId,
        name: 'Mañana',
        code: 'M',
        color: '#F4A261',
        startTime: '07:00',
        endTime: '15:00',
      ),
      ShiftType(
        shiftTypeId: tardeTypeId,
        name: 'Tarde',
        code: 'T',
        color: '#9CCBF0',
        startTime: '15:00',
        endTime: '23:00',
      ),
      ShiftType(
        shiftTypeId: nocheTypeId,
        name: 'Noche',
        code: 'N',
        color: '#264653',
        startTime: '23:00',
        endTime: '07:00',
      ),
      ShiftType(
        shiftTypeId: libreTypeId,
        name: 'Libre',
        code: 'L',
        color: '#CBCDD3',
        startTime: null,
        endTime: null,
      ),
    ]);

    // Two mornings, two afternoons, two nights, two days off.
    const myRotation = [
      mananaTypeId,
      mananaTypeId,
      tardeTypeId,
      tardeTypeId,
      nocheTypeId,
      nocheTypeId,
      libreTypeId,
      libreTypeId,
    ];
    for (var i = -40; i <= 60; i++) {
      final date = DateTime(today.year, today.month, today.day + i);
      _myShifts[formatApiDate(date)] = myRotation[(i + 400) % 8];
    }

    _otherShiftTypes[DemoStore.luciaUserId] = const [
      ShiftType(
        shiftTypeId: luciaMananaTypeId,
        name: 'Mañana',
        code: 'M',
        color: '#8FD9B6',
        startTime: '08:00',
        endTime: '15:00',
      ),
      ShiftType(
        shiftTypeId: luciaNocheTypeId,
        name: 'Noche',
        code: 'N',
        color: '#264653',
        startTime: '23:00',
        endTime: '07:00',
      ),
    ];
    final luciaDays = <String, String>{};
    for (var i = -40; i <= 60; i++) {
      final date = DateTime(today.year, today.month, today.day + i);
      final weekday = date.weekday;
      if (weekday >= DateTime.saturday) continue;
      luciaDays[formatApiDate(date)] =
          (i ~/ 7).isEven ? luciaMananaTypeId : luciaNocheTypeId;
    }
    _otherShifts[DemoStore.luciaUserId] = luciaDays;
  }

  // Shift types ------------------------------------------------------------

  List<ShiftType> listShiftTypes() {
    final items = [..._myShiftTypes]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return List.unmodifiable(items);
  }

  ShiftType createShiftType(CreateShiftTypeRequest request) {
    if (_myShiftTypes.length >= kMaxShiftTypes) {
      const detail =
          'Ya tienes $kMaxShiftTypes tipos de turno, el máximo. Borra alguno que no uses antes de crear otro.';
      throw const ApiException(
        statusCode: 409,
        detail: detail,
        message: detail,
      );
    }
    _validateShiftType(
      name: request.name,
      code: request.code,
      color: request.color,
      startTime: request.startTime,
      endTime: request.endTime,
      editingId: null,
    );
    final created = ShiftType(
      shiftTypeId: _nextId('00005000'),
      name: request.name.trim(),
      code: request.code.trim(),
      color: request.color.toUpperCase(),
      startTime: request.startTime,
      endTime: request.endTime,
    );
    _myShiftTypes.add(created);
    return created;
  }

  ShiftType updateShiftType(String shiftTypeId, UpdateShiftTypeRequest request) {
    final index =
        _myShiftTypes.indexWhere((t) => t.shiftTypeId == shiftTypeId);
    if (index == -1) {
      throw const ApiException(
        statusCode: 404,
        message: 'No se ha encontrado el turno.',
      );
    }
    final current = _myShiftTypes[index];
    final name = request.name ?? current.name;
    final code = request.code ?? current.code;
    final color = request.color ?? current.color;
    final startTime =
        request.startTime.isSet ? request.startTime.value : current.startTime;
    final endTime =
        request.endTime.isSet ? request.endTime.value : current.endTime;
    _validateShiftType(
      name: name,
      code: code,
      color: color,
      startTime: startTime,
      endTime: endTime,
      editingId: shiftTypeId,
    );
    final updated = ShiftType(
      shiftTypeId: shiftTypeId,
      name: name.trim(),
      code: code.trim(),
      color: color.toUpperCase(),
      startTime: startTime,
      endTime: endTime,
    );
    _myShiftTypes[index] = updated;
    return updated;
  }

  void deleteShiftType(String shiftTypeId) {
    final removed = _myShiftTypes.length;
    _myShiftTypes.removeWhere((t) => t.shiftTypeId == shiftTypeId);
    if (_myShiftTypes.length == removed) {
      throw const ApiException(
        statusCode: 404,
        message: 'No se ha encontrado el turno.',
      );
    }
    _myShifts.removeWhere((_, typeId) => typeId == shiftTypeId);
  }

  void _validateShiftType({
    required String name,
    required String code,
    required String color,
    required String? startTime,
    required String? endTime,
    required String? editingId,
  }) {
    final errors = <String, List<String>>{
      if (validateShiftTypeName(
            name,
            mine: _myShiftTypes,
            editingId: editingId,
          ) !=
          null)
        'name': ['Invalid name.'],
      if (validateShiftTypeCode(code) != null) 'code': ['Invalid code.'],
      if (validateShiftTypeColor(color) != null) 'color': ['Invalid color.'],
      if (validateShiftTypeTimes(startTime, endTime) != null)
        (startTime == null ? 'startTime' : 'endTime'): ['Invalid times.'],
    };
    if (errors.isNotEmpty) {
      throw ApiException(
        statusCode: 400,
        message: ApiException.defaultMessageForStatus(400),
        validationErrors: errors,
      );
    }
  }

  // Shifts -----------------------------------------------------------------

  List<ShiftDay> listMyShifts(String from, String to) {
    _requireRange(from, to);
    final items = [
      for (final entry in _myShifts.entries)
        if (entry.key.compareTo(from) >= 0 && entry.key.compareTo(to) <= 0)
          ShiftDay(date: entry.key, shiftTypeId: entry.value),
    ]..sort((a, b) => a.date.compareTo(b.date));
    return List.unmodifiable(items);
  }

  void paintShifts(List<ShiftDay> days) {
    final error = validatePaintDays(days);
    if (error != null) {
      throw ApiException(statusCode: 400, message: error);
    }
    final myIds = {for (final type in _myShiftTypes) type.shiftTypeId};
    for (final day in days) {
      final typeId = day.shiftTypeId;
      if (typeId != null && !myIds.contains(typeId)) {
        throw ApiException(
          statusCode: 400,
          message: ApiException.defaultMessageForStatus(400),
          validationErrors: {
            'days': ['Shift type $typeId is not one of yours.'],
          },
        );
      }
    }
    for (final day in days) {
      final typeId = day.shiftTypeId;
      if (typeId == null) {
        _myShifts.remove(day.date);
      } else {
        _myShifts[day.date] = typeId;
      }
    }
  }

  GroupShifts listGroupShifts(String groupId, String from, String to) {
    final group = getGroup(groupId);
    _requireRange(from, to);
    bool inRange(String date) =>
        date.compareTo(from) >= 0 && date.compareTo(to) <= 0;

    final members = <MemberShifts>[];
    for (final member in group.members) {
      if (!member.sharesShifts) continue;
      final isMe = member.userId == DemoStore.currentUserId;
      final types = isMe
          ? _myShiftTypes
          : (_otherShiftTypes[member.userId] ?? const <ShiftType>[]);
      final shifts = isMe
          ? _myShifts
          : (_otherShifts[member.userId] ?? const <String, String>{});
      final days = [
        for (final entry in shifts.entries)
          if (inRange(entry.key))
            ShiftDay(date: entry.key, shiftTypeId: entry.value),
      ]..sort((a, b) => a.date.compareTo(b.date));
      final usedIds = {for (final day in days) day.shiftTypeId};
      members.add(
        MemberShifts(
          userId: member.userId,
          name: member.name,
          shiftTypes: [
            for (final type in types)
              if (usedIds.contains(type.shiftTypeId)) type,
          ],
          days: days,
        ),
      );
    }
    return GroupShifts(members: members);
  }

  GroupDetail updateMembership(
    String groupId,
    UpdateMembershipRequest request,
  ) {
    final group = getGroup(groupId);
    final updated = GroupDetail(
      groupId: group.groupId,
      name: group.name,
      timeZone: group.timeZone,
      myRole: group.myRole,
      members: [
        for (final member in group.members)
          member.userId == DemoStore.currentUserId
              ? member.copyWith(
                  sharesShifts: request.sharesShifts,
                  sharesLocation: request.sharesLocation,
                )
              : member,
      ],
      createdAt: group.createdAt,
    );
    _groups[groupId] = updated;
    _forgetMyLocationIfNotShared();
    return updated;
  }

  void _requireRange(String from, String to) {
    final error = validateDateRange(from, to);
    if (error != null) {
      throw ApiException(statusCode: 400, message: error);
    }
  }

  /// The current user deleted their account: their shifts and types go.
  void _deleteMyCalendarData() {
    _myShifts.clear();
    _myShiftTypes.clear();
  }
}

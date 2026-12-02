part of 'demo_store.dart';

/// The calendar half of the demo store: the user's shift types and shifts,
/// the shifts of other members who share them, and each group's events.
///
/// Made-up data shaped after the examples in `docs/api.md` (v0.2).
mixin _DemoCalendar {
  DateTime get _now;
  String _nextId(String prefix);
  GroupDetail getGroup(String groupId);
  Map<String, GroupDetail> get _groups;

  static const String mananaTypeId = '2b3c4d5e-6f7a-4b8c-9d0e-1f2a3b4c5d6e';
  static const String tardeTypeId = '4d5e6f7a-8b9c-4d0e-9f1a-2b3c4d5e6f70';
  static const String nocheTypeId = '5e6f7a8b-9c0d-4e1f-8a2b-3c4d5e6f7a81';
  static const String libreTypeId = '6f7a8b9c-0d1e-4f2a-9b3c-4d5e6f7a8b92';
  static const String luciaNocheTypeId = '3c4d5e6f-7a8b-4c9d-0e1f-2a3b4c5d6e7f';
  static const String luciaMananaTypeId =
      '7a8b9c0d-1e2f-4a3b-8c4d-5e6f7a8b9ca3';
  static const String tutoriaEventId = '5e6f7a8b-9c0d-4e1f-8a2b-3c4d5e6f7a8b';

  final List<ShiftType> _myShiftTypes = [];

  /// The signed-in user's shifts by date (`yyyy-MM-dd`).
  final Map<String, String> _myShifts = {};

  /// Other users' shift types and shifts, by user ID.
  final Map<String, List<ShiftType>> _otherShiftTypes = {};
  final Map<String, Map<String, String>> _otherShifts = {};

  final Map<String, List<EventItem>> _eventsByGroup = {};

  void _seedCalendar({required bool withGroups}) {
    final today = DateTime(_now.year, _now.month, _now.day);
    final nowUtc = _now.toUtc();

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

    if (!withGroups) return;

    const roberto = TaskUserRef(
      userId: DemoStore.currentUserId,
      name: DemoStore.currentUserName,
    );
    const lucia = TaskUserRef(userId: DemoStore.luciaUserId, name: 'Lucía');
    const pablo = TaskUserRef(userId: DemoStore.pabloUserId, name: 'Pablo');

    String day(int offset) => formatApiDate(
          DateTime(today.year, today.month, today.day + offset),
        );

    _eventsByGroup[DemoStore.casaGroupId] = [
      EventItem(
        eventId: tutoriaEventId,
        title: 'Tutoría de Pablo',
        notes: 'Preguntar por la excursión',
        location: 'Colegio',
        startDate: day(4),
        startTime: '17:00',
        endDate: day(4),
        endTime: '17:45',
        participants: const [lucia],
        reminderMinutesBefore: 60,
        createdBy: roberto,
        createdAt: nowUtc.subtract(const Duration(days: 1)),
        updatedAt: nowUtc.subtract(const Duration(days: 1)),
      ),
      EventItem(
        eventId: '8b9c0d1e-2f3a-4b4c-9d5e-6f7a8b9c0db4',
        title: 'Revisión del coche',
        notes: null,
        location: 'Taller Hermanos Gil',
        startDate: day(0),
        startTime: '10:00',
        endDate: day(0),
        endTime: '11:00',
        participants: const [roberto],
        reminderMinutesBefore: null,
        createdBy: roberto,
        createdAt: nowUtc.subtract(const Duration(days: 3)),
        updatedAt: nowUtc.subtract(const Duration(days: 3)),
      ),
      EventItem(
        eventId: '9c0d1e2f-3a4b-4c5d-8e6f-7a8b9c0d1ec5',
        title: 'Cena en casa de los abuelos',
        notes: null,
        location: null,
        startDate: day(10),
        startTime: '21:00',
        endDate: day(10),
        endTime: '23:59',
        participants: const [],
        reminderMinutesBefore: null,
        createdBy: lucia,
        createdAt: nowUtc.subtract(const Duration(days: 2)),
        updatedAt: nowUtc.subtract(const Duration(days: 2)),
      ),
      EventItem(
        eventId: '0d1e2f3a-4b5c-4d6e-9f7a-8b9c0d1e2fd6',
        title: 'Campamento de Pablo',
        notes: 'Saco de dormir y linterna',
        location: 'Sierra de Gredos',
        startDate: day(15),
        startTime: null,
        endDate: day(17),
        endTime: null,
        participants: const [pablo],
        reminderMinutesBefore: null,
        createdBy: lucia,
        createdAt: nowUtc.subtract(const Duration(days: 5)),
        updatedAt: nowUtc.subtract(const Duration(days: 5)),
      ),
    ];
    _eventsByGroup[DemoStore.playaGroupId] = [
      EventItem(
        eventId: '1e2f3a4b-5c6d-4e7f-8a8b-9c0d1e2f3ae7',
        title: 'Abrir la casa para el verano',
        notes: null,
        location: 'Casa de la playa',
        startDate: day(20),
        startTime: null,
        endDate: day(20),
        endTime: null,
        participants: const [],
        reminderMinutesBefore: null,
        createdBy: lucia,
        createdAt: nowUtc.subtract(const Duration(days: 4)),
        updatedAt: nowUtc.subtract(const Duration(days: 4)),
      ),
    ];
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
              ? member.copyWith(sharesShifts: request.sharesShifts)
              : member,
      ],
      createdAt: group.createdAt,
    );
    _groups[groupId] = updated;
    return updated;
  }

  void _requireRange(String from, String to) {
    final error = validateDateRange(from, to);
    if (error != null) {
      throw ApiException(statusCode: 400, message: error);
    }
  }

  // Events -----------------------------------------------------------------

  List<EventItem> listEvents(String groupId, String from, String to) {
    _requireRange(from, to);
    final events = _requireGroupEvents(groupId)
        .where((e) => e.startDate.compareTo(to) <= 0 && e.endDate.compareTo(from) >= 0)
        .toList()
      ..sort(_compareEvents);
    return List.unmodifiable(events);
  }

  EventItem getEvent(String groupId, String eventId) {
    for (final event in _requireGroupEvents(groupId)) {
      if (event.eventId == eventId) return event;
    }
    throw const ApiException(
      statusCode: 404,
      message: 'No se ha encontrado la cita.',
    );
  }

  EventItem createEvent(String groupId, CreateEventRequest request) {
    final group = getGroup(groupId);
    final events = _requireGroupEvents(groupId);
    final draft = EventDraft(
      title: request.title,
      notes: request.notes,
      location: request.location,
      startDate: request.startDate,
      startTime: request.startTime,
      endDate: request.endDate,
      endTime: request.endTime,
      participantIds: request.participantIds,
      reminderMinutesBefore: request.reminderMinutesBefore,
    );
    _throwIfInvalidEvent(draft, group);
    final nowUtc = _now.toUtc();
    final created = EventItem(
      eventId: _nextId('00006000'),
      title: draft.title.trim(),
      notes: _blankToNull(draft.notes),
      location: _blankToNull(draft.location),
      startDate: draft.startDate,
      startTime: draft.startTime,
      endDate: draft.endDate,
      endTime: draft.endTime,
      participants: _participantRefs(group, draft.participantIds),
      reminderMinutesBefore: draft.reminderMinutesBefore,
      createdBy: const TaskUserRef(
        userId: DemoStore.currentUserId,
        name: DemoStore.currentUserName,
      ),
      createdAt: nowUtc,
      updatedAt: nowUtc,
    );
    events.add(created);
    return created;
  }

  EventItem updateEvent(
    String groupId,
    String eventId,
    UpdateEventRequest request,
  ) {
    final group = getGroup(groupId);
    final events = _requireGroupEvents(groupId);
    final index = events.indexWhere((e) => e.eventId == eventId);
    if (index == -1) {
      throw const ApiException(
        statusCode: 404,
        message: 'No se ha encontrado la cita.',
      );
    }
    final current = events[index];
    final draft = EventDraft(
      title: request.title ?? current.title,
      notes: request.notes.isSet ? request.notes.value : current.notes,
      location:
          request.location.isSet ? request.location.value : current.location,
      startDate: request.startDate ?? current.startDate,
      startTime:
          request.startTime.isSet ? request.startTime.value : current.startTime,
      endDate: request.endDate ?? current.endDate,
      endTime: request.endTime.isSet ? request.endTime.value : current.endTime,
      participantIds: request.participantIds ??
          [for (final p in current.participants) p.userId],
      reminderMinutesBefore: request.reminderMinutesBefore.isSet
          ? request.reminderMinutesBefore.value
          : current.reminderMinutesBefore,
    );
    _throwIfInvalidEvent(draft, group);
    final updated = EventItem(
      eventId: current.eventId,
      title: draft.title.trim(),
      notes: _blankToNull(draft.notes),
      location: _blankToNull(draft.location),
      startDate: draft.startDate,
      startTime: draft.startTime,
      endDate: draft.endDate,
      endTime: draft.endTime,
      participants: _participantRefs(group, draft.participantIds),
      reminderMinutesBefore: draft.reminderMinutesBefore,
      createdBy: current.createdBy,
      createdAt: current.createdAt,
      updatedAt: _now.toUtc(),
    );
    events[index] = updated;
    return updated;
  }

  void deleteEvent(String groupId, String eventId) {
    final events = _requireGroupEvents(groupId);
    final before = events.length;
    events.removeWhere((e) => e.eventId == eventId);
    if (events.length == before) {
      throw const ApiException(
        statusCode: 404,
        message: 'No se ha encontrado la cita.',
      );
    }
  }

  @visibleForTesting
  List<EventItem>? debugPeekEvents(String groupId) => _eventsByGroup[groupId];

  /// The current user deleted their account: their shifts and shift types go,
  /// and the events they created stay without them.
  void _deleteMyCalendarData() {
    _myShifts.clear();
    _myShiftTypes.clear();
    for (final events in _eventsByGroup.values) {
      for (var i = 0; i < events.length; i++) {
        final event = events[i];
        if (event.createdBy?.userId != DemoStore.currentUserId) continue;
        events[i] = EventItem.fromJson(
          jsonDecode(jsonEncode({...event.toJson(), 'createdBy': null}))
              as Map<String, dynamic>,
        );
      }
    }
  }

  /// A member left [groupId]: they leave its events' participants.
  void _removeEventParticipant(String groupId, String userId) {
    final events = _eventsByGroup[groupId];
    if (events == null) return;
    for (var i = 0; i < events.length; i++) {
      final event = events[i];
      if (!event.participants.any((p) => p.userId == userId)) continue;
      events[i] = EventItem(
        eventId: event.eventId,
        title: event.title,
        notes: event.notes,
        location: event.location,
        startDate: event.startDate,
        startTime: event.startTime,
        endDate: event.endDate,
        endTime: event.endTime,
        participants: [
          for (final p in event.participants)
            if (p.userId != userId) p,
        ],
        reminderMinutesBefore: event.reminderMinutesBefore,
        createdBy: event.createdBy,
        createdAt: event.createdAt,
        updatedAt: _now.toUtc(),
      );
    }
  }

  List<EventItem> _requireGroupEvents(String groupId) {
    getGroup(groupId);
    return _eventsByGroup.putIfAbsent(groupId, () => []);
  }

  void _throwIfInvalidEvent(EventDraft draft, GroupDetail group) {
    final errors = validateEventDraft(
      draft,
      memberIds: {for (final m in group.members) m.userId},
    );
    if (errors.isNotEmpty) {
      throw ApiException(
        statusCode: 400,
        message: ApiException.defaultMessageForStatus(400),
        validationErrors: {
          for (final entry in errors.entries) entry.key: [entry.value],
        },
      );
    }
  }

  List<TaskUserRef> _participantRefs(GroupDetail group, List<String> ids) {
    final refs = [
      for (final member in group.members)
        if (ids.contains(member.userId))
          TaskUserRef(userId: member.userId, name: member.name),
    ]..sort((a, b) {
        final byName = (a.name ?? '').compareTo(b.name ?? '');
        return byName != 0 ? byName : a.userId.compareTo(b.userId);
      });
    return refs;
  }

  static String? _blankToNull(String? raw) {
    final trimmed = raw?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  static int _compareEvents(EventItem a, EventItem b) {
    final byDate = a.startDate.compareTo(b.startDate);
    if (byDate != 0) return byDate;
    if (a.isAllDay != b.isAllDay) return a.isAllDay ? -1 : 1;
    final byTime = (a.startTime ?? '').compareTo(b.startTime ?? '');
    if (byTime != 0) return byTime;
    return a.createdAt.compareTo(b.createdAt);
  }
}

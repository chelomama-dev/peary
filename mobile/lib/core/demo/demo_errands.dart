part of 'demo_store.dart';

/// The errands half of the demo store, with the rules of `docs/api.md`.
///
/// Made-up data; the dates are relative to today so there is always something
/// overdue, something today and something to come.
mixin _DemoErrands {
  DateTime get _now;
  String _nextId(String prefix);
  GroupDetail getGroup(String groupId);
  void _removeAttachmentsOf(String errandId);

  static const String _dentistErrandId =
      '4a5b6c7d-8e9f-4a0b-9c1d-2e3f4a5b6c7d';

  final Map<String, List<Errand>> _errandsByGroup = {};

  /// The day of the month each series started on.
  final Map<String, int> _seriesDay = {};

  /// The errand a completion created, by the completed one.
  final Map<String, String> _nextErrandId = {};

  void _seedErrands({required bool withGroups}) {
    if (!withGroups) return;
    final nowUtc = _now.toUtc();
    final today = DateTime(_now.year, _now.month, _now.day);
    String day(int offset) =>
        formatApiDate(DateTime(today.year, today.month, today.day + offset));

    const roberto = UserRef(
      userId: DemoStore.currentUserId,
      name: DemoStore.currentUserName,
    );
    const lucia = UserRef(userId: DemoStore.luciaUserId, name: 'Lucía');

    Errand errand(
      String errandId,
      String title,
      ErrandCategory category, {
      required int on,
      String? notes,
      UserRef? assignee,
      String? startTime,
      String? endTime,
      String? location,
      ErrandRecurrence recurrence = ErrandRecurrence.none,
      ErrandReminder reminder = ErrandReminder.none,
      UserRef createdBy = roberto,
      int createdDaysAgo = 1,
      int attachmentCount = 0,
      UserRef? completedBy,
    }) {
      final createdAt = nowUtc.subtract(Duration(days: createdDaysAgo));
      return Errand(
        errandId: errandId,
        title: title,
        category: category,
        notes: notes,
        assignee: assignee,
        date: day(on),
        startTime: startTime,
        endTime: endTime,
        location: location,
        recurrence: recurrence,
        reminder: reminder,
        attachmentCount: attachmentCount,
        status: completedBy == null ? ErrandStatus.open : ErrandStatus.done,
        completedAt: completedBy == null
            ? null
            : nowUtc.subtract(const Duration(hours: 18)),
        completedBy: completedBy,
        createdBy: createdBy,
        createdAt: createdAt,
        updatedAt: createdAt,
      );
    }

    _errandsByGroup[DemoStore.casaGroupId] = [
      errand(
        '11111111-1111-4111-8111-111111111111',
        'Revisar la presión de la caldera',
        ErrandCategory.home,
        on: -1,
        notes: 'Debe estar entre 1,2 y 1,5 bares.',
        assignee: roberto,
        createdDaysAgo: 4,
      ),
      errand(
        '22222222-2222-4222-8222-222222222222',
        'Comprar pan y leche',
        ErrandCategory.shopping,
        on: 0,
        recurrence: ErrandRecurrence.daily,
        createdBy: lucia,
        createdDaysAgo: 2,
      ),
      errand(
        '8b9c0d1e-2f3a-4b4c-9d5e-6f7a8b9c0db4',
        'Revisión del coche',
        ErrandCategory.vehicle,
        on: 0,
        assignee: roberto,
        startTime: '10:00',
        endTime: '11:00',
        location: 'Taller Hermanos Gil',
        createdDaysAgo: 3,
      ),
      errand(
        '33333333-3333-4333-8333-333333333333',
        'Recoger la secadora',
        ErrandCategory.pickup,
        on: 0,
        notes: 'Doblar las toallas antes de que se arruguen.',
        assignee: lucia,
        startTime: '19:00',
        recurrence: ErrandRecurrence.weekly,
        reminder: ErrandReminder.minutes30,
      ),
      errand(
        'a1b2c3d4-e5f6-4a7b-8c9d-0e1f2a3b4c5d',
        'Llevar a Pablo al fútbol',
        ErrandCategory.event,
        on: 1,
        assignee: roberto,
        startTime: '17:00',
        endTime: '18:30',
        location: 'Polideportivo',
        createdBy: lucia,
      ),
      errand(
        'b2c3d4e5-f6a7-4b8c-9d0e-1f2a3b4c5d6e',
        'Llamar al banco',
        ErrandCategory.paperwork,
        on: 1,
        assignee: lucia,
        startTime: '17:30',
        endTime: '18:00',
      ),
      errand(
        _dentistErrandId,
        'Dentista de Pablo',
        ErrandCategory.health,
        on: 3,
        notes: 'Llevar la tarjeta sanitaria',
        assignee: lucia,
        startTime: '17:30',
        endTime: '18:00',
        location: 'Clínica Dental Sonrisas',
        reminder: ErrandReminder.hour1,
        attachmentCount: 2,
      ),
      errand(
        '5e6f7a8b-9c0d-4e1f-8a2b-3c4d5e6f7a8b',
        'Tutoría de Pablo',
        ErrandCategory.other,
        on: 4,
        notes: 'Preguntar por la excursión',
        assignee: lucia,
        startTime: '17:00',
        endTime: '17:45',
        location: 'Colegio',
        reminder: ErrandReminder.hour1,
      ),
      errand(
        '66666666-6666-4666-8666-666666666666',
        'Ordenar el trastero',
        ErrandCategory.home,
        on: 6,
        notes: 'Separar lo que ya no usamos para donar.',
        createdBy: lucia,
        createdDaysAgo: 3,
      ),
      errand(
        '55555555-5555-4555-8555-555555555555',
        'Pagar el recibo de la comunidad',
        ErrandCategory.paperwork,
        on: 10,
        assignee: roberto,
        recurrence: ErrandRecurrence.monthly,
        createdDaysAgo: 5,
      ),
      errand(
        '9c0d1e2f-3a4b-4c5d-8e6f-7a8b9c0d1ec5',
        'Cena en casa de los abuelos',
        ErrandCategory.event,
        on: 10,
        startTime: '21:00',
        createdBy: lucia,
        createdDaysAgo: 2,
      ),
      errand(
        '7a8b9c0d-1e2f-4a3b-8c4d-5e6f7a8b9c0d',
        'Pasar la ITV',
        ErrandCategory.vehicle,
        on: 12,
        assignee: lucia,
        startTime: '09:00',
        location: 'ITV Getafe',
        reminder: ErrandReminder.dayBefore,
      ),
      errand(
        '0d1e2f3a-4b5c-4d6e-9f7a-8b9c0d1e2fd6',
        'Cumpleaños de la abuela',
        ErrandCategory.event,
        on: 15,
        recurrence: ErrandRecurrence.yearly,
        reminder: ErrandReminder.dayBefore,
        createdBy: lucia,
        createdDaysAgo: 5,
      ),
      errand(
        '77777777-7777-4777-8777-777777777777',
        'Cambiar las sábanas',
        ErrandCategory.home,
        on: -1,
        assignee: lucia,
        recurrence: ErrandRecurrence.weekly,
        createdDaysAgo: 7,
        completedBy: lucia,
      ),
    ];

    _errandsByGroup[DemoStore.playaGroupId] = [
      errand(
        '88888888-8888-4888-8888-888888888888',
        'Llamar al electricista',
        ErrandCategory.home,
        on: 5,
        notes: 'Revisar el enchufe de la terraza.',
        assignee: roberto,
        startTime: '11:00',
        reminder: ErrandReminder.hour1,
        createdBy: lucia,
        createdDaysAgo: 2,
      ),
      errand(
        '99999999-9999-4999-8999-999999999999',
        'Comprar sombrilla nueva',
        ErrandCategory.shopping,
        on: 8,
      ),
      errand(
        '1e2f3a4b-5c6d-4e7f-8a8b-9c0d1e2f3ae7',
        'Abrir la casa para el verano',
        ErrandCategory.home,
        on: 20,
        location: 'Casa de la playa',
        createdBy: lucia,
        createdDaysAgo: 4,
      ),
    ];

    for (final errand in _errandsByGroup.values.expand((list) => list)) {
      _seriesDay[errand.errandId] = parseApiDate(errand.date)!.day;
    }
  }

  @visibleForTesting
  List<Errand>? debugPeekErrands(String groupId) => _errandsByGroup[groupId];

  ErrandsPage listErrands(
    String groupId, {
    ErrandStatusFilter status = ErrandStatusFilter.open,
    String? assignee,
    ErrandCategory? category,
    String? from,
    String? to,
    String? cursor,
    int limit = 50,
  }) {
    if (limit < 1 || limit > 100) {
      throw const ApiException(
        statusCode: 400,
        message: 'El límite debe estar entre 1 y 100.',
      );
    }
    if (from != null && to != null) {
      final rangeError = validateDateRange(from, to);
      if (rangeError != null) {
        throw ApiException(statusCode: 400, message: rangeError);
      }
    }

    bool matches(Errand errand) =>
        (status == ErrandStatusFilter.all ||
            errand.isDone == (status == ErrandStatusFilter.done)) &&
        switch (assignee) {
          null => true,
          'me' =>
            errand.assignee == null ||
                errand.assignee!.userId == DemoStore.currentUserId,
          'everyone' => errand.assignee == null,
          _ => errand.assignee?.userId == assignee,
        } &&
        (category == null || errand.category == category) &&
        (from == null || errand.date.compareTo(from) >= 0) &&
        (to == null || errand.date.compareTo(to) <= 0);

    final found = _requireErrands(groupId).where(matches).toList()
      ..sort(
        status == ErrandStatusFilter.done
            ? compareDoneErrands
            : compareOpenErrands,
      );

    // The cursor is the index of the next item (opaque to the app).
    final start = cursor == null ? 0 : int.tryParse(cursor);
    if (start == null || start < 0) {
      throw const ApiException(
        statusCode: 400,
        message: 'El cursor de paginación no es válido.',
      );
    }
    final end = start + limit;
    return ErrandsPage(
      items: found.skip(start).take(limit).toList(),
      nextCursor: end < found.length ? '$end' : null,
    );
  }

  Errand getErrand(String groupId, String errandId) =>
      _requireErrands(groupId)[_indexOf(groupId, errandId)];

  Errand createErrand(String groupId, CreateErrandRequest request) {
    final errands = _requireErrands(groupId);
    final nowUtc = _now.toUtc();
    final created = _checked(
      getGroup(groupId),
      assigneeId: request.assigneeId,
      draft: Errand(
        errandId: _nextId('00002000'),
        title: request.title,
        category: request.category,
        notes: request.notes,
        assignee: null,
        date: request.date,
        startTime: request.startTime,
        endTime: request.endTime,
        location: request.location,
        recurrence: request.recurrence,
        reminder: request.reminder,
        status: ErrandStatus.open,
        completedAt: null,
        completedBy: null,
        createdBy: const UserRef(
          userId: DemoStore.currentUserId,
          name: DemoStore.currentUserName,
        ),
        createdAt: nowUtc,
        updatedAt: nowUtc,
      ),
    );
    errands.add(created);
    _seriesDay[created.errandId] = parseApiDate(created.date)!.day;
    return created;
  }

  Errand updateErrand(
    String groupId,
    String errandId,
    UpdateErrandRequest request,
  ) {
    final group = getGroup(groupId);
    final errands = _requireErrands(groupId);
    final index = _indexOf(groupId, errandId);
    final current = errands[index];
    if (current.isDone) {
      const detail =
          'No se puede cambiar un recado hecho. Vuelve a abrirlo antes.';
      throw const ApiException(statusCode: 409, detail: detail, message: detail);
    }

    String? patched(PatchField<String?> field, String? before) =>
        field.isSet ? field.value : before;
    final updated = _checked(
      group,
      assigneeId: patched(request.assigneeId, current.assignee?.userId),
      draft: _copy(
        current,
        title: request.title,
        category: request.category,
        date: request.date,
        recurrence: request.recurrence,
        reminder: request.reminder,
        notes: () => patched(request.notes, current.notes),
        location: () => patched(request.location, current.location),
        startTime: () => patched(request.startTime, current.startTime),
        endTime: () => patched(request.endTime, current.endTime),
        updatedAt: _now.toUtc(),
      ),
    );
    errands[index] = updated;

    if (updated.date != current.date ||
        updated.recurrence != current.recurrence) {
      // A different series: the next completion creates its own next one.
      _nextErrandId.remove(errandId);
      _seriesDay[errandId] = parseApiDate(updated.date)!.day;
    }
    return updated;
  }

  void deleteErrand(String groupId, String errandId) {
    _requireErrands(groupId).removeAt(_indexOf(groupId, errandId));
    _forgetErrand(errandId);
  }

  CompleteErrandResponse completeErrand(String groupId, String errandId) {
    final group = getGroup(groupId);
    final errands = _requireErrands(groupId);
    final index = _indexOf(groupId, errandId);
    final current = errands[index];
    if (current.isDone) {
      const detail = 'Este recado ya está hecho.';
      throw const ApiException(statusCode: 409, detail: detail, message: detail);
    }

    final nowUtc = _now.toUtc();
    final completed = _copy(
      current,
      status: ErrandStatus.done,
      completedAt: () => nowUtc,
      completedBy: () => const UserRef(
        userId: DemoStore.currentUserId,
        name: DemoStore.currentUserName,
      ),
      updatedAt: nowUtc,
    );
    errands[index] = completed;

    Errand? next;
    final previous = _nextErrandId[errandId];
    if (previous != null) {
      // Completed again: the one created the first time, if it is still there.
      next = errands.where((e) => e.errandId == previous).firstOrNull;
    } else {
      final date = computeNextDate(
        current.date,
        current.recurrence,
        dayOfMonth: _seriesDay[errandId],
        today: todayInTimeZone(group.timeZone, now: _now),
      );
      if (date != null) {
        next = _copy(
          current,
          errandId: _nextId('00003000'),
          date: date,
          attachmentCount: 0,
          createdAt: nowUtc,
          updatedAt: nowUtc,
        );
        errands.add(next);
        _seriesDay[next.errandId] =
            _seriesDay[errandId] ?? parseApiDate(current.date)!.day;
        _nextErrandId[errandId] = next.errandId;
      }
    }
    return CompleteErrandResponse(completed: completed, next: next);
  }

  Errand reopenErrand(String groupId, String errandId) {
    final errands = _requireErrands(groupId);
    final index = _indexOf(groupId, errandId);
    if (!errands[index].isDone) {
      const detail = 'Este recado ya está pendiente.';
      throw const ApiException(statusCode: 409, detail: detail, message: detail);
    }
    return errands[index] = _copy(
      errands[index],
      status: ErrandStatus.open,
      completedAt: () => null,
      completedBy: () => null,
      updatedAt: _now.toUtc(),
    );
  }

  /// A member left [groupId]: their errands become for everyone.
  void _unassignErrands(String groupId, String userId) {
    final errands = _errandsByGroup[groupId];
    if (errands == null) return;
    for (var i = 0; i < errands.length; i++) {
      if (errands[i].assignee?.userId != userId) continue;
      errands[i] = _copy(
        errands[i],
        assignee: () => null,
        updatedAt: _now.toUtc(),
      );
    }
  }

  /// The current user deleted their account: the errands stay without them.
  void _anonymiseErrands() {
    for (final errands in _errandsByGroup.values) {
      for (var i = 0; i < errands.length; i++) {
        final errand = errands[i];
        final created = errand.createdBy?.userId == DemoStore.currentUserId;
        final completed = errand.completedBy?.userId == DemoStore.currentUserId;
        if (!created && !completed) continue;
        errands[i] = _copy(
          errand,
          createdBy: created ? () => null : null,
          completedBy: completed ? () => null : null,
        );
      }
    }
  }

  void _forgetErrand(String errandId) {
    _removeAttachmentsOf(errandId);
    _seriesDay.remove(errandId);
    _nextErrandId.remove(errandId);
  }

  List<Errand> _requireErrands(String groupId) {
    getGroup(groupId);
    return _errandsByGroup.putIfAbsent(groupId, () => []);
  }

  int _indexOf(String groupId, String errandId) {
    final index = _requireErrands(
      groupId,
    ).indexWhere((e) => e.errandId == errandId);
    if (index == -1) {
      throw const ApiException(
        statusCode: 404,
        message: 'No se ha encontrado el recado.',
      );
    }
    return index;
  }

  /// [draft] as it is stored: validated, trimmed and with its assignee.
  Errand _checked(
    GroupDetail group, {
    required String? assigneeId,
    required Errand draft,
  }) {
    final errors = validateErrand(
      title: draft.title,
      notes: draft.notes,
      location: draft.location,
      date: draft.date,
      startTime: draft.startTime,
      endTime: draft.endTime,
      reminder: draft.reminder,
      assigneeId: assigneeId,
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
    String? blankToNull(String? raw) {
      final trimmed = raw?.trim();
      return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    }

    final member = group.members
        .where((m) => m.userId == assigneeId)
        .firstOrNull;
    return _copy(
      draft,
      title: draft.title.trim(),
      notes: () => blankToNull(draft.notes),
      location: () => blankToNull(draft.location),
      assignee: () => member == null
          ? null
          : UserRef(userId: member.userId, name: member.name),
    );
  }

  /// Nullable fields take a function, so they can be set to `null`.
  static Errand _copy(
    Errand errand, {
    String? errandId,
    String? title,
    ErrandCategory? category,
    String? Function()? notes,
    UserRef? Function()? assignee,
    String? date,
    String? Function()? startTime,
    String? Function()? endTime,
    String? Function()? location,
    ErrandRecurrence? recurrence,
    ErrandReminder? reminder,
    int? attachmentCount,
    ErrandStatus? status,
    DateTime? Function()? completedAt,
    UserRef? Function()? completedBy,
    UserRef? Function()? createdBy,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => Errand(
    errandId: errandId ?? errand.errandId,
    title: title ?? errand.title,
    category: category ?? errand.category,
    notes: notes != null ? notes() : errand.notes,
    assignee: assignee != null ? assignee() : errand.assignee,
    date: date ?? errand.date,
    startTime: startTime != null ? startTime() : errand.startTime,
    endTime: endTime != null ? endTime() : errand.endTime,
    location: location != null ? location() : errand.location,
    recurrence: recurrence ?? errand.recurrence,
    reminder: reminder ?? errand.reminder,
    attachmentCount: attachmentCount ?? errand.attachmentCount,
    status: status ?? errand.status,
    completedAt: completedAt != null ? completedAt() : errand.completedAt,
    completedBy: completedBy != null ? completedBy() : errand.completedBy,
    createdBy: createdBy != null ? createdBy() : errand.createdBy,
    createdAt: createdAt ?? errand.createdAt,
    updatedAt: updatedAt ?? errand.updatedAt,
  );
}

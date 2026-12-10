import 'package:json_annotation/json_annotation.dart';

import '../../../core/models/patch_field.dart';
import '../../../core/models/user_ref.dart';

part 'errand_dtos.g.dart';

/// The fixed categories of `docs/api.md`: the code is what the API sends, the
/// emoji and the name are the app's.
enum ErrandCategory {
  @JsonValue('shopping')
  shopping('shopping', '🛒', 'Compra'),
  @JsonValue('health')
  health('health', '🩺', 'Salud'),
  @JsonValue('vehicle')
  vehicle('vehicle', '🚗', 'Vehículo'),
  @JsonValue('home')
  home('home', '🏠', 'Hogar'),
  @JsonValue('paperwork')
  paperwork('paperwork', '📋', 'Gestión'),
  @JsonValue('event')
  event('event', '🎉', 'Evento'),
  @JsonValue('pickup')
  pickup('pickup', '📦', 'Recogida / Entrega'),
  @JsonValue('other')
  other('other', '🎯', 'Otros');

  const ErrandCategory(this.apiValue, this.emoji, this.labelEs);

  final String apiValue;
  final String emoji;
  final String labelEs;
}

enum ErrandRecurrence {
  @JsonValue('none')
  none('none', 'Nunca'),
  @JsonValue('daily')
  daily('daily', 'Cada día'),
  @JsonValue('weekly')
  weekly('weekly', 'Cada semana'),
  @JsonValue('monthly')
  monthly('monthly', 'Cada mes'),
  @JsonValue('yearly')
  yearly('yearly', 'Cada año');

  const ErrandRecurrence(this.apiValue, this.labelEs);

  final String apiValue;
  final String labelEs;
}

enum ErrandReminder {
  @JsonValue('none')
  none('none', 'Sin recordatorio'),
  @JsonValue('atStart')
  atStart('atStart', 'A la hora'),
  @JsonValue('minutes30')
  minutes30('minutes30', '30 minutos antes'),
  @JsonValue('hour1')
  hour1('hour1', '1 hora antes'),
  @JsonValue('hours2')
  hours2('hours2', '2 horas antes'),
  @JsonValue('dayBefore')
  dayBefore('dayBefore', '1 día antes');

  const ErrandReminder(this.apiValue, this.labelEs);

  final String apiValue;
  final String labelEs;

  /// A whole-day errand only takes none or the day before.
  static List<ErrandReminder> choices({required bool wholeDay}) =>
      wholeDay ? const [none, dayBefore] : values;

  /// The day before a whole-day errand rings at 20:00.
  String label({required bool wholeDay}) =>
      wholeDay && this == dayBefore ? '$labelEs (a las 20:00)' : labelEs;
}

enum ErrandStatus {
  @JsonValue('open')
  open('open'),
  @JsonValue('done')
  done('done');

  const ErrandStatus(this.apiValue);

  final String apiValue;
}

/// The errand object of `docs/api.md`.
///
/// [date] and the times are in the group's time zone.
@JsonSerializable()
class Errand {
  const Errand({
    required this.errandId,
    required this.title,
    required this.category,
    required this.notes,
    required this.assignee,
    required this.date,
    required this.startTime,
    required this.endTime,
    required this.location,
    required this.recurrence,
    required this.reminder,
    required this.status,
    required this.completedAt,
    required this.completedBy,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
    this.attachmentCount = 0,
  });

  factory Errand.fromJson(Map<String, dynamic> json) => _$ErrandFromJson(json);

  final String errandId;
  final String title;

  /// One added to the API after this build shows as "Otros".
  @JsonKey(unknownEnumValue: ErrandCategory.other)
  final ErrandCategory category;
  final String? notes;

  /// `null` means it's for everyone in the group.
  final UserRef? assignee;

  /// `yyyy-MM-dd`.
  final String date;

  /// `HH:mm`. Without it the errand is for the whole day.
  final String? startTime;
  final String? endTime;
  final String? location;
  // A value a newer API adds must not break the list (as with category)
  @JsonKey(unknownEnumValue: ErrandRecurrence.none)
  final ErrandRecurrence recurrence;
  @JsonKey(unknownEnumValue: ErrandReminder.none)
  final ErrandReminder reminder;
  final int attachmentCount;
  final ErrandStatus status;
  final DateTime? completedAt;
  final UserRef? completedBy;
  final UserRef? createdBy;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isDone => status == ErrandStatus.done;

  bool get isAllDay => startTime == null;

  /// "Todos" when it's for everyone.
  String get assigneeName => assignee?.displayName ?? 'Todos';

  Map<String, dynamic> toJson() => _$ErrandToJson(this);
}

@JsonSerializable()
class ErrandsPage {
  const ErrandsPage({required this.items, required this.nextCursor});

  factory ErrandsPage.fromJson(Map<String, dynamic> json) =>
      _$ErrandsPageFromJson(json);

  final List<Errand> items;
  final String? nextCursor;

  Map<String, dynamic> toJson() => _$ErrandsPageToJson(this);
}

@JsonSerializable()
class CompleteErrandResponse {
  const CompleteErrandResponse({required this.completed, required this.next});

  factory CompleteErrandResponse.fromJson(Map<String, dynamic> json) =>
      _$CompleteErrandResponseFromJson(json);

  final Errand completed;
  final Errand? next;

  Map<String, dynamic> toJson() => _$CompleteErrandResponseToJson(this);
}

/// Body of `POST /api/groups/{groupId}/errands`.
@JsonSerializable(createFactory: false)
class CreateErrandRequest {
  const CreateErrandRequest({
    required this.title,
    required this.date,
    this.category = ErrandCategory.other,
    this.notes,
    this.assigneeId,
    this.startTime,
    this.endTime,
    this.location,
    this.recurrence = ErrandRecurrence.none,
    this.reminder = ErrandReminder.none,
  });

  final String title;
  final ErrandCategory category;
  final String? notes;
  final String? assigneeId;
  final String date;
  final String? startTime;
  final String? endTime;
  final String? location;
  final ErrandRecurrence recurrence;
  final ErrandReminder reminder;

  Map<String, dynamic> toJson() => _$CreateErrandRequestToJson(this);
}

/// Body of `PATCH /api/groups/{groupId}/errands/{errandId}`: only what
/// changes. `title`, `category`, `date`, `recurrence` and `reminder` aren't
/// nullable; the rest are cleared with an explicit `null`.
class UpdateErrandRequest {
  const UpdateErrandRequest({
    this.title,
    this.category,
    this.notes = const PatchField.absent(),
    this.assigneeId = const PatchField.absent(),
    this.date,
    this.startTime = const PatchField.absent(),
    this.endTime = const PatchField.absent(),
    this.location = const PatchField.absent(),
    this.recurrence,
    this.reminder,
  });

  final String? title;
  final ErrandCategory? category;
  final PatchField<String?> notes;
  final PatchField<String?> assigneeId;
  final String? date;
  final PatchField<String?> startTime;
  final PatchField<String?> endTime;
  final PatchField<String?> location;
  final ErrandRecurrence? recurrence;
  final ErrandReminder? reminder;

  bool get isEmpty => toJson().isEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (title != null) 'title': title,
    if (category != null) 'category': category!.apiValue,
    if (notes.isSet) 'notes': notes.value,
    if (assigneeId.isSet) 'assigneeId': assigneeId.value,
    if (date != null) 'date': date,
    if (startTime.isSet) 'startTime': startTime.value,
    if (endTime.isSet) 'endTime': endTime.value,
    if (location.isSet) 'location': location.value,
    if (recurrence != null) 'recurrence': recurrence!.apiValue,
    if (reminder != null) 'reminder': reminder!.apiValue,
  };
}

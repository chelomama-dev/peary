import 'package:json_annotation/json_annotation.dart';

import '../../tasks/data/task_dtos.dart' show PatchField, TaskUserRef;

part 'event_dtos.g.dart';

/// An appointment of a group (`/api/groups/{groupId}/events`).
///
/// Dates and times are in the group's time zone. With no times, it lasts the
/// whole day (or days, from [startDate] to [endDate]).
@JsonSerializable(explicitToJson: true)
class EventItem {
  const EventItem({
    required this.eventId,
    required this.title,
    required this.notes,
    required this.location,
    required this.startDate,
    required this.startTime,
    required this.endDate,
    required this.endTime,
    required this.participants,
    required this.reminderMinutesBefore,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
  });

  factory EventItem.fromJson(Map<String, dynamic> json) =>
      _$EventItemFromJson(json);

  final String eventId;
  final String title;
  final String? notes;
  final String? location;
  final String startDate;
  final String? startTime;
  final String endDate;
  final String? endTime;

  /// Empty means it's for the whole group.
  final List<TaskUserRef> participants;
  final int? reminderMinutesBefore;
  final TaskUserRef createdBy;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isAllDay => startTime == null;

  /// Whether the event touches [date] (`yyyy-MM-dd`), both ends included.
  bool coversDate(String date) =>
      startDate.compareTo(date) <= 0 && endDate.compareTo(date) >= 0;

  Map<String, dynamic> toJson() => _$EventItemToJson(this);
}

@JsonSerializable(explicitToJson: true)
class EventsList {
  const EventsList({required this.items});

  factory EventsList.fromJson(Map<String, dynamic> json) =>
      _$EventsListFromJson(json);

  final List<EventItem> items;

  Map<String, dynamic> toJson() => _$EventsListToJson(this);
}

/// Body of `POST /api/groups/{groupId}/events`.
@JsonSerializable(includeIfNull: true)
class CreateEventRequest {
  const CreateEventRequest({
    required this.title,
    required this.startDate,
    required this.endDate,
    this.notes,
    this.location,
    this.startTime,
    this.endTime,
    this.participantIds = const [],
    this.reminderMinutesBefore,
  });

  factory CreateEventRequest.fromJson(Map<String, dynamic> json) =>
      _$CreateEventRequestFromJson(json);

  final String title;
  final String? notes;
  final String? location;
  final String startDate;
  final String? startTime;
  final String endDate;
  final String? endTime;
  final List<String> participantIds;
  final int? reminderMinutesBefore;

  Map<String, dynamic> toJson() => _$CreateEventRequestToJson(this);
}

/// Body of `PATCH /api/groups/{groupId}/events/{eventId}`: only the fields
/// that change. `title`, `startDate`, `endDate` and `participantIds` aren't
/// nullable; the rest are cleared with an explicit `null`.
class UpdateEventRequest {
  const UpdateEventRequest({
    this.title,
    this.notes = const PatchField.absent(),
    this.location = const PatchField.absent(),
    this.startDate,
    this.startTime = const PatchField.absent(),
    this.endDate,
    this.endTime = const PatchField.absent(),
    this.participantIds,
    this.reminderMinutesBefore = const PatchField.absent(),
  });

  final String? title;
  final PatchField<String?> notes;
  final PatchField<String?> location;
  final String? startDate;
  final PatchField<String?> startTime;
  final String? endDate;
  final PatchField<String?> endTime;
  final List<String>? participantIds;
  final PatchField<int?> reminderMinutesBefore;

  bool get isEmpty => toJson().isEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
        if (title != null) 'title': title,
        if (notes.isSet) 'notes': notes.value,
        if (location.isSet) 'location': location.value,
        if (startDate != null) 'startDate': startDate,
        if (startTime.isSet) 'startTime': startTime.value,
        if (endDate != null) 'endDate': endDate,
        if (endTime.isSet) 'endTime': endTime.value,
        if (participantIds != null) 'participantIds': participantIds,
        if (reminderMinutesBefore.isSet)
          'reminderMinutesBefore': reminderMinutesBefore.value,
      };
}

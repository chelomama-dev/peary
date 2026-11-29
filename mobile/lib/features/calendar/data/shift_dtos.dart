import 'package:json_annotation/json_annotation.dart';

import '../../tasks/data/task_dtos.dart' show PatchField;

part 'shift_dtos.g.dart';

/// A work shift type of the signed-in user (`/api/me/shift-types`).
///
/// Times are the worker's local wall time (`HH:mm`), with no time zone
/// (ADR 0004). An `endTime` earlier than or equal to `startTime` ends the
/// next day.
@JsonSerializable()
class ShiftType {
  const ShiftType({
    required this.shiftTypeId,
    required this.name,
    required this.code,
    required this.color,
    required this.startTime,
    required this.endTime,
  });

  factory ShiftType.fromJson(Map<String, dynamic> json) =>
      _$ShiftTypeFromJson(json);

  final String shiftTypeId;
  final String name;
  final String code;

  /// `#RRGGBB`.
  final String color;
  final String? startTime;
  final String? endTime;

  bool get hasHours => startTime != null && endTime != null;

  Map<String, dynamic> toJson() => _$ShiftTypeToJson(this);
}

@JsonSerializable()
class ShiftTypesList {
  const ShiftTypesList({required this.items});

  factory ShiftTypesList.fromJson(Map<String, dynamic> json) =>
      _$ShiftTypesListFromJson(json);

  final List<ShiftType> items;

  Map<String, dynamic> toJson() => _$ShiftTypesListToJson(this);
}

/// Body of `POST /api/me/shift-types`.
@JsonSerializable(includeIfNull: true)
class CreateShiftTypeRequest {
  const CreateShiftTypeRequest({
    required this.name,
    required this.code,
    required this.color,
    this.startTime,
    this.endTime,
  });

  factory CreateShiftTypeRequest.fromJson(Map<String, dynamic> json) =>
      _$CreateShiftTypeRequestFromJson(json);

  final String name;
  final String code;
  final String color;
  final String? startTime;
  final String? endTime;

  Map<String, dynamic> toJson() => _$CreateShiftTypeRequestToJson(this);
}

/// Body of `PATCH /api/me/shift-types/{shiftTypeId}`: only the fields that
/// change. `name`, `code` and `color` aren't nullable; to remove the hours,
/// send both times as `null`.
class UpdateShiftTypeRequest {
  const UpdateShiftTypeRequest({
    this.name,
    this.code,
    this.color,
    this.startTime = const PatchField.absent(),
    this.endTime = const PatchField.absent(),
  });

  final String? name;
  final String? code;
  final String? color;
  final PatchField<String?> startTime;
  final PatchField<String?> endTime;

  bool get isEmpty =>
      name == null &&
      code == null &&
      color == null &&
      !startTime.isSet &&
      !endTime.isSet;

  Map<String, dynamic> toJson() => <String, dynamic>{
        if (name != null) 'name': name,
        if (code != null) 'code': code,
        if (color != null) 'color': color,
        if (startTime.isSet) 'startTime': startTime.value,
        if (endTime.isSet) 'endTime': endTime.value,
      };
}

/// One day of a shift calendar. In `PUT /api/me/shifts` a `null`
/// [shiftTypeId] clears the day; it is always sent explicitly.
@JsonSerializable(includeIfNull: true)
class ShiftDay {
  const ShiftDay({required this.date, required this.shiftTypeId});

  factory ShiftDay.fromJson(Map<String, dynamic> json) =>
      _$ShiftDayFromJson(json);

  /// `yyyy-MM-dd`, the worker's local date.
  final String date;
  final String? shiftTypeId;

  Map<String, dynamic> toJson() => _$ShiftDayToJson(this);

  @override
  bool operator ==(Object other) =>
      other is ShiftDay &&
      other.date == date &&
      other.shiftTypeId == shiftTypeId;

  @override
  int get hashCode => Object.hash(date, shiftTypeId);

  @override
  String toString() => 'ShiftDay($date, $shiftTypeId)';
}

/// Response of `GET /api/me/shifts`.
@JsonSerializable()
class MyShifts {
  const MyShifts({required this.items});

  factory MyShifts.fromJson(Map<String, dynamic> json) =>
      _$MyShiftsFromJson(json);

  final List<ShiftDay> items;

  Map<String, dynamic> toJson() => _$MyShiftsToJson(this);
}

/// Body of `PUT /api/me/shifts`.
@JsonSerializable(explicitToJson: true)
class PaintShiftsRequest {
  const PaintShiftsRequest({required this.days});

  factory PaintShiftsRequest.fromJson(Map<String, dynamic> json) =>
      _$PaintShiftsRequestFromJson(json);

  final List<ShiftDay> days;

  Map<String, dynamic> toJson() => _$PaintShiftsRequestToJson(this);
}

/// One member's shifts in `GET /api/groups/{groupId}/shifts`.
@JsonSerializable(explicitToJson: true)
class MemberShifts {
  const MemberShifts({
    required this.userId,
    required this.name,
    required this.shiftTypes,
    required this.days,
  });

  factory MemberShifts.fromJson(Map<String, dynamic> json) =>
      _$MemberShiftsFromJson(json);

  final String userId;
  final String? name;
  final List<ShiftType> shiftTypes;
  final List<ShiftDay> days;

  ShiftType? typeById(String? shiftTypeId) {
    for (final type in shiftTypes) {
      if (type.shiftTypeId == shiftTypeId) return type;
    }
    return null;
  }

  Map<String, dynamic> toJson() => _$MemberShiftsToJson(this);
}

/// Response of `GET /api/groups/{groupId}/shifts`.
@JsonSerializable(explicitToJson: true)
class GroupShifts {
  const GroupShifts({required this.members});

  factory GroupShifts.fromJson(Map<String, dynamic> json) =>
      _$GroupShiftsFromJson(json);

  final List<MemberShifts> members;

  Map<String, dynamic> toJson() => _$GroupShiftsToJson(this);
}

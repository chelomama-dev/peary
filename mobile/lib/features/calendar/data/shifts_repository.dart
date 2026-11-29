import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_client.dart';
import '../../../core/config.dart';
import '../../../core/demo/demo_store.dart';
import 'shift_dtos.dart';

/// The signed-in user's shift types and shifts (`/api/me/...`), and the
/// shifts a group sees (`/api/groups/{groupId}/shifts`). ADR 0004.
abstract interface class ShiftsRepository {
  Future<List<ShiftType>> listShiftTypes();

  Future<ShiftType> createShiftType(CreateShiftTypeRequest request);

  Future<ShiftType> updateShiftType(
    String shiftTypeId,
    UpdateShiftTypeRequest request,
  );

  /// Also deletes every shift of that type.
  Future<void> deleteShiftType(String shiftTypeId);

  Future<List<ShiftDay>> listMyShifts({
    required String from,
    required String to,
  });

  /// Paints or clears ([ShiftDay.shiftTypeId] `null`) the days sent.
  Future<void> paintShifts(List<ShiftDay> days);

  Future<GroupShifts> listGroupShifts(
    String groupId, {
    required String from,
    required String to,
  });
}

class HttpShiftsRepository implements ShiftsRepository {
  const HttpShiftsRepository(this._client);

  final ApiClient _client;

  @override
  Future<List<ShiftType>> listShiftTypes() async {
    final json = await _client.getJson('/api/me/shift-types');
    return ShiftTypesList.fromJson(json).items;
  }

  @override
  Future<ShiftType> createShiftType(CreateShiftTypeRequest request) async {
    final json = await _client.postJson(
      '/api/me/shift-types',
      data: request.toJson(),
    );
    return ShiftType.fromJson(json);
  }

  @override
  Future<ShiftType> updateShiftType(
    String shiftTypeId,
    UpdateShiftTypeRequest request,
  ) async {
    final json = await _client.patchJson(
      '/api/me/shift-types/$shiftTypeId',
      data: request.toJson(),
    );
    return ShiftType.fromJson(json);
  }

  @override
  Future<void> deleteShiftType(String shiftTypeId) async {
    await _client.deleteNoContent('/api/me/shift-types/$shiftTypeId');
  }

  @override
  Future<List<ShiftDay>> listMyShifts({
    required String from,
    required String to,
  }) async {
    final json = await _client.getJson(
      '/api/me/shifts',
      queryParameters: {'from': from, 'to': to},
    );
    return MyShifts.fromJson(json).items;
  }

  @override
  Future<void> paintShifts(List<ShiftDay> days) async {
    await _client.putNoContent(
      '/api/me/shifts',
      data: PaintShiftsRequest(days: days).toJson(),
    );
  }

  @override
  Future<GroupShifts> listGroupShifts(
    String groupId, {
    required String from,
    required String to,
  }) async {
    final json = await _client.getJson(
      '/api/groups/$groupId/shifts',
      queryParameters: {'from': from, 'to': to},
    );
    return GroupShifts.fromJson(json);
  }
}

class DemoShiftsRepository implements ShiftsRepository {
  const DemoShiftsRepository(this._store);

  final DemoStore _store;

  @override
  Future<List<ShiftType>> listShiftTypes() async => _store.listShiftTypes();

  @override
  Future<ShiftType> createShiftType(CreateShiftTypeRequest request) async =>
      _store.createShiftType(request);

  @override
  Future<ShiftType> updateShiftType(
    String shiftTypeId,
    UpdateShiftTypeRequest request,
  ) async =>
      _store.updateShiftType(shiftTypeId, request);

  @override
  Future<void> deleteShiftType(String shiftTypeId) async =>
      _store.deleteShiftType(shiftTypeId);

  @override
  Future<List<ShiftDay>> listMyShifts({
    required String from,
    required String to,
  }) async =>
      _store.listMyShifts(from, to);

  @override
  Future<void> paintShifts(List<ShiftDay> days) async =>
      _store.paintShifts(days);

  @override
  Future<GroupShifts> listGroupShifts(
    String groupId, {
    required String from,
    required String to,
  }) async =>
      _store.listGroupShifts(groupId, from, to);
}

final shiftsRepositoryProvider = Provider<ShiftsRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.demoMode) {
    return DemoShiftsRepository(ref.watch(demoStoreProvider));
  }
  return HttpShiftsRepository(ref.watch(apiClientProvider));
});

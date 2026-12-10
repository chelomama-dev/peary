import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_client.dart';
import '../../../core/config.dart';
import '../../../core/demo/demo_store.dart';
import 'errand_dtos.dart';

/// The `status` of the list: the calendar asks for [all].
enum ErrandStatusFilter { open, done, all }

/// A group's errands (`/api/groups/{groupId}/errands`).
abstract interface class ErrandsRepository {
  /// One page. [assignee] is `me` (mine or for everyone), `everyone` or a
  /// `userId`; [from] and [to] are `yyyy-MM-dd`, both included.
  Future<ErrandsPage> listErrands(
    String groupId, {
    ErrandStatusFilter status = ErrandStatusFilter.open,
    String? assignee,
    ErrandCategory? category,
    String? from,
    String? to,
    String? cursor,
    int limit = 50,
  });

  Future<Errand> getErrand(String groupId, String errandId);

  Future<Errand> createErrand(String groupId, CreateErrandRequest request);

  Future<Errand> updateErrand(
    String groupId,
    String errandId,
    UpdateErrandRequest request,
  );

  Future<void> deleteErrand(String groupId, String errandId);

  Future<CompleteErrandResponse> completeErrand(
    String groupId,
    String errandId,
  );

  Future<Errand> reopenErrand(String groupId, String errandId);
}

class HttpErrandsRepository implements ErrandsRepository {
  const HttpErrandsRepository(this._client);

  final ApiClient _client;

  String _path(String groupId, [String? errandId]) => errandId == null
      ? '/api/groups/$groupId/errands'
      : '/api/groups/$groupId/errands/$errandId';

  @override
  Future<ErrandsPage> listErrands(
    String groupId, {
    ErrandStatusFilter status = ErrandStatusFilter.open,
    String? assignee,
    ErrandCategory? category,
    String? from,
    String? to,
    String? cursor,
    int limit = 50,
  }) async {
    final json = await _client.getJson(
      _path(groupId),
      queryParameters: <String, dynamic>{
        'status': status.name,
        'assignee': ?assignee,
        'category': ?category?.apiValue,
        'from': ?from,
        'to': ?to,
        'cursor': ?cursor,
        'limit': limit,
      },
    );
    return ErrandsPage.fromJson(json);
  }

  @override
  Future<Errand> getErrand(String groupId, String errandId) async =>
      Errand.fromJson(await _client.getJson(_path(groupId, errandId)));

  @override
  Future<Errand> createErrand(
    String groupId,
    CreateErrandRequest request,
  ) async => Errand.fromJson(
    await _client.postJson(_path(groupId), data: request.toJson()),
  );

  @override
  Future<Errand> updateErrand(
    String groupId,
    String errandId,
    UpdateErrandRequest request,
  ) async => Errand.fromJson(
    await _client.patchJson(_path(groupId, errandId), data: request.toJson()),
  );

  @override
  Future<void> deleteErrand(String groupId, String errandId) =>
      _client.deleteNoContent(_path(groupId, errandId));

  @override
  Future<CompleteErrandResponse> completeErrand(
    String groupId,
    String errandId,
  ) async => CompleteErrandResponse.fromJson(
    await _client.postJson('${_path(groupId, errandId)}/complete'),
  );

  @override
  Future<Errand> reopenErrand(String groupId, String errandId) async =>
      Errand.fromJson(
        await _client.postJson('${_path(groupId, errandId)}/reopen'),
      );
}

/// In memory, for `DEMO=true`.
class DemoErrandsRepository implements ErrandsRepository {
  const DemoErrandsRepository(this._store);

  final DemoStore _store;

  @override
  Future<ErrandsPage> listErrands(
    String groupId, {
    ErrandStatusFilter status = ErrandStatusFilter.open,
    String? assignee,
    ErrandCategory? category,
    String? from,
    String? to,
    String? cursor,
    int limit = 50,
  }) async => _store.listErrands(
    groupId,
    status: status,
    assignee: assignee,
    category: category,
    from: from,
    to: to,
    cursor: cursor,
    limit: limit,
  );

  @override
  Future<Errand> getErrand(String groupId, String errandId) async =>
      _store.getErrand(groupId, errandId);

  @override
  Future<Errand> createErrand(
    String groupId,
    CreateErrandRequest request,
  ) async => _store.createErrand(groupId, request);

  @override
  Future<Errand> updateErrand(
    String groupId,
    String errandId,
    UpdateErrandRequest request,
  ) async => _store.updateErrand(groupId, errandId, request);

  @override
  Future<void> deleteErrand(String groupId, String errandId) async =>
      _store.deleteErrand(groupId, errandId);

  @override
  Future<CompleteErrandResponse> completeErrand(
    String groupId,
    String errandId,
  ) async => _store.completeErrand(groupId, errandId);

  @override
  Future<Errand> reopenErrand(String groupId, String errandId) async =>
      _store.reopenErrand(groupId, errandId);
}

final errandsRepositoryProvider = Provider<ErrandsRepository>((ref) {
  if (ref.watch(appConfigProvider).demoMode) {
    return DemoErrandsRepository(ref.watch(demoStoreProvider));
  }
  return HttpErrandsRepository(ref.watch(apiClientProvider));
});

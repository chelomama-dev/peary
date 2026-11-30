import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../config.dart';

/// The push registration of this phone (docs/api.md, "Register this phone"
/// and "Stop push notifications").
abstract interface class DevicesRepository {
  Future<void> register(
    String installationId, {
    required String platform,
    required String pushToken,
  });

  Future<void> unregister(String installationId);
}

class HttpDevicesRepository implements DevicesRepository {
  const HttpDevicesRepository(this._client);

  final ApiClient _client;

  @override
  Future<void> register(
    String installationId, {
    required String platform,
    required String pushToken,
  }) => _client.putNoContent(
    '/api/me/devices/$installationId',
    data: {'platform': platform, 'pushToken': pushToken},
  );

  @override
  Future<void> unregister(String installationId) => _client.deleteNoContent(
    '/api/me/devices/$installationId',
    bestEffortAuth: true,
  );
}

class DemoDevicesRepository implements DevicesRepository {
  /// Push token per installation id.
  final Map<String, String> tokens = {};

  @override
  Future<void> register(
    String installationId, {
    required String platform,
    required String pushToken,
  }) async {
    tokens[installationId] = pushToken;
  }

  @override
  Future<void> unregister(String installationId) async {
    tokens.remove(installationId);
  }
}

final devicesRepositoryProvider = Provider<DevicesRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.demoMode) return DemoDevicesRepository();
  return HttpDevicesRepository(ref.watch(apiClientProvider));
});

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/api/api_client.dart';
import 'package:peary/core/auth/authenticator.dart';
import 'package:peary/core/config.dart';
import 'package:peary/core/push/devices_repository.dart';

class _RecordingAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  final bodies = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final bytes = <int>[
      if (requestStream != null)
        await for (final chunk in requestStream) ...chunk,
    ];
    bodies.add(utf8.decode(bytes));
    return ResponseBody.fromString('', 204);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('registers and removes this phone as docs/api.md describes', () async {
    final adapter = _RecordingAdapter();
    final repository = HttpDevicesRepository(
      ApiClient(
        createDio(
          baseUrl: 'http://api.test',
          authenticator: FakeAuthenticator(accessToken: 'jwt'),
          httpClientAdapter: adapter,
        ),
      ),
    );

    await repository.register(
      'install-1',
      platform: 'android',
      pushToken: 'fcm-registration-token',
    );
    await repository.unregister('install-1');

    expect(adapter.requests.map((r) => '${r.method} ${r.uri.path}'), [
      'PUT /api/me/devices/install-1',
      'DELETE /api/me/devices/install-1',
    ]);
    expect(jsonDecode(adapter.bodies.first), {
      'platform': 'android',
      'pushToken': 'fcm-registration-token',
    });
    expect(adapter.requests.first.headers['Authorization'], 'Bearer jwt');
  });

  test('demo mode keeps the registration in memory, without the API', () async {
    final container = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(
          const AppConfig(apiBaseUrl: 'http://api.test', demoMode: true),
        ),
      ],
    );
    addTearDown(container.dispose);

    final repository = container.read(devicesRepositoryProvider);

    expect(repository, isA<DemoDevicesRepository>());
    await repository.register('i', platform: 'android', pushToken: 't');
    expect((repository as DemoDevicesRepository).tokens, {'i': 't'});
    await repository.unregister('i');
    await repository.unregister('i');
    expect(repository.tokens, isEmpty);
  });
}

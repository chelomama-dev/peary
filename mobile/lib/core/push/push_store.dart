import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Whether this phone may receive somebody's notifications.
enum PushStoreStatus {
  /// Never registered, or unregistered since.
  none,

  /// Set before registering: from here on there is something to undo.
  registered,

  /// Its session ended and the push provider still has to unregister it.
  releasing,
}

/// What the phone remembers about push between starts. It is not part of the
/// session: signing out keeps the installation id.
abstract interface class PushStore {
  /// A UUID generated once per installation (docs/api.md).
  Future<String> installationId();

  Future<PushStoreStatus> status();

  Future<void> setStatus(PushStoreStatus value);

  /// Takes the notification whose tap started the app. `false` if it was
  /// handled before: Android hands it out again when it recreates a killed app.
  Future<bool> claimInitialTap(String messageId);

  /// A notification tapped with the app in the background was handled.
  Future<void> rememberTap(String messageId);
}

class SecurePushStore implements PushStore {
  SecurePushStore([this._storage = const FlutterSecureStorage()]);

  static const _idKey = 'peary_installation_id_v1';
  static const _statusKey = 'peary_push_status_v1';

  // Two, because it is the first one that Android keeps for the task, however
  // many come later.
  static const _initialTapKey = 'peary_push_initial_tap_v1';
  static const _lastTapKey = 'peary_push_last_tap_v1';

  final FlutterSecureStorage _storage;
  Future<String>? _installationId;

  @override
  Future<String> installationId() =>
      _installationId ??= _readOrCreateId().catchError((Object error) {
        _installationId = null;
        throw error;
      });

  Future<String> _readOrCreateId() async {
    final stored = await _storage.read(key: _idKey);
    if (stored != null && stored.isNotEmpty) return stored;
    final id = _uuidV4();
    await _storage.write(key: _idKey, value: id);
    return id;
  }

  /// A random UUID (RFC 9562, version 4). Too little to add a package for.
  static String _uuidV4() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = [
      for (final byte in bytes) byte.toRadixString(16).padLeft(2, '0'),
    ].join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }

  @override
  Future<PushStoreStatus> status() async {
    final stored = await _storage.read(key: _statusKey);
    if (stored == null) return PushStoreStatus.none;
    return PushStoreStatus.values.asNameMap()[stored] ??
        PushStoreStatus.registered;
  }

  @override
  Future<void> setStatus(PushStoreStatus value) =>
      value == PushStoreStatus.none
      ? _storage.delete(key: _statusKey)
      : _storage.write(key: _statusKey, value: value.name);

  @override
  Future<bool> claimInitialTap(String messageId) async {
    if (messageId == await _storage.read(key: _initialTapKey) ||
        messageId == await _storage.read(key: _lastTapKey)) {
      return false;
    }
    await _storage.write(key: _initialTapKey, value: messageId);
    return true;
  }

  @override
  Future<void> rememberTap(String messageId) =>
      _storage.write(key: _lastTapKey, value: messageId);
}

final pushStoreProvider = Provider<PushStore>((ref) => SecurePushStore());

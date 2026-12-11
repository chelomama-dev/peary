import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/auth/entra_authenticator.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const key = 'peary_auth_session_v1';

  Future<String?> raw() => const FlutterSecureStorage().read(key: key);

  test('a stored session reads back the same both ways', () async {
    FlutterSecureStorage.setMockInitialValues({});
    const storage = SecureTokenStorage();
    await storage.write(
      const StoredAuthSession(
        accessToken: 'a',
        refreshToken: 'r',
        deletionPending: true,
      ),
    );

    final read = await storage.read();
    final peeked = await storage.readOrThrow();
    expect(read?.refreshToken, 'r');
    expect(peeked?.refreshToken, 'r');
    expect(peeked?.deletionPending, isTrue);
  });

  test('nothing stored is null both ways', () async {
    FlutterSecureStorage.setMockInitialValues({});
    const storage = SecureTokenStorage();
    expect(await storage.read(), isNull);
    expect(await storage.readOrThrow(), isNull);
  });

  test('readOrThrow throws on an unreadable session and keeps it', () async {
    FlutterSecureStorage.setMockInitialValues({key: 'not json'});
    const storage = SecureTokenStorage();

    await expectLater(storage.readOrThrow(), throwsA(anything));
    expect(await raw(), 'not json');
  });

  test('read clears an unreadable session and reads it as none', () async {
    FlutterSecureStorage.setMockInitialValues({key: '["not", "a", "map"]'});
    const storage = SecureTokenStorage();

    expect(await storage.read(), isNull);
    expect(await raw(), isNull);
  });
}

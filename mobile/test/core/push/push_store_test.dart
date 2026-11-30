import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/auth/entra_authenticator.dart';
import 'package:peary/core/push/push_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  final uuidV4 = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  test('the installation id is a UUID generated once and kept', () async {
    final id = await SecurePushStore().installationId();

    expect(id, matches(uuidV4));
    // Another instance stands for the next start of the app.
    expect(await SecurePushStore().installationId(), id);
  });

  test('callers at the same time get the same id', () async {
    final store = SecurePushStore();

    final ids = await Future.wait([
      store.installationId(),
      store.installationId(),
    ]);

    expect(ids.toSet(), hasLength(1));
  });

  test('the id survives clearing the session (sign-out)', () async {
    final store = SecurePushStore();
    final id = await store.installationId();
    const tokens = SecureTokenStorage();
    await tokens.write(const StoredAuthSession(accessToken: 'a'));

    await tokens.clear();

    expect(await SecurePushStore().installationId(), id);
  });

  test('remembers whether this phone may still be registered', () async {
    expect(await SecurePushStore().mayBeRegistered(), isFalse);

    await SecurePushStore().setMayBeRegistered(true);
    expect(await SecurePushStore().mayBeRegistered(), isTrue);

    await SecurePushStore().setMayBeRegistered(false);
    expect(await SecurePushStore().mayBeRegistered(), isFalse);
  });
}

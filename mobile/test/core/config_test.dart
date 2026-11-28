import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/config.dart';

void main() {
  group('EntraConfig redirect URI normalization', () {
    test('lowercases the scheme while preserving path casing', () {
      final config = EntraConfig(
        tenantId: '11111111-1111-1111-1111-111111111111',
        clientId: '22222222-2222-2222-2222-222222222222',
        apiScope: 'api://33333333-3333-3333-3333-333333333333/access_as_user',
        redirectUri: '  Dev.Chelomama.Peary://AuthCallback  ',
      );

      expect(config.redirectUri, 'dev.chelomama.peary://AuthCallback');
    });

    test('falls back to defaultRedirectUri when empty or missing scheme', () {
      expect(
        EntraConfig.normalizeRedirectUri(''),
        EntraConfig.defaultRedirectUri,
      );
      expect(
        EntraConfig.normalizeRedirectUri('   '),
        EntraConfig.defaultRedirectUri,
      );
      expect(
        EntraConfig.normalizeRedirectUri('://auth'),
        EntraConfig.defaultRedirectUri,
      );
      expect(
        EntraConfig.normalizeRedirectUri('dev.chelomama.peary'),
        EntraConfig.defaultRedirectUri,
      );
    });
  });
}

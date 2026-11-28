import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Microsoft Entra External ID settings supplied via `--dart-define`.
class EntraConfig {
  EntraConfig({
    required this.tenantId,
    required this.clientId,
    required this.apiScope,
    String redirectUri = defaultRedirectUri,
  }) : redirectUri = normalizeRedirectUri(redirectUri);

  /// Default custom redirect URI registered on `peary-android` for AppAuth.
  static const String defaultRedirectUri = 'dev.chelomama.peary://auth';

  final String tenantId;
  final String clientId;
  final String apiScope;

  /// Redirect URI with its scheme normalized to lowercase to match Gradle's
  /// `appAuthRedirectScheme` manifest placeholder.
  final String redirectUri;

  /// Normalizes a custom redirect URI by trimming whitespace and lowercasing
  /// its scheme so manifest and OAuth request always match.
  ///
  /// Falls back to [defaultRedirectUri] if [raw] is empty or lacks a valid
  /// `scheme://...` prefix.
  static String normalizeRedirectUri(String raw) {
    final trimmed = raw.trim();
    final separator = trimmed.indexOf('://');
    if (separator <= 0) {
      return defaultRedirectUri;
    }
    final scheme = trimmed.substring(0, separator).trim().toLowerCase();
    if (scheme.isEmpty) {
      return defaultRedirectUri;
    }
    return '$scheme${trimmed.substring(separator)}';
  }

  /// External ID authority URL (ADR 0001).
  String get authority => 'https://$tenantId.ciamlogin.com/$tenantId/v2.0';

  /// OpenID Connect discovery document URL for this external tenant.
  String get discoveryUrl => '$authority/.well-known/openid-configuration';

  /// Delegated scopes requested during sign-in and silent token refresh.
  List<String> get scopes => [
        apiScope,
        'openid',
        'offline_access',
        'profile',
        'email',
      ];
}

/// Runtime configuration supplied via `--dart-define`.
class AppConfig {
  const AppConfig({
    required this.apiBaseUrl,
    required this.demoMode,
    this.entra,
  });

  factory AppConfig.fromEnvironment() {
    const rawUrl = String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: 'http://10.0.2.2:5080',
    );
    const demo = bool.fromEnvironment('DEMO', defaultValue: false);
    const tenantId = String.fromEnvironment('ENTRA_TENANT_ID');
    const clientId = String.fromEnvironment('ENTRA_CLIENT_ID');
    const apiScope = String.fromEnvironment('ENTRA_API_SCOPE');
    const redirectUri = String.fromEnvironment(
      'ENTRA_REDIRECT_URI',
      defaultValue: EntraConfig.defaultRedirectUri,
    );

    final trimmedTenant = tenantId.trim();
    final trimmedClient = clientId.trim();
    final trimmedScope = apiScope.trim();
    final trimmedRedirect = redirectUri.trim();

    final entra = trimmedTenant.isNotEmpty &&
            trimmedClient.isNotEmpty &&
            trimmedScope.isNotEmpty
        ? EntraConfig(
            tenantId: trimmedTenant,
            clientId: trimmedClient,
            apiScope: trimmedScope,
            redirectUri: EntraConfig.normalizeRedirectUri(trimmedRedirect),
          )
        : null;

    return AppConfig(
      apiBaseUrl: rawUrl.endsWith('/')
          ? rawUrl.substring(0, rawUrl.length - 1)
          : rawUrl,
      demoMode: demo,
      entra: entra,
    );
  }

  final String apiBaseUrl;
  final bool demoMode;
  final EntraConfig? entra;

  bool get hasEntraConfig => entra != null;
}

final appConfigProvider = Provider<AppConfig>((ref) {
  return AppConfig.fromEnvironment();
});

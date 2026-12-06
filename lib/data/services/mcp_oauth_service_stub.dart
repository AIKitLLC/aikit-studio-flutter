import 'package:http/http.dart' as http;

import '../../domain/models/oauth_models.dart';

/// Web/non-IO stub for browser loopback OAuth.
class McpOAuthService {
  McpOAuthService({http.Client? httpClient});

  bool get supportsBrowserLogin => false;

  Future<OAuthCredentials> signInWithBrowser(String endpointUrl) async {
    throw UnsupportedError(
      'Loopback browser OAuth is supported on desktop platforms (macOS, Linux, Windows).',
    );
  }

  Future<OAuthCredentials?> loadSavedCredentials(String endpointUrl) async =>
      null;

  Future<OAuthCredentials> refreshCredentials(
    OAuthCredentials credentials,
  ) async {
    throw UnsupportedError('Token refresh is not supported on this platform.');
  }

  Future<void> clearSavedCredentials() async {}

  Future<void> cancelPendingSignIn() async {}
}

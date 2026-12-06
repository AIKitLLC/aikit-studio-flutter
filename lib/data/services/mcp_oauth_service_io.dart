import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../../domain/models/oauth_models.dart';

/// Desktop OAuth 2.1 + PKCE (S256) + Dynamic Client Registration + Loopback
/// Browser Sign-in service for AI Kit Studio MCP v2.
class McpOAuthService {
  McpOAuthService({
    http.Client? httpClient,
    Future<void> Function(Uri url)? browserLauncher,
    String? storageFilePath,
  })  : _http = httpClient ?? http.Client(),
        _browserLauncher = browserLauncher ?? _defaultOpenBrowser,
        _storageFilePath = storageFilePath;

  final http.Client _http;
  final Future<void> Function(Uri url) _browserLauncher;
  final String? _storageFilePath;

  HttpServer? _activeCallbackServer;
  Completer<Map<String, String>>? _pendingCallback;

  bool get supportsBrowserLogin =>
      Platform.isMacOS || Platform.isLinux || Platform.isWindows;

  /// Generates a cryptographically random PKCE verifier and S256 challenge.
  static PkcePair generatePkcePair() {
    final verifier = _randomBase64Url(32);
    final digest = sha256.convert(utf8.encode(verifier));
    final challenge = base64UrlEncode(digest.bytes).replaceAll('=', '');
    return PkcePair(verifier: verifier, challenge: challenge);
  }

  /// Builds the RFC 7636 PKCE authorization URL to launch in the system browser.
  static Uri buildAuthorizationUrl({
    required OAuthServerMetadata metadata,
    required String clientId,
    required String redirectUri,
    required String state,
    required PkcePair pkce,
    String scope = 'mcp',
  }) {
    final base = Uri.parse(metadata.authorizationEndpoint);
    return base.replace(
      queryParameters: <String, String>{
        ...base.queryParameters,
        'response_type': 'code',
        'client_id': clientId,
        'redirect_uri': redirectUri,
        'scope': scope,
        'state': state,
        'code_challenge': pkce.challenge,
        'code_challenge_method': 'S256',
      },
    );
  }

  /// Discovers OAuth 2.1 server metadata from `<origin>/.well-known/oauth-authorization-server`.
  Future<OAuthServerMetadata> discoverMetadata(String endpointUrl) async {
    final uri = Uri.parse(endpointUrl);
    final origin = '${uri.scheme}://${uri.authority}';
    final wellKnown = Uri.parse('$origin/.well-known/oauth-authorization-server');
    final resp = await _http.get(
      wellKnown,
      headers: const <String, String>{'Accept': 'application/json'},
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw OAuthFlowException(
        'OAuth discovery failed (HTTP ${resp.statusCode}) at $wellKnown',
      );
    }
    final decoded = jsonDecode(resp.body);
    if (decoded is! Map) {
      throw OAuthFlowException('Invalid OAuth metadata payload.');
    }
    final meta = OAuthServerMetadata.fromJson(Map<String, dynamic>.from(decoded));
    if (meta.authorizationEndpoint.isEmpty ||
        meta.tokenEndpoint.isEmpty ||
        meta.registrationEndpoint.isEmpty) {
      throw OAuthFlowException(
        'OAuth server metadata is missing required endpoints.',
      );
    }
    return meta;
  }

  /// Dynamically registers a public PKCE desktop client via RFC 7591.
  Future<({String clientId, String? clientSecret})> registerClient({
    required OAuthServerMetadata metadata,
    required String redirectUri,
  }) async {
    final resp = await _http.post(
      Uri.parse(metadata.registrationEndpoint),
      headers: const <String, String>{
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
      body: jsonEncode(<String, dynamic>{
        'client_name': 'AI Kit Studio Flutter',
        'redirect_uris': <String>[redirectUri],
        'grant_types': <String>['authorization_code', 'refresh_token'],
        'response_types': <String>['code'],
        'token_endpoint_auth_method': 'none',
        'scope': 'mcp',
      }),
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw OAuthFlowException(
        'Dynamic client registration failed (HTTP ${resp.statusCode}): ${resp.body}',
      );
    }
    final decoded = jsonDecode(resp.body);
    if (decoded is! Map || decoded['client_id'] == null) {
      throw OAuthFlowException('Client registration returned no client_id.');
    }
    return (
      clientId: decoded['client_id'].toString(),
      clientSecret: decoded['client_secret']?.toString(),
    );
  }

  /// Exchanges an authorization code + PKCE verifier for access/refresh tokens.
  Future<OAuthCredentials> exchangeCode({
    required String origin,
    required OAuthServerMetadata metadata,
    required String clientId,
    String? clientSecret,
    required String redirectUri,
    required String code,
    required String codeVerifier,
  }) async {
    final body = <String, String>{
      'grant_type': 'authorization_code',
      'client_id': clientId,
      if (clientSecret != null && clientSecret.isNotEmpty)
        'client_secret': clientSecret,
      'code': code,
      'redirect_uri': redirectUri,
      'code_verifier': codeVerifier,
    };
    final resp = await _http.post(
      Uri.parse(metadata.tokenEndpoint),
      headers: const <String, String>{
        'Content-Type': 'application/x-www-form-urlencoded',
        'Accept': 'application/json',
      },
      body: body,
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw OAuthFlowException(
        'Token exchange failed (HTTP ${resp.statusCode}): ${resp.body}',
      );
    }
    final decoded = jsonDecode(resp.body);
    if (decoded is! Map || decoded['access_token'] == null) {
      throw OAuthFlowException('Token endpoint returned no access_token.');
    }
    final expiresIn = (decoded['expires_in'] as num?)?.toInt();
    return OAuthCredentials(
      origin: origin,
      clientId: clientId,
      clientSecret: clientSecret,
      tokenEndpoint: metadata.tokenEndpoint,
      accessToken: decoded['access_token'].toString(),
      refreshToken: decoded['refresh_token']?.toString(),
      expiresAt: expiresIn != null
          ? DateTime.now().toUtc().add(Duration(seconds: expiresIn))
          : null,
    );
  }

  /// Refreshes an expired access token silently using the saved refresh token.
  Future<OAuthCredentials> refreshCredentials(
    OAuthCredentials credentials,
  ) async {
    if (!credentials.canRefresh) {
      throw OAuthFlowException('No refresh token available.');
    }
    final resp = await _http.post(
      Uri.parse(credentials.tokenEndpoint),
      headers: const <String, String>{
        'Content-Type': 'application/x-www-form-urlencoded',
        'Accept': 'application/json',
      },
      body: <String, String>{
        'grant_type': 'refresh_token',
        'client_id': credentials.clientId,
        if (credentials.clientSecret != null &&
            credentials.clientSecret!.isNotEmpty)
          'client_secret': credentials.clientSecret!,
        'refresh_token': credentials.refreshToken!,
      },
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw OAuthFlowException(
        'Token refresh failed (HTTP ${resp.statusCode}): ${resp.body}',
      );
    }
    final decoded = jsonDecode(resp.body);
    if (decoded is! Map || decoded['access_token'] == null) {
      throw OAuthFlowException('Refresh endpoint returned no access_token.');
    }
    final expiresIn = (decoded['expires_in'] as num?)?.toInt();
    final updated = OAuthCredentials(
      origin: credentials.origin,
      clientId: credentials.clientId,
      clientSecret: credentials.clientSecret,
      tokenEndpoint: credentials.tokenEndpoint,
      accessToken: decoded['access_token'].toString(),
      refreshToken:
          decoded['refresh_token']?.toString() ?? credentials.refreshToken,
      expiresAt: expiresIn != null
          ? DateTime.now().toUtc().add(Duration(seconds: expiresIn))
          : null,
    );
    await saveCredentials(updated);
    return updated;
  }

  /// Executes the complete 1-click browser OAuth 2.1 PKCE login flow:
  /// discovery -> loopback server -> client registration -> open system browser
  /// -> callback verification -> token exchange -> `0600` local save.
  Future<OAuthCredentials> signInWithBrowser(String endpointUrl) async {
    await cancelPendingSignIn();
    final uri = Uri.parse(endpointUrl);
    final origin = '${uri.scheme}://${uri.authority}';

    final metadata = await discoverMetadata(endpointUrl);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _activeCallbackServer = server;
    final redirectUri = 'http://127.0.0.1:${server.port}/callback';

    final client = await registerClient(
      metadata: metadata,
      redirectUri: redirectUri,
    );
    final pkce = generatePkcePair();
    final state = _randomBase64Url(24);
    final authUrl = buildAuthorizationUrl(
      metadata: metadata,
      clientId: client.clientId,
      redirectUri: redirectUri,
      state: state,
      pkce: pkce,
    );

    final callbackCompleter = Completer<Map<String, String>>();
    _pendingCallback = callbackCompleter;

    server.listen((HttpRequest req) async {
      if (req.uri.path != '/callback') {
        req.response
          ..statusCode = HttpStatus.notFound
          ..write('Not found');
        await req.response.close();
        return;
      }
      final params = req.uri.queryParameters;
      final ok = params['error'] == null &&
          params['code'] != null &&
          params['state'] == state;
      req.response
        ..statusCode = ok ? HttpStatus.ok : HttpStatus.badRequest
        ..headers.contentType = ContentType.html
        ..write(_callbackHtml(ok: ok, error: params['error_description'] ?? params['error']));
      await req.response.close();

      if (!callbackCompleter.isCompleted) {
        callbackCompleter.complete(params);
      }
    });

    try {
      await _browserLauncher(authUrl);
      final params = await callbackCompleter.future.timeout(
        const Duration(minutes: 3),
        onTimeout: () => throw OAuthFlowException(
          'Browser sign-in timed out after 3 minutes.',
        ),
      );
      if (params['error'] != null) {
        throw OAuthFlowException(
          'Authorization refused: ${params['error_description'] ?? params['error']}',
        );
      }
      if (params['state'] != state) {
        throw OAuthFlowException('OAuth state mismatch. Please try again.');
      }
      final code = params['code'];
      if (code == null || code.isEmpty) {
        throw OAuthFlowException('No authorization code received.');
      }
      final creds = await exchangeCode(
        origin: origin,
        metadata: metadata,
        clientId: client.clientId,
        clientSecret: client.clientSecret,
        redirectUri: redirectUri,
        code: code,
        codeVerifier: pkce.verifier,
      );
      await saveCredentials(creds);
      return creds;
    } finally {
      await _closeCallbackServer();
    }
  }

  Future<void> cancelPendingSignIn() async {
    final pending = _pendingCallback;
    _pendingCallback = null;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(OAuthFlowException('Sign-in cancelled.'));
    }
    await _closeCallbackServer();
  }

  Future<void> _closeCallbackServer() async {
    final srv = _activeCallbackServer;
    _activeCallbackServer = null;
    _pendingCallback = null;
    if (srv != null) {
      await srv.close(force: true);
    }
  }

  Future<void> saveCredentials(OAuthCredentials creds) async {
    final file = File(_resolveStoragePath());
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(creds.toJson()),
    );
    if (!Platform.isWindows) {
      try {
        await Process.run('chmod', <String>['600', file.path]);
      } catch (_) {
        // Best-effort permission tightening.
      }
    }
  }

  Future<OAuthCredentials?> loadSavedCredentials(String endpointUrl) async {
    final file = File(_resolveStoragePath());
    if (!await file.exists()) return null;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      final creds = OAuthCredentials.fromJson(Map<String, dynamic>.from(decoded));
      final uri = Uri.parse(endpointUrl);
      final origin = '${uri.scheme}://${uri.authority}';
      if (creds.origin != origin || creds.accessToken.isEmpty) return null;
      return creds;
    } catch (_) {
      return null;
    }
  }

  Future<void> clearSavedCredentials() async {
    final file = File(_resolveStoragePath());
    if (await file.exists()) {
      await file.delete();
    }
  }

  String _resolveStoragePath() {
    if (_storageFilePath != null && _storageFilePath.isNotEmpty) {
      return _storageFilePath;
    }
    final home = Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    return '$home/.aikit-studio-flutter-auth.json';
  }

  static Future<void> _defaultOpenBrowser(Uri url) async {
    if (Platform.isMacOS) {
      await Process.run('open', <String>[url.toString()]);
    } else if (Platform.isLinux) {
      await Process.run('xdg-open', <String>[url.toString()]);
    } else if (Platform.isWindows) {
      await Process.run('cmd', <String>['/c', 'start', '', url.toString()]);
    } else {
      throw OAuthFlowException('Cannot open browser automatically on this OS.');
    }
  }

  static String _randomBase64Url(int byteLength) {
    final rng = Random.secure();
    final bytes = List<int>.generate(byteLength, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  static String _callbackHtml({required bool ok, String? error}) {
    final title = ok ? 'Signed in to AI Kit Studio' : 'Sign-in could not complete';
    final body = ok
        ? 'Authentication succeeded. You can close this browser tab and return to AI Kit Studio Flutter.'
        : 'Error: ${error ?? 'Unknown error'}. Please return to the app and try again.';
    final accent = ok ? '#10B981' : '#F43F5E';
    return '''
<!doctype html>
<html>
<head>
  <meta charset="utf-8" />
  <title>$title</title>
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, sans-serif; background: #0b0d12; color: #f8fafc; display: grid; place-items: center; min-height: 100vh; margin: 0; }
    .card { background: #151923; border: 1px solid rgba(255,255,255,0.1); border-radius: 16px; padding: 28px 32px; max-width: 440px; text-align: center; }
    .dot { width: 12px; height: 12px; border-radius: 50%; background: $accent; display: inline-block; margin-right: 8px; }
    h1 { font-size: 20px; margin: 0 0 10px; }
    p { color: #94a3b8; font-size: 14px; line-height: 1.5; margin: 0; }
  </style>
</head>
<body>
  <div class="card">
    <h1><span class="dot"></span>$title</h1>
    <p>$body</p>
  </div>
</body>
</html>
''';
  }
}

class OAuthFlowException implements Exception {
  OAuthFlowException(this.message);
  final String message;

  @override
  String toString() => message;
}

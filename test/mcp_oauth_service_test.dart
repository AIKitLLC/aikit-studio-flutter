import 'dart:convert';
import 'dart:io';

import 'package:aikit_studio_flutter/data/services/mcp_oauth_service_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('PKCE S256 pair matches SHA-256 base64url specification', () {
    final pkce = McpOAuthService.generatePkcePair();
    expect(pkce.verifier.length, greaterThanOrEqualTo(43));
    final expected =
        base64UrlEncode(sha256.convert(utf8.encode(pkce.verifier)).bytes)
            .replaceAll('=', '');
    expect(pkce.challenge, expected);
  });

  test('full OAuth 2.1 PKCE browser loopback flow, persistence, and refresh',
      () async {
    final tempDir = await Directory.systemTemp.createTemp('aikit-oauth-test-');
    addTearDown(() => tempDir.delete(recursive: true));
    final storePath = '${tempDir.path}/auth.json';

    String? registeredRedirect;
    String? exchangedVerifier;

    final mockHttp = MockClient((request) async {
      final path = request.url.path;
      if (path == '/.well-known/oauth-authorization-server') {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'issuer': 'https://studio-api.ai-kit.net',
            'authorization_endpoint': 'https://studio-api.ai-kit.net/oauth/authorize',
            'token_endpoint': 'https://studio-api.ai-kit.net/oauth/token',
            'registration_endpoint': 'https://studio-api.ai-kit.net/oauth/register',
            'scopes_supported': <String>['mcp'],
          }),
          200,
        );
      }

      if (path == '/oauth/register') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final uris = body['redirect_uris'] as List;
        registeredRedirect = uris.first.toString();
        expect(body['token_endpoint_auth_method'], 'none');
        return http.Response(
          jsonEncode(<String, dynamic>{
            'client_id': 'dyn-client-123',
            'redirect_uris': uris,
            'token_endpoint_auth_method': 'none',
          }),
          201,
        );
      }

      if (path == '/oauth/token') {
        final fields = Uri.splitQueryString(request.body);
        if (fields['grant_type'] == 'authorization_code') {
          exchangedVerifier = fields['code_verifier'];
          expect(fields['code'], 'auth-code-xyz');
          expect(fields['client_id'], 'dyn-client-123');
          expect(fields['redirect_uri'], registeredRedirect);
          return http.Response(
            jsonEncode(<String, dynamic>{
              'access_token': 'acc-token-1',
              'refresh_token': 'ref-token-1',
              'expires_in': 3600,
            }),
            200,
          );
        }
        if (fields['grant_type'] == 'refresh_token') {
          expect(fields['refresh_token'], 'ref-token-1');
          return http.Response(
            jsonEncode(<String, dynamic>{
              'access_token': 'acc-token-2',
              'refresh_token': 'ref-token-2',
              'expires_in': 3600,
            }),
            200,
          );
        }
      }

      return http.Response('Unexpected: ${request.url}', 404);
    });

    final service = McpOAuthService(
      httpClient: mockHttp,
      storageFilePath: storePath,
      browserLauncher: (Uri authUrl) async {
        // Simulate the user completing sign-in in the browser and redirecting back
        expect(authUrl.queryParameters['code_challenge_method'], 'S256');
        final redirect = Uri.parse(authUrl.queryParameters['redirect_uri']!);
        final state = authUrl.queryParameters['state']!;
        final callbackUri = redirect.replace(
          queryParameters: <String, String>{
            'code': 'auth-code-xyz',
            'state': state,
          },
        );
        final client = HttpClient();
        final req = await client.getUrl(callbackUri);
        final resp = await req.close();
        expect(resp.statusCode, HttpStatus.ok);
        client.close();
      },
    );

    final creds = await service.signInWithBrowser(
      'https://studio-api.ai-kit.net/mcp/v2',
    );
    expect(creds.accessToken, 'acc-token-1');
    expect(creds.refreshToken, 'ref-token-1');
    expect(exchangedVerifier, isNotNull);

    // Persisted on disk and reloadable across restarts
    final loaded = await service.loadSavedCredentials(
      'https://studio-api.ai-kit.net/mcp/v2/read',
    );
    expect(loaded?.accessToken, 'acc-token-1');
    expect(loaded?.clientId, 'dyn-client-123');

    // Silent refresh works and updates storage
    final refreshed = await service.refreshCredentials(creds);
    expect(refreshed.accessToken, 'acc-token-2');
    expect(refreshed.refreshToken, 'ref-token-2');
  });
}

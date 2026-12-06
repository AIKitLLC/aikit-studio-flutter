import 'package:flutter/foundation.dart';

/// RFC 8414 OAuth 2.1 Authorization Server Metadata from
/// `<origin>/.well-known/oauth-authorization-server`.
@immutable
class OAuthServerMetadata {
  const OAuthServerMetadata({
    required this.issuer,
    required this.authorizationEndpoint,
    required this.tokenEndpoint,
    required this.registrationEndpoint,
    this.scopesSupported = const <String>['mcp'],
  });

  final String issuer;
  final String authorizationEndpoint;
  final String tokenEndpoint;
  final String registrationEndpoint;
  final List<String> scopesSupported;

  factory OAuthServerMetadata.fromJson(Map<String, dynamic> json) {
    final scopesRaw = json['scopes_supported'];
    return OAuthServerMetadata(
      issuer: (json['issuer'] ?? '').toString(),
      authorizationEndpoint: (json['authorization_endpoint'] ?? '').toString(),
      tokenEndpoint: (json['token_endpoint'] ?? '').toString(),
      registrationEndpoint: (json['registration_endpoint'] ?? '').toString(),
      scopesSupported: scopesRaw is List
          ? scopesRaw.map((e) => e.toString()).toList(growable: false)
          : const <String>['mcp'],
    );
  }
}

/// Persisted OAuth 2.1 PKCE credentials for one AI Kit Studio origin.
@immutable
class OAuthCredentials {
  const OAuthCredentials({
    required this.origin,
    required this.clientId,
    required this.tokenEndpoint,
    required this.accessToken,
    this.clientSecret,
    this.refreshToken,
    this.expiresAt,
  });

  final String origin;
  final String clientId;
  final String? clientSecret;
  final String tokenEndpoint;
  final String accessToken;
  final String? refreshToken;
  final DateTime? expiresAt;

  /// Treats tokens within 60 seconds of expiry as expired to trigger refresh.
  bool get isExpired {
    final exp = expiresAt;
    if (exp == null) return false;
    return DateTime.now().toUtc().isAfter(
          exp.subtract(const Duration(seconds: 60)),
        );
  }

  bool get canRefresh =>
      refreshToken != null &&
      refreshToken!.trim().isNotEmpty &&
      tokenEndpoint.trim().isNotEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'origin': origin,
        'clientId': clientId,
        if (clientSecret != null) 'clientSecret': clientSecret,
        'tokenEndpoint': tokenEndpoint,
        'accessToken': accessToken,
        if (refreshToken != null) 'refreshToken': refreshToken,
        if (expiresAt != null) 'expiresAt': expiresAt!.toUtc().toIso8601String(),
      };

  factory OAuthCredentials.fromJson(Map<String, dynamic> json) {
    final rawExp = json['expiresAt']?.toString();
    return OAuthCredentials(
      origin: (json['origin'] ?? '').toString(),
      clientId: (json['clientId'] ?? '').toString(),
      clientSecret: json['clientSecret']?.toString(),
      tokenEndpoint: (json['tokenEndpoint'] ?? '').toString(),
      accessToken: (json['accessToken'] ?? '').toString(),
      refreshToken: json['refreshToken']?.toString(),
      expiresAt: rawExp != null ? DateTime.tryParse(rawExp)?.toUtc() : null,
    );
  }
}

/// PKCE verifier + S256 challenge pair (RFC 7636).
@immutable
class PkcePair {
  const PkcePair({required this.verifier, required this.challenge});

  final String verifier;
  final String challenge;
}

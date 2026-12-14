import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../domain/models/mcp_models.dart';
import '../../domain/models/oauth_models.dart';
import '../services/mcp_http_service.dart';
import '../services/mcp_oauth_service.dart';

/// Repository for AI Kit Studio's directory-first `/mcp/v2` protocol,
/// including 1-click OAuth 2.1 + PKCE browser sign-in and token refresh.
class StudioMcpRepository {
  StudioMcpRepository({
    required McpHttpService service,
    McpOAuthService? oauthService,
  })  : _service = service,
        _oauth = oauthService ?? McpOAuthService();

  final McpHttpService _service;
  final McpOAuthService _oauth;

  static const int maxClientUiCacheEntries = 64;
  final Map<String, ({McpUiRenderResult result, DateTime expiresAt})>
      _uiCacheByRequestKey =
      <String, ({McpUiRenderResult result, DateTime expiresAt})>{};
  final Map<String, ({McpUiRenderResult result, DateTime expiresAt})>
      _uiCacheByKey =
      <String, ({McpUiRenderResult result, DateTime expiresAt})>{};

  bool _connected = false;
  bool get isConnected => _connected;
  int get cachedUiSurfaceCount => _uiCacheByKey.length;
  bool get supportsBrowserLogin => _oauth.supportsBrowserLogin;
  String? get sessionId => _service.sessionId;

  Future<Map<String, dynamic>> connect(McpConnectionConfig config) async {
    clearUiRenderCache();
    final res = await _service.initialize(config);
    _connected = true;
    return res;
  }

  /// Launches the system browser for OAuth 2.1 + PKCE sign-in, saves the
  /// resulting credentials (`0600`), and returns the authenticated config.
  Future<({McpConnectionConfig config, Map<String, dynamic> serverInfo})>
      signInWithBrowser(McpConnectionConfig baseConfig) async {
    final creds = await _oauth.signInWithBrowser(baseConfig.endpointUrl);
    final authedConfig = baseConfig.copyWith(bearerToken: creds.accessToken);
    final info = await connect(authedConfig);
    return (config: authedConfig, serverInfo: info);
  }

  Future<void> cancelBrowserSignIn() => _oauth.cancelPendingSignIn();

  /// Restores previously saved OAuth credentials for [baseConfig.endpointUrl],
  /// silently refreshing the access token if needed, then connects to MCP v2.
  Future<({McpConnectionConfig config, Map<String, dynamic> serverInfo})?>
      restoreSavedSession(McpConnectionConfig baseConfig) async {
    final saved = await _oauth.loadSavedCredentials(baseConfig.endpointUrl);
    if (saved == null) return null;

    OAuthCredentials active = saved;
    if (saved.isExpired) {
      if (!saved.canRefresh) return null;
      active = await _oauth.refreshCredentials(saved);
    }

    final authedConfig = baseConfig.copyWith(bearerToken: active.accessToken);
    final info = await connect(authedConfig);
    return (config: authedConfig, serverInfo: info);
  }

  Future<void> signOut() async {
    disconnect();
    await _oauth.clearSavedCredentials();
  }

  void disconnect() {
    _service.resetSession();
    _connected = false;
    clearUiRenderCache();
  }

  void clearUiRenderCache() {
    _uiCacheByRequestKey.clear();
    _uiCacheByKey.clear();
  }

  /// Calls Studio's `studio_search` meta-tool to discover domain operations and
  /// their JSON Schema (`inputSchema`), which AGUL renders directly into native forms.
  Future<List<McpToolDescriptor>> searchOperations({
    required McpConnectionConfig config,
    String? query,
    String? area,
    bool includeSchema = true,
    int limit = 25,
  }) async {
    final args = <String, dynamic>{
      'includeSchema': includeSchema,
      'limit': limit,
      if (query != null && query.trim().isNotEmpty) 'query': query.trim(),
      if (area != null && area.trim().isNotEmpty && area != 'all')
        'area': area.trim(),
    };
    final result = await _service.callTool(
      config: config,
      name: 'studio_search',
      arguments: args,
    );
    if (result.isError) {
      throw McpHttpException(result.rawText);
    }
    final parsed = result.parsedJson;
    if (parsed is Map && parsed['tools'] is List) {
      return (parsed['tools'] as List)
          .whereType<Map>()
          .map((e) => McpToolDescriptor.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false);
    }
    return const <McpToolDescriptor>[];
  }

  /// Executes a single Studio operation via `studio_execute`.
  Future<McpCallResult> executeOperation({
    required McpConnectionConfig config,
    required String toolName,
    Map<String, dynamic> arguments = const <String, dynamic>{},
  }) {
    return _service.callTool(
      config: config,
      name: 'studio_execute',
      arguments: <String, dynamic>{
        'tool': toolName,
        'arguments': arguments,
      },
    );
  }

  static const int _maxCanonicalDepth = 32;
  static const int _maxClientTtlSeconds = 86400;

  /// Validates, renders, and caches an A2UI v0.8 or AGUL (`agul-app/1`) UI payload
  /// via MCP `studio_render_ui`, checking the bounded caller+origin scoped client
  /// TTL cache first so identical renders return in 0 ms with 0 network/token overhead.
  Future<McpUiRenderResult> renderUi({
    required McpConnectionConfig config,
    required String protocol,
    required Object spec,
    String mode = 'surface',
    String? title,
    String? surfaceId,
    String? fallbackMarkdown,
    int? ttlSeconds,
    bool bypassCache = false,
  }) async {
    final normTitle = title != null && title.trim().isNotEmpty ? title.trim() : null;
    final normSurfaceId =
        surfaceId != null && surfaceId.trim().isNotEmpty ? surfaceId.trim() : null;
    final normFallback = fallbackMarkdown != null && fallbackMarkdown.trim().isNotEmpty
        ? fallbackMarkdown.trim()
        : null;

    final scope = _cacheScope(config);
    final requestKey = _hashRequestKey(<String, Object?>{
      'scope': scope,
      'protocol': protocol,
      'mode': mode,
      'title': normTitle,
      'surfaceId': normSurfaceId,
      'spec': spec,
      'fallbackMarkdown': normFallback,
    });

    if (!bypassCache) {
      final hit = _readLocalCache(_uiCacheByRequestKey, requestKey);
      if (hit != null) {
        return hit.copyWith(clientCacheHit: true);
      }
    }

    final result = await _service.callTool(
      config: config,
      name: mcpRenderUiToolName,
      arguments: <String, dynamic>{
        'protocol': protocol,
        'mode': mode,
        'spec': spec,
        'title': ?normTitle,
        'surfaceId': ?normSurfaceId,
        'fallbackMarkdown': ?normFallback,
        'ttlSeconds': ?ttlSeconds,
        if (bypassCache) 'bypassCache': true,
      },
    );
    if (result.isError) {
      throw McpHttpException(result.rawText);
    }

    final rendered = parseUiRenderResult(result, fallbackProtocol: protocol);
    _storeLocalCache(scope: scope, requestKey: requestKey, rendered: rendered);
    return rendered;
  }

  /// Replays a cached UI surface by [cacheKey] from the caller+origin scoped local
  /// RAM cache first, falling back to server-side `studio_render_ui({ cacheKey })`.
  Future<McpUiRenderResult> replayCachedUi({
    required McpConnectionConfig config,
    required String cacheKey,
  }) async {
    final trimmed = cacheKey.trim();
    final scope = _cacheScope(config);
    final scopedKey = '$scope:$trimmed';
    final local = _readLocalCache(_uiCacheByKey, scopedKey);
    if (local != null) {
      return local.copyWith(clientCacheHit: true);
    }

    final result = await _service.callTool(
      config: config,
      name: mcpRenderUiToolName,
      arguments: <String, dynamic>{'cacheKey': trimmed},
    );
    if (result.isError) {
      throw McpHttpException(result.rawText);
    }

    final rendered = parseUiRenderResult(result);
    _storeLocalCache(scope: scope, requestKey: null, rendered: rendered);
    return rendered;
  }

  /// Reads a cached UI resource directly via MCP `resources/read`.
  Future<McpEmbeddedResource?> readCachedUiResource({
    required McpConnectionConfig config,
    required String resourceUri,
  }) async {
    final items = await _service.readResource(
      config: config,
      uri: resourceUri,
    );
    return items.isEmpty ? null : items.first;
  }

  /// Extracts a typed [McpUiRenderResult] from any `studio_render_ui` [McpCallResult].
  static McpUiRenderResult parseUiRenderResult(
    McpCallResult result, {
    String fallbackProtocol = mcpUiA2uiProtocol,
  }) {
    final structured = result.structuredContent;
    final uiResource = result.firstUiResource;
    final cacheMap = structured != null && structured['cache'] is Map
        ? Map<String, dynamic>.from(structured['cache'] as Map)
        : const <String, dynamic>{};

    final mimeType = (structured?['mimeType'] ??
            uiResource?.mimeType ??
            (fallbackProtocol == mcpUiAgulProtocol
                ? mcpUiAgulMimeType
                : mcpUiA2uiMimeType))
        .toString();
    final protocol = (structured?['protocol'] ??
            (mimeType == mcpUiAgulMimeType
                ? mcpUiAgulProtocol
                : mcpUiA2uiProtocol))
        .toString();
    final payload = (structured?['payload'] ?? uiResource?.text ?? '').toString();
    if (payload.isEmpty) {
      throw McpHttpException(
        'studio_render_ui response did not contain a UI payload or resource.',
      );
    }

    final rawTtl = cacheMap['ttlSeconds'];
    final ttlSeconds = rawTtl is num && rawTtl.toInt() > 0
        ? rawTtl.toInt().clamp(1, _maxClientTtlSeconds)
        : 3600;

    return McpUiRenderResult(
      protocol: protocol,
      mode: (structured?['mode'] ?? 'surface').toString(),
      mimeType: mimeType,
      payload: payload,
      fallbackMarkdown:
          (structured?['fallbackMarkdown'] ?? result.rawText).toString(),
      cacheKey: (cacheMap['key'] ?? '').toString(),
      resourceUri: (cacheMap['uri'] ?? uiResource?.uri ?? '').toString(),
      ttlSeconds: ttlSeconds,
      title: structured?['title']?.toString(),
      surfaceId: structured?['surfaceId']?.toString(),
      serverCacheHit: cacheMap['hit'] == true,
      clientCacheHit: false,
    );
  }

  McpUiRenderResult? _readLocalCache(
    Map<String, ({McpUiRenderResult result, DateTime expiresAt})> store,
    String key,
  ) {
    final entry = store[key];
    if (entry == null) return null;
    if (DateTime.now().isAfter(entry.expiresAt)) {
      store.remove(key);
      return null;
    }
    return entry.result;
  }

  void _storeLocalCache({
    required String scope,
    required String? requestKey,
    required McpUiRenderResult rendered,
  }) {
    final expiresAt = DateTime.now().add(Duration(seconds: rendered.ttlSeconds));
    final entry = (result: rendered, expiresAt: expiresAt);
    if (requestKey != null) {
      _evictIfNeeded(_uiCacheByRequestKey);
      _uiCacheByRequestKey[requestKey] = entry;
    }
    if (rendered.cacheKey.isNotEmpty) {
      _evictIfNeeded(_uiCacheByKey);
      _uiCacheByKey['$scope:${rendered.cacheKey}'] = entry;
    }
  }

  /// Non-reversible SHA-256 scope over endpoint origin + caller bearer token so
  /// raw tokens never appear in cache keys and switching accounts/origins cannot
  /// leak another caller's cached UI surfaces.
  static String _cacheScope(McpConnectionConfig config) {
    final material = '${config.endpointUrl.trim()}\u0000${config.bearerToken.trim()}';
    return sha256.convert(utf8.encode(material)).toString();
  }

  /// Produces a fixed-length SHA-256 hex key from a depth-bounded, key-sorted
  /// canonical JSON representation so map keys stay small and order-independent.
  static String _hashRequestKey(Map<String, Object?> payload) {
    final buf = StringBuffer();
    _writeCanonicalJson(payload, buf, 0, Set<Object>.identity());
    return sha256.convert(utf8.encode(buf.toString())).toString();
  }

  static void _writeCanonicalJson(
    Object? value,
    StringBuffer out,
    int depth,
    Set<Object> active,
  ) {
    if (depth > _maxCanonicalDepth) {
      throw McpHttpException(
        'UI spec exceeds maximum nesting depth of $_maxCanonicalDepth.',
      );
    }
    if (value == null || value is bool || value is num || value is String) {
      out.write(jsonEncode(value));
      return;
    }
    if (!active.add(value)) {
      throw McpHttpException('UI spec contains a circular reference.');
    }
    try {
      if (value is List) {
        out.write('[');
        for (var i = 0; i < value.length; i += 1) {
          if (i > 0) out.write(',');
          _writeCanonicalJson(value[i], out, depth + 1, active);
        }
        out.write(']');
        return;
      }
      if (value is Map) {
        final entries = <MapEntry<String, Object?>>[];
        for (final entry in value.entries) {
          if (entry.key is! String) {
            throw McpHttpException(
              'UI spec map keys must be strings (found ${entry.key.runtimeType}).',
            );
          }
          entries.add(MapEntry<String, Object?>(entry.key as String, entry.value));
        }
        entries.sort((a, b) => a.key.compareTo(b.key));
        out.write('{');
        for (var i = 0; i < entries.length; i += 1) {
          if (i > 0) out.write(',');
          out.write(jsonEncode(entries[i].key));
          out.write(':');
          _writeCanonicalJson(entries[i].value, out, depth + 1, active);
        }
        out.write('}');
        return;
      }
      throw McpHttpException(
        'Unsupported value type in UI spec: ${value.runtimeType}.',
      );
    } finally {
      active.remove(value);
    }
  }

  static void _evictIfNeeded(
    Map<String, ({McpUiRenderResult result, DateTime expiresAt})> store,
  ) {
    final now = DateTime.now();
    store.removeWhere((_, value) => now.isAfter(value.expiresAt));
    while (store.length >= maxClientUiCacheEntries) {
      store.remove(store.keys.first);
    }
  }

  /// Built-in Studio MCP v2 sample operations so users can test AGUL form
  /// generation offline before signing in.
  static List<McpToolDescriptor> sampleOperations() {
    return const <McpToolDescriptor>[
      McpToolDescriptor(
        name: 'get_work_items',
        area: 'work_items',
        access: 'read',
        method: 'GET',
        path: '/api/work-items',
        description: 'List work items in an AI Kit Studio project.',
        inputSchema: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'project': <String, dynamic>{
              'type': 'string',
              'title': 'Project Public ID',
              'x-agul-placeholder': '9475ca62-3ea5-4daf-b7a6-9520c1c1f2a1',
            },
            'state': <String, dynamic>{
              'type': 'string',
              'title': 'State Filter',
              'x-agul-widget': 'choice-cards',
              'x-agul-choices': <Map<String, String>>[
                {'value': 'working', 'label': 'Working'},
                {'value': 'needs_input', 'label': 'Needs Input'},
                {'value': 'ready_to_review', 'label': 'Ready to Review'},
                {'value': 'stopped', 'label': 'Stopped'},
              ],
            },
            'limit': <String, dynamic>{
              'type': 'number',
              'title': 'Limit',
              'default': 25,
            },
          },
        },
      ),
      McpToolDescriptor(
        name: 'post_work_items',
        area: 'work_items',
        access: 'write',
        method: 'POST',
        path: '/api/work-items',
        description: 'Create an async work item driven by the project coordinator.',
        inputSchema: <String, dynamic>{
          'type': 'object',
          'required': <String>['projectId', 'title'],
          'properties': <String, dynamic>{
            'projectId': <String, dynamic>{
              'type': 'string',
              'title': 'Project Public ID',
              'x-agul-placeholder': '9475ca62-3ea5-4daf-b7a6-9520c1c1f2a1',
            },
            'title': <String, dynamic>{
              'type': 'string',
              'title': 'Work Item Title',
              'x-agul-placeholder': '[auto] Audit schedule throughput',
            },
            'severity': <String, dynamic>{
              'type': 'string',
              'title': 'Severity',
              'x-agul-widget': 'choice-cards',
              'x-agul-choices': <Map<String, String>>[
                {'value': 'S1', 'label': 'S1 · Urgent'},
                {'value': 'S2', 'label': 'S2 · Normal'},
                {'value': 'S3', 'label': 'S3 · Low'},
              ],
            },
            'summary': <String, dynamic>{
              'type': 'string',
              'title': 'Brief / Summary',
              'x-agul-placeholder': 'WHY, scope, and acceptance criteria...',
            },
          },
        },
      ),
      McpToolDescriptor(
        name: 'get_schedules_list',
        area: 'schedules',
        access: 'read',
        method: 'GET',
        path: '/schedules/list',
        description: 'List recurring dogfood & self-learning schedules.',
        inputSchema: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'limit': <String, dynamic>{
              'type': 'number',
              'title': 'Page Size',
              'default': 10,
            },
            'search': <String, dynamic>{
              'type': 'string',
              'title': 'Search Keyword',
              'x-agul-placeholder': 'Dogfood',
            },
          },
        },
      ),
    ];
  }
}

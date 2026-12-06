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

  bool _connected = false;
  bool get isConnected => _connected;
  bool get supportsBrowserLogin => _oauth.supportsBrowserLogin;
  String? get sessionId => _service.sessionId;

  Future<Map<String, dynamic>> connect(McpConnectionConfig config) async {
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

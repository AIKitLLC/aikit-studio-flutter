import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../../data/repositories/studio_mcp_repository.dart';
import '../../../../domain/models/a2ui_models.dart';
import '../../../../domain/models/mcp_models.dart';
import '../../../core/a2ui/studio_a2ui_surface_builder.dart';
import '../../../core/theme/studio_theme.dart';

/// Compact MVVM ViewModel uniting ONLY:
/// 1) Studio MCP v2 (`/mcp/v2` + OAuth 2.1 PKCE + 2-tier cached `studio_render_ui`),
/// 2) Server-driven A2UI v0.8 surfaces rendered natively in the Antigravity-style shell.
class StudioShellViewModel extends ChangeNotifier {
  StudioShellViewModel({
    required StudioMcpRepository mcpRepository,
  }) : _mcp = mcpRepository {
    _loadSignedOutWelcomeSurface();
  }

  final StudioMcpRepository _mcp;
  final A2uiSurfaceStore _a2uiStore = A2uiSurfaceStore();

  McpConnectionConfig _mcpConfig = const McpConnectionConfig(
    endpointUrl: 'https://studio-api.ai-kit.net/mcp/v2',
  );
  McpConnectionConfig get mcpConfig => _mcpConfig;

  bool get mcpConnected => _mcp.isConnected;
  bool get supportsBrowserLogin => _mcp.supportsBrowserLogin;
  int get cachedUiSurfaceCount => _mcp.cachedUiSurfaceCount;

  bool _mcpLoading = false;
  bool get mcpLoading => _mcpLoading;

  bool _oauthInProgress = false;
  bool get oauthInProgress => _oauthInProgress;

  bool _showConnectionBar = false;
  bool get showConnectionBar => _showConnectionBar;

  String? _error;
  String? get error => _error;

  String _statusLine = 'Ready';
  String get statusLine => _statusLine;

  String _activeView = 'workspace';
  String get activeView => _activeView;

  String? _activeSurfaceId;
  String? get activeSurfaceId => _activeSurfaceId;

  McpUiRenderResult? _lastRenderResult;
  McpUiRenderResult? get lastRenderResult => _lastRenderResult;

  StudioUiPreferences _uiPreferences = const StudioUiPreferences();
  StudioUiPreferences get uiPreferences => _uiPreferences;

  A2uiSurfaceState? get activeSurface {
    if (_activeSurfaceId != null &&
        _a2uiStore.surfaces.containsKey(_activeSurfaceId)) {
      return _a2uiStore.surfaces[_activeSurfaceId];
    }
    if (_a2uiStore.surfaces.isEmpty) return null;
    return _a2uiStore.surfaces.values.last;
  }

  Map<String, A2uiSurfaceState> get a2uiSurfaces => _a2uiStore.surfaces;

  String get cacheStatusBadge {
    final r = _lastRenderResult;
    if (r == null) return 'Local';
    if (r.clientCacheHit) return 'RAM cache · 0ms';
    if (r.serverCacheHit) return 'KV cache hit';
    return 'Live MCP';
  }

  void toggleConnectionBar() {
    _showConnectionBar = !_showConnectionBar;
    notifyListeners();
  }

  void toggleDarkMode() {
    _uiPreferences = _uiPreferences.copyWith(darkMode: !_uiPreferences.darkMode);
    notifyListeners();
  }

  void updateMcpEndpoint(String endpointUrl) {
    final trimmed = endpointUrl.trim();
    if (trimmed.isEmpty) return;
    _mcpConfig = _mcpConfig.copyWith(endpointUrl: trimmed);
    notifyListeners();
  }

  void clearCache() {
    _mcp.clearUiRenderCache();
    _statusLine = 'Cleared client UI cache';
    notifyListeners();
  }

  /// Restores a previously saved OAuth PKCE session silently and renders the
  /// server-driven A2UI workspace via `studio_render_ui`.
  Future<void> restoreSavedMcpSession() async {
    if (_mcpLoading) return;
    _mcpLoading = true;
    _error = null;
    _statusLine = 'Restoring Studio MCP session...';
    notifyListeners();

    try {
      final restored = await _mcp.restoreSavedSession(_mcpConfig);
      if (restored != null) {
        _mcpConfig = restored.config;
        _statusLine = 'Connected to Studio MCP v2';
        await loadServerView('workspace');
      } else {
        _statusLine = 'Sign in with Browser (1-click OAuth)';
        _loadSignedOutWelcomeSurface();
      }
    } catch (e) {
      _error = 'Session restore failed: $e';
      _loadSignedOutWelcomeSurface();
    } finally {
      _mcpLoading = false;
      notifyListeners();
    }
  }

  /// 1-click OAuth 2.1 PKCE browser sign-in (Non-Friction First).
  Future<void> signInWithBrowser() async {
    if (_oauthInProgress) return;
    _oauthInProgress = true;
    _mcpLoading = true;
    _error = null;
    _statusLine = 'Waiting for 1-click browser approval...';
    notifyListeners();

    try {
      final result = await _mcp.signInWithBrowser(_mcpConfig);
      _mcpConfig = result.config;
      _showConnectionBar = false;
      _statusLine = 'Signed in to Studio MCP v2';
      await loadServerView('workspace');
    } catch (e) {
      _error = e.toString();
      _statusLine = 'Sign-in failed';
    } finally {
      _oauthInProgress = false;
      _mcpLoading = false;
      notifyListeners();
    }
  }

  Future<void> cancelBrowserSignIn() async {
    await _mcp.cancelBrowserSignIn();
    _oauthInProgress = false;
    _mcpLoading = false;
    _statusLine = 'Sign-in cancelled';
    notifyListeners();
  }

  Future<void> signOutMcp() async {
    await _mcp.signOut();
    _mcpConfig = _mcpConfig.copyWith(bearerToken: '');
    _lastRenderResult = null;
    _error = null;
    _statusLine = 'Signed out';
    _loadSignedOutWelcomeSurface();
    notifyListeners();
  }

  /// Fetches live Studio data over MCP v2 and renders it through server-side
  /// `studio_render_ui` (validated + KV-cached + client RAM-cached).
  Future<void> loadServerView(
    String view, {
    bool bypassCache = false,
  }) async {
    if (!mcpConnected) {
      _loadSignedOutWelcomeSurface();
      notifyListeners();
      return;
    }

    _activeView = view;
    _mcpLoading = true;
    _error = null;
    _statusLine = 'Loading $view via MCP studio_render_ui...';
    notifyListeners();

    try {
      late final List<Map<String, dynamic>> spec;
      late final String title;
      late final String surfaceId;

      switch (view) {
        case 'work_items':
          final items = await _fetchList('get_work_items', const <String, dynamic>{
            'query': <String, dynamic>{'limit': 12},
          });
          title = 'Work Items';
          surfaceId = 'studio-work-items';
          spec = StudioA2uiSurfaceBuilder.listCard(
            surfaceId,
            heading: 'Work Items (${items.length})',
            rows: items
                .map(
                  (item) =>
                      '• [${item['state'] ?? item['status'] ?? 'open'}] ${item['title'] ?? item['id'] ?? 'Untitled'}',
                )
                .toList(growable: false),
          );
          break;
        case 'projects':
          final projects = await _fetchList('get_projects', const <String, dynamic>{
            'query': <String, dynamic>{'limit': 12},
          });
          title = 'Projects';
          surfaceId = 'studio-projects';
          spec = StudioA2uiSurfaceBuilder.listCard(
            surfaceId,
            heading: 'Projects (${projects.length})',
            rows: projects
                .map(
                  (p) => '• ${p['title'] ?? p['name'] ?? p['publicId'] ?? 'Project'}',
                )
                .toList(growable: false),
          );
          break;
        case 'tools':
          final tools = await _mcp.searchOperations(
            config: _mcpConfig,
            includeSchema: false,
            limit: 12,
          );
          title = 'MCP v2 Operations';
          surfaceId = 'studio-mcp-tools';
          spec = StudioA2uiSurfaceBuilder.toolsCard(surfaceId, tools);
          break;
        default:
          final items = await _fetchList('get_work_items', const <String, dynamic>{
            'query': <String, dynamic>{'limit': 6},
          });
          final orgs =
              await _fetchList('get_organizations', const <String, dynamic>{});
          title = 'AI Kit Studio';
          surfaceId = 'studio-workspace';
          spec = StudioA2uiSurfaceBuilder.workspace(
            surfaceId,
            orgs: orgs,
            workItems: items,
          );
          break;
      }

      final rendered = await _mcp.renderUi(
        config: _mcpConfig,
        protocol: mcpUiA2uiProtocol,
        mode: 'surface',
        title: title,
        surfaceId: surfaceId,
        spec: spec,
        bypassCache: bypassCache,
      );
      _applyRenderedA2ui(rendered);
      _statusLine = '$title · $cacheStatusBadge';
    } catch (e) {
      _error = e.toString();
      _statusLine = 'MCP error';
    } finally {
      _mcpLoading = false;
      notifyListeners();
    }
  }

  /// Replays a cached A2UI surface directly by its server/client [cacheKey].
  Future<void> replayCachedSurface(String cacheKey) async {
    if (!mcpConnected) return;
    _mcpLoading = true;
    _error = null;
    notifyListeners();
    try {
      final rendered = await _mcp.replayCachedUi(
        config: _mcpConfig,
        cacheKey: cacheKey,
      );
      _applyRenderedA2ui(rendered);
      final shortKey = rendered.cacheKey.length >= 8
          ? rendered.cacheKey.substring(0, 8)
          : rendered.cacheKey;
      _statusLine = 'Replayed $shortKey · $cacheStatusBadge';
    } catch (e) {
      _error = e.toString();
    } finally {
      _mcpLoading = false;
      notifyListeners();
    }
  }

  /// Handles commands entered in the compact bottom Antigravity command bar.
  Future<void> runCommand(String rawInput) async {
    final input = rawInput.trim();
    if (input.isEmpty) return;

    if (!mcpConnected) {
      await signInWithBrowser();
      return;
    }

    if (input == '/workspace' || input == '/home') {
      await loadServerView('workspace');
      return;
    }
    if (input == '/work-items' || input == '/items') {
      await loadServerView('work_items');
      return;
    }
    if (input == '/projects') {
      await loadServerView('projects');
      return;
    }
    if (input == '/tools') {
      await loadServerView('tools');
      return;
    }
    if (input.startsWith('/replay ')) {
      await replayCachedSurface(input.substring(8).trim());
      return;
    }
    if (input.startsWith('/exec ')) {
      await _runInlineExec(input.substring(6).trim());
      return;
    }

    _mcpLoading = true;
    _error = null;
    _statusLine = 'Searching MCP for "$input"...';
    notifyListeners();
    try {
      final matches = await _mcp.searchOperations(
        config: _mcpConfig,
        query: input,
        includeSchema: false,
        limit: 10,
      );
      final rendered = await _mcp.renderUi(
        config: _mcpConfig,
        protocol: mcpUiA2uiProtocol,
        title: 'Search: $input',
        surfaceId: 'studio-search-results',
        spec: StudioA2uiSurfaceBuilder.toolsCard(
          'studio-search-results',
          matches,
          heading: 'MCP matches for "$input"',
        ),
      );
      _applyRenderedA2ui(rendered);
      _statusLine = 'Found ${matches.length} MCP ops · $cacheStatusBadge';
    } catch (e) {
      _error = e.toString();
    } finally {
      _mcpLoading = false;
      notifyListeners();
    }
  }

  /// Handles interactive A2UI `userAction` events emitted by [A2uiSurfaceRenderer].
  Future<void> handleA2uiAction(A2uiUserAction action) async {
    final ctx = action.context;
    switch (action.name) {
      case 'sign_in_mcp':
        await signInWithBrowser();
        return;
      case 'sign_out_mcp':
        await signOutMcp();
        return;
      case 'load_view':
        final view = (ctx['view'] ?? 'workspace').toString();
        final bypass = ctx['bypassCache'] == true;
        await loadServerView(view, bypassCache: bypass);
        return;
      case 'refresh_workspace':
        await loadServerView(_activeView, bypassCache: true);
        return;
      case 'replay_cache':
        final key =
            (ctx['cacheKey'] ?? _lastRenderResult?.cacheKey ?? '').toString();
        if (key.isNotEmpty) await replayCachedSurface(key);
        return;
      case 'apply_ui_theme':
        _uiPreferences = _uiPreferences.copyWith(
          accentName: ctx['accentName']?.toString(),
          density: ctx['density']?.toString(),
          darkMode: ctx['darkMode'] is bool ? ctx['darkMode'] as bool : null,
        );
        notifyListeners();
        return;
      case 'execute_mcp':
        final tool = (ctx['tool'] ?? '').toString().trim();
        final rawArgs = ctx['arguments'];
        final args = rawArgs is Map
            ? Map<String, dynamic>.from(rawArgs)
            : const <String, dynamic>{};
        if (tool.isNotEmpty) {
          await _executeMcpAndRender(tool, args);
        }
        return;
      default:
        _statusLine = 'Action: ${action.name}';
        notifyListeners();
    }
  }

  void updateA2uiDataValue(String surfaceId, String path, Object? value) {
    _a2uiStore.updateLocalValue(surfaceId, path, value);
    notifyListeners();
  }

  Future<void> _runInlineExec(String rest) async {
    final space = rest.indexOf(' ');
    final toolName = space == -1 ? rest : rest.substring(0, space).trim();
    Map<String, dynamic> args = const <String, dynamic>{};
    if (space != -1) {
      try {
        final decoded = jsonDecode(rest.substring(space + 1).trim());
        if (decoded is Map) args = Map<String, dynamic>.from(decoded);
      } catch (e) {
        _error = 'Invalid JSON args: $e';
        notifyListeners();
        return;
      }
    }
    await _executeMcpAndRender(toolName, args);
  }

  Future<void> _executeMcpAndRender(
    String toolName,
    Map<String, dynamic> args,
  ) async {
    _mcpLoading = true;
    _error = null;
    _statusLine = 'Running $toolName...';
    notifyListeners();
    try {
      final result = await _mcp.executeOperation(
        config: _mcpConfig,
        toolName: toolName,
        arguments: args,
      );
      final uiResource = result.firstUiResource;
      if (uiResource != null && uiResource.isA2ui) {
        _ingestA2uiJsonl(uiResource.text);
        _statusLine = 'Rendered A2UI from $toolName';
      } else {
        final preview = result.rawText.length > 900
            ? '${result.rawText.substring(0, 900)}...'
            : result.rawText;
        final rendered = await _mcp.renderUi(
          config: _mcpConfig,
          protocol: mcpUiA2uiProtocol,
          title: toolName,
          surfaceId: 'studio-exec-result',
          spec: StudioA2uiSurfaceBuilder.execResult(
            toolName,
            preview,
            isError: result.isError,
          ),
        );
        _applyRenderedA2ui(rendered);
        _statusLine = '$toolName · $cacheStatusBadge';
      }
    } catch (e) {
      _error = e.toString();
    } finally {
      _mcpLoading = false;
      notifyListeners();
    }
  }

  Future<List<Map<String, dynamic>>> _fetchList(
    String toolName,
    Map<String, dynamic> args,
  ) async {
    try {
      final res = await _mcp.executeOperation(
        config: _mcpConfig,
        toolName: toolName,
        arguments: args,
      );
      if (res.isError) return const <Map<String, dynamic>>[];
      final parsed = res.parsedJson;
      if (parsed is List) {
        return parsed.whereType<Map>().map(Map<String, dynamic>.from).toList();
      }
      if (parsed is Map) {
        for (final key in const <String>[
          'workItems',
          'projects',
          'organizations',
          'items',
          'data',
        ]) {
          final v = parsed[key];
          if (v is List) {
            return v.whereType<Map>().map(Map<String, dynamic>.from).toList();
          }
        }
      }
    } catch (_) {
      // Fall back to empty list so the A2UI workspace still renders cleanly.
    }
    return const <Map<String, dynamic>>[];
  }

  void _applyRenderedA2ui(McpUiRenderResult rendered) {
    _lastRenderResult = rendered;
    _ingestA2uiJsonl(rendered.payload, fallbackSurfaceId: rendered.surfaceId);
  }

  void _ingestA2uiJsonl(String jsonl, {String? fallbackSurfaceId}) {
    String? latestId = fallbackSurfaceId;
    for (final line in const LineSplitter().convert(jsonl)) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        final msg = Map<String, dynamic>.from(decoded);
        _a2uiStore.applyMessage(msg);
        final su = msg['surfaceUpdate'];
        final br = msg['beginRendering'];
        if (su is Map && su['surfaceId'] != null) {
          latestId = su['surfaceId'].toString();
        } else if (br is Map && br['surfaceId'] != null) {
          latestId = br['surfaceId'].toString();
        }
      }
    }
    if (latestId != null) _activeSurfaceId = latestId;
  }

  void _loadSignedOutWelcomeSurface() {
    const surfaceId = 'studio-welcome';
    for (final msg in StudioA2uiSurfaceBuilder.signedOutWelcome(surfaceId)) {
      _a2uiStore.applyMessage(msg);
    }
    _activeSurfaceId = surfaceId;
  }
}

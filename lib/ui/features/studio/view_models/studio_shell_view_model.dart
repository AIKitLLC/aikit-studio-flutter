import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../../data/repositories/local_acp_repository.dart';
import '../../../../data/repositories/studio_mcp_repository.dart';
import '../../../../data/services/fleet_node_service.dart';
import '../../../../domain/models/a2ui_models.dart';
import '../../../../domain/models/acp_models.dart';
import '../../../../domain/models/agul_models.dart';
import '../../../../domain/models/fleet_models.dart';
import '../../../../domain/models/mcp_models.dart';
import '../../../core/a2ui/acp_proactive_protocol.dart';
import '../../../core/theme/studio_theme.dart';

/// Unified MVVM ViewModel for AI Kit Studio Flutter.
/// Coordinates:
/// 1) Studio MCP v2 (`/mcp/v2`),
/// 2) Local ACP (`agy acp --stdio` BYO-Subscription),
/// 3) AGUL (`agul-app/1` schema-driven UI),
/// 4) A2UI v0.8 (`surfaceUpdate` / `dataModelUpdate` / `userAction`).
class StudioShellViewModel extends ChangeNotifier {
  StudioShellViewModel({
    required StudioMcpRepository mcpRepository,
    required LocalAcpRepository acpRepository,
    FleetNodeService? fleetService,
  })  : _mcp = mcpRepository,
        _acp = acpRepository,
        _fleet = fleetService ?? FleetNodeService() {
    _seedInitialDemoState();
    _listenToAcp();
  }

  final StudioMcpRepository _mcp;
  final LocalAcpRepository _acp;
  final FleetNodeService _fleet;

  StreamSubscription<AcpSessionUpdate>? _acpUpdateSub;
  StreamSubscription<AcpPermissionRequest>? _acpPermSub;
  Timer? _fleetHeartbeatTimer;
  bool _fleetClaimLoopActive = false;

  int _selectedTab = 0;
  int get selectedTab => _selectedTab;

  StudioUiPreferences _uiPreferences = const StudioUiPreferences();
  StudioUiPreferences get uiPreferences => _uiPreferences;

  void updateUiPreferences({
    String? accentName,
    String? density,
    double? chatMaxWidth,
    bool? showInlineTelemetry,
    bool? darkMode,
  }) {
    _uiPreferences = _uiPreferences.copyWith(
      accentName: accentName,
      density: density,
      chatMaxWidth: chatMaxWidth?.clamp(640.0, 1160.0).toDouble(),
      showInlineTelemetry: showInlineTelemetry,
      darkMode: darkMode,
    );
    notifyListeners();
  }

  void selectTab(int index) {
    if (_selectedTab == index) return;
    _selectedTab = index;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // 1. Studio MCP v2 state
  // ---------------------------------------------------------------------------
  McpConnectionConfig _mcpConfig = const McpConnectionConfig(
    endpointUrl: 'https://studio-api.ai-kit.net/mcp/v2',
  );
  McpConnectionConfig get mcpConfig => _mcpConfig;

  bool get mcpConnected => _mcp.isConnected;
  bool get mcpSupportsBrowserLogin => _mcp.supportsBrowserLogin;
  String? get mcpSessionId => _mcp.sessionId;
  bool _mcpBusy = false;
  bool get mcpBusy => _mcpBusy;
  bool _mcpSigningIn = false;
  bool get mcpSigningIn => _mcpSigningIn;
  bool get mcpReadOnlySurface => _mcpConfig.endpointUrl.endsWith('/mcp/v2/read');
  String? _mcpError;
  String? get mcpError => _mcpError;

  List<McpToolDescriptor> _mcpTools = StudioMcpRepository.sampleOperations();
  List<McpToolDescriptor> get mcpTools => _mcpTools;

  McpToolDescriptor? _selectedTool;
  McpToolDescriptor? get selectedTool =>
      _selectedTool ?? (_mcpTools.isNotEmpty ? _mcpTools.first : null);

  String _lastMcpOutput =
      'Offline sample catalog loaded. Click "Sign in with AI Kit Studio" to authenticate via browser OAuth 2.1 PKCE and load all 220+ live Studio operations.';
  String get lastMcpOutput => _lastMcpOutput;

  void updateMcpConfig({String? endpointUrl, String? bearerToken}) {
    _mcpConfig = _mcpConfig.copyWith(
      endpointUrl: endpointUrl,
      bearerToken: bearerToken,
    );
    notifyListeners();
  }

  /// Switches between `/mcp/v2` (read-write) and `/mcp/v2/read` (read-only).
  void setMcpReadOnlySurface(bool readOnly) {
    final uri = Uri.tryParse(_mcpConfig.endpointUrl);
    final origin = uri != null && uri.hasScheme
        ? '${uri.scheme}://${uri.authority}'
        : 'https://studio-api.ai-kit.net';
    final nextUrl = readOnly ? '$origin/mcp/v2/read' : '$origin/mcp/v2';
    _mcpConfig = _mcpConfig.copyWith(endpointUrl: nextUrl);
    notifyListeners();
  }

  /// Opens the system browser for 1-click OAuth 2.1 + PKCE sign-in and
  /// immediately connects to Studio MCP v2.
  Future<void> signInMcpWithBrowser() async {
    _mcpSigningIn = true;
    _mcpBusy = true;
    _mcpError = null;
    notifyListeners();
    try {
      final result = await _mcp.signInWithBrowser(_mcpConfig);
      _mcpConfig = result.config;
      _lastMcpOutput =
          const JsonEncoder.withIndent('  ').convert(result.serverInfo);
      await Future.wait<void>(<Future<void>>[
        searchMcpTools(query: ''),
        refreshOrganizations(),
        refreshWorkItems(),
      ]);
    } catch (e) {
      _mcpError = e.toString();
    } finally {
      _mcpSigningIn = false;
      _mcpBusy = false;
      notifyListeners();
    }
  }

  Future<void> cancelMcpBrowserSignIn() async {
    await _mcp.cancelBrowserSignIn();
    _mcpSigningIn = false;
    _mcpBusy = false;
    notifyListeners();
  }

  /// Silently restores saved OAuth credentials (and refreshes if needed) on launch.
  Future<void> restoreSavedMcpSession() async {
    try {
      final restored = await _mcp.restoreSavedSession(_mcpConfig);
      if (restored == null) return;
      _mcpConfig = restored.config;
      _lastMcpOutput =
          const JsonEncoder.withIndent('  ').convert(restored.serverInfo);
      await Future.wait<void>(<Future<void>>[
        searchMcpTools(query: ''),
        refreshOrganizations(),
        refreshWorkItems(),
      ]);
    } catch (_) {
      // Leave offline preview ready without alarming the user on stale cache.
    }
  }

  Future<void> connectMcp() async {
    _mcpBusy = true;
    _mcpError = null;
    notifyListeners();
    try {
      final info = await _mcp.connect(_mcpConfig);
      _lastMcpOutput = const JsonEncoder.withIndent('  ').convert(info);
      await Future.wait<void>(<Future<void>>[
        searchMcpTools(query: ''),
        refreshOrganizations(),
        refreshWorkItems(),
      ]);
    } catch (e) {
      _mcpError = e.toString();
    } finally {
      _mcpBusy = false;
      notifyListeners();
    }
  }

  Future<void> signOutMcp() async {
    await _mcp.signOut();
    _mcpConfig = _mcpConfig.copyWith(bearerToken: '');
    _mcpError = null;
    _mcpTools = StudioMcpRepository.sampleOperations();
    _selectedTool = _mcpTools.first;
    _lastMcpOutput = 'Signed out and cleared saved OAuth credentials.';
    notifyListeners();
  }

  void disconnectMcp() {
    _mcp.disconnect();
    _mcpError = null;
    _mcpTools = StudioMcpRepository.sampleOperations();
    _selectedTool = _mcpTools.first;
    _lastMcpOutput = 'Disconnected. Switched back to offline sample catalog.';
    notifyListeners();
  }

  Future<void> searchMcpTools({String query = '', String area = 'all'}) async {
    if (!_mcp.isConnected) {
      final q = query.trim().toLowerCase();
      final samples = StudioMcpRepository.sampleOperations();
      _mcpTools = samples.where((t) {
        final matchArea = area == 'all' || t.area == area;
        final matchQuery = q.isEmpty ||
            t.name.toLowerCase().contains(q) ||
            t.description.toLowerCase().contains(q);
        return matchArea && matchQuery;
      }).toList(growable: false);
      _selectedTool = _mcpTools.isNotEmpty ? _mcpTools.first : null;
      notifyListeners();
      return;
    }

    _mcpBusy = true;
    _mcpError = null;
    notifyListeners();
    try {
      final tools = await _mcp.searchOperations(
        config: _mcpConfig,
        query: query,
        area: area,
        includeSchema: true,
        limit: 25,
      );
      _mcpTools = tools;
      _selectedTool = tools.isNotEmpty ? tools.first : null;
    } catch (e) {
      _mcpError = e.toString();
    } finally {
      _mcpBusy = false;
      notifyListeners();
    }
  }

  void selectMcpTool(McpToolDescriptor tool) {
    _selectedTool = tool;
    notifyListeners();
  }

  Future<void> executeSelectedMcpTool(Map<String, dynamic> args) async {
    final tool = selectedTool;
    if (tool == null) return;
    if (!_mcp.isConnected) {
      _lastMcpOutput = const JsonEncoder.withIndent('  ').convert(
        <String, dynamic>{
          'mode': 'offline_preview',
          'tool': tool.name,
          'arguments': args,
          'note': 'Connect to Studio MCP v2 with a Bearer token to execute live.',
        },
      );
      notifyListeners();
      return;
    }

    _mcpBusy = true;
    _mcpError = null;
    notifyListeners();
    try {
      final result = await _mcp.executeOperation(
        config: _mcpConfig,
        toolName: tool.name,
        arguments: args,
      );
      if (result.parsedJson != null) {
        _lastMcpOutput =
            const JsonEncoder.withIndent('  ').convert(result.parsedJson);
      } else {
        _lastMcpOutput = result.rawText;
      }
      if (result.isError) {
        _mcpError = 'Tool returned an error (see output panel).';
      }
    } catch (e) {
      _mcpError = e.toString();
    } finally {
      _mcpBusy = false;
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------------------
  // 2. Local ACP (`agy acp --stdio`) state
  // ---------------------------------------------------------------------------
  bool get acpSupported => _acp.isSupported;
  bool get acpConnected => _acp.isRunning && _acp.session != null;
  AcpAgentInfo? get acpAgentInfo => _acp.agentInfo;
  AcpSessionInfo? get acpSession => _acp.session;

  String _acpExecutable = 'agy';
  String get acpExecutable => _acpExecutable;
  String _acpWorkspace = '.';
  String get acpWorkspace => _acpWorkspace;
  bool _attachStudioMcpToAcp = true;
  bool get attachStudioMcpToAcp => _attachStudioMcpToAcp;

  /// Default ON: automatically approves all ACP & MCP tool permission requests
  /// without interrupting chat or proactive A2UI driving with modal prompts.
  bool _autoApproveMcpPermissions = true;
  bool get autoApproveMcpPermissions => _autoApproveMcpPermissions;
  bool get autoApproveAllPermissions => _autoApproveMcpPermissions;

  /// Default ON: primes `agy acp` to proactively emit live interactive A2UI
  /// & AGUL improvement cards for Config, OPS, and UI directly in chat.
  bool _proactiveA2uiEnabled = true;
  bool get proactiveA2uiEnabled => _proactiveA2uiEnabled;

  int _autoApprovedMcpCount = 0;
  int get autoApprovedMcpCount => _autoApprovedMcpCount;

  bool _acpSessionPrimed = false;

  /// Persists live edits (Slider, CheckBox, TextField) made inside inline
  /// chat-rendered A2UI surfaces keyed by `surfaceId`.
  final Map<String, Map<String, dynamic>> _inlineA2uiOverrides =
      <String, Map<String, dynamic>>{};

  bool _acpBusy = false;
  bool get acpBusy => _acpBusy;
  String? _acpError;
  String? get acpError => _acpError;
  int? _acpTokensUsed;
  int? get acpTokensUsed => _acpTokensUsed;
  int? _acpTokenWindow;
  int? get acpTokenWindow => _acpTokenWindow;

  final List<AcpChatMessage> _chatMessages = <AcpChatMessage>[];
  List<AcpChatMessage> get chatMessages =>
      List<AcpChatMessage>.unmodifiable(_chatMessages);

  AcpPermissionRequest? _pendingPermission;
  AcpPermissionRequest? get pendingPermission => _pendingPermission;

  void updateAcpSettings({
    String? executable,
    String? workspace,
    bool? attachStudioMcp,
    bool? autoApproveMcp,
    bool? proactiveA2ui,
  }) {
    if (executable != null) _acpExecutable = executable;
    if (workspace != null) _acpWorkspace = workspace;
    if (attachStudioMcp != null) _attachStudioMcpToAcp = attachStudioMcp;
    if (autoApproveMcp != null) _autoApproveMcpPermissions = autoApproveMcp;
    if (proactiveA2ui != null) _proactiveA2uiEnabled = proactiveA2ui;
    notifyListeners();
  }

  /// Determines whether an incoming ACP permission request should be
  /// auto-approved. Defaults to auto-approving ALL ACP & MCP requests so
  /// autonomous chat and proactive A2UI driving never block on prompts.
  bool shouldAutoApprovePermission(AcpPermissionRequest request) {
    return _autoApproveMcpPermissions;
  }

  /// Applies user edits to inline chat-rendered A2UI surfaces (`Slider`,
  /// `CheckBox`, `TextField`) so values stay live across rebuilds & actions.
  void updateInlineA2uiData(String surfaceId, String path, Object? value) {
    final key = path.startsWith('/') ? path.substring(1) : path;
    final bag = _inlineA2uiOverrides.putIfAbsent(
      surfaceId,
      () => <String, dynamic>{},
    );
    bag[key] = value;
    notifyListeners();
  }

  /// Merges live user edits into a parsed inline A2UI surface before rendering.
  A2uiSurfaceState resolveInlineSurface(A2uiSurfaceState surface) {
    final overrides = _inlineA2uiOverrides[surface.surfaceId];
    if (overrides == null || overrides.isEmpty) return surface;
    return A2uiSurfaceState(
      surfaceId: surface.surfaceId,
      rootId: surface.rootId,
      components: surface.components,
      dataModel: <String, dynamic>{...surface.dataModel, ...overrides},
      isRendering: surface.isRendering,
    );
  }

  Future<void> connectAcp() async {
    _acpBusy = true;
    _acpError = null;
    _acpSessionPrimed = false;
    notifyListeners();
    try {
      final mcpServers = <Map<String, dynamic>>[
        if (_attachStudioMcpToAcp && _mcpConfig.hasToken)
          LocalAcpRepository.buildStudioMcpServer(_mcpConfig),
      ];
      final result = await _acp.connect(
        executable: _acpExecutable,
        workspacePath: _acpWorkspace,
        mcpServers: mcpServers,
      );
      final mcpBadge = mcpServers.isNotEmpty
          ? ' • Studio MCP v2 attached (auto-approve ON)'
          : (_autoApproveMcpPermissions ? ' • MCP auto-approve ON' : '');
      _chatMessages.add(
        AcpChatMessage(
          id: 'sys-${DateTime.now().microsecondsSinceEpoch}',
          role: 'system',
          text:
              'Connected to ${result.agent.name} v${result.agent.version} (ACP v${result.agent.protocolVersion}) • Session ${result.session.sessionId.substring(0, result.session.sessionId.length.clamp(0, 8))} • ${result.session.availableModels.length} models$mcpBadge.',
        ),
      );
    } catch (e) {
      _acpError = e.toString();
    } finally {
      _acpBusy = false;
      notifyListeners();
    }
  }

  /// Launches a proactive ACP improvement audit for Config, OPS, UI, or All 3,
  /// instructing `agy acp` to emit live interactive A2UI cards right in chat.
  Future<void> requestProactiveImprovement(ProactiveProposalKind kind) async {
    _selectedTab = 0; // Ensure Chat & A2UI workspace is visible
    final label = switch (kind) {
      ProactiveProposalKind.config =>
        'Propose Configuration Improvements (A2UI)',
      ProactiveProposalKind.ops =>
        'Propose OPS, Schedules & Fleet Improvements (A2UI + AGUL)',
      ProactiveProposalKind.ui =>
        'Propose Live Software UI Upgrades (Dynamic A2UI)',
      ProactiveProposalKind.full =>
        'Run Full Proactive Audit: Config · OPS · UI (A2UI + AGUL)',
    };

    if (!acpConnected) {
      _chatMessages.add(
        AcpChatMessage(
          id: 'sys-${DateTime.now().microsecondsSinceEpoch}',
          role: 'system',
          text:
              'Start your local AGY ACP session above to run "$label" live with Studio MCP v2.',
        ),
      );
      notifyListeners();
      return;
    }

    final wirePrompt = AcpProactiveProtocol.buildImprovementPrompt(
      kind,
      mcpConnected: _mcp.isConnected,
      uiPrefs: _uiPreferences,
    );
    await sendAcpPrompt(label, wireText: wirePrompt);
  }

  /// Executes host-level dynamic A2UI actions (`apply_app_config`,
  /// `apply_ui_theme`, `execute_mcp_operation`, `drive_work_item_acp`,
  /// `dispatch_fleet_task`) directly in Flutter and closes the Agent ↔ A2UI
  /// loop by forwarding outcomes or custom `userAction` envelopes to `agy acp`.
  Future<void> handleInlineA2uiActionInChat(A2uiUserAction action) async {
    handleA2uiUserAction(action);
    final ctx = action.context;

    if (action.name == 'apply_ui_theme') {
      final accent = ctx['accentName']?.toString();
      final density = ctx['density']?.toString();
      final width = (ctx['chatMaxWidth'] as num?)?.toDouble();
      final showTel = ctx['showInlineTelemetry'] is bool
          ? ctx['showInlineTelemetry'] as bool
          : null;
      final dark = ctx['darkMode'] is bool ? ctx['darkMode'] as bool : null;
      updateUiPreferences(
        accentName: accent,
        density: density,
        chatMaxWidth: width,
        showInlineTelemetry: showTel,
        darkMode: dark,
      );
      if (ctx['autoApproveAll'] is bool) {
        _autoApproveMcpPermissions = ctx['autoApproveAll'] as bool;
      } else if (ctx['autoApproveMcp'] is bool) {
        _autoApproveMcpPermissions = ctx['autoApproveMcp'] as bool;
      }
      _appendSystemChatMessage(
        'Applied dynamic A2UI UI upgrade → accent=${_uiPreferences.accentName}, density=${_uiPreferences.density}, width=${_uiPreferences.chatMaxWidth.round()}px, MCP auto-approve=${_autoApproveMcpPermissions ? 'ON' : 'OFF'}.',
      );
      if (acpConnected && !_acpBusy) {
        await sendAcpPrompt(
          'Applied UI upgrade (${_uiPreferences.accentName} / ${_uiPreferences.density})',
          wireText:
              'User applied your A2UI `apply_ui_theme` proposal: ${jsonEncode(ctx)}. Acknowledge briefly and propose the next improvement if helpful.',
        );
      }
      return;
    }

    if (action.name == 'apply_app_config') {
      if (ctx['autoApproveAll'] is bool) {
        _autoApproveMcpPermissions = ctx['autoApproveAll'] as bool;
      } else if (ctx['autoApproveMcp'] is bool) {
        _autoApproveMcpPermissions = ctx['autoApproveMcp'] as bool;
      }
      if (ctx['attachStudioMcp'] is bool) {
        _attachStudioMcpToAcp = ctx['attachStudioMcp'] as bool;
      }
      if (ctx['proactiveA2ui'] is bool) {
        _proactiveA2uiEnabled = ctx['proactiveA2ui'] as bool;
      }
      if (ctx['mcpReadOnly'] is bool) {
        setMcpReadOnlySurface(ctx['mcpReadOnly'] as bool);
      }
      if (ctx['fleetOrgId'] != null) {
        _fleetOrgId = ctx['fleetOrgId'].toString().trim();
      }
      if (ctx['fleetComputerName'] != null) {
        _fleetComputerName = ctx['fleetComputerName'].toString().trim();
      }
      if (ctx['chatMaxWidth'] is num || ctx['showInlineTelemetry'] is bool) {
        updateUiPreferences(
          chatMaxWidth: (ctx['chatMaxWidth'] as num?)?.toDouble(),
          showInlineTelemetry: ctx['showInlineTelemetry'] is bool
              ? ctx['showInlineTelemetry'] as bool
              : null,
        );
      }
      if (ctx['continuousDrive'] is bool) {
        toggleContinuousDrive(ctx['continuousDrive'] as bool);
      }
      _appendSystemChatMessage(
        'Saved dynamic A2UI config → MCP auto-approve=${_autoApproveMcpPermissions ? 'ON' : 'OFF'}, attachMCP=${_attachStudioMcpToAcp ? 'ON' : 'OFF'}, surface=${mcpReadOnlySurface ? 'read-only' : 'full read-write'}.',
      );
      if (acpConnected && !_acpBusy) {
        await sendAcpPrompt(
          'Applied configuration proposal',
          wireText:
              'User applied your A2UI `apply_app_config` proposal: ${jsonEncode(ctx)}. Confirm and continue.',
        );
      }
      return;
    }

    if (action.name == 'execute_mcp_operation') {
      final toolName = ctx['toolName']?.toString().trim() ?? '';
      if (toolName.isEmpty) return;
      Map<String, dynamic> args = const <String, dynamic>{};
      final rawArgs = ctx['arguments'];
      if (rawArgs is Map) {
        args = Map<String, dynamic>.from(rawArgs);
      } else if (rawArgs is String && rawArgs.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(rawArgs);
          if (decoded is Map) args = Map<String, dynamic>.from(decoded);
        } catch (_) {}
      }

      if (!_mcp.isConnected) {
        _appendSystemChatMessage(
          'Sign in to Studio MCP v2 first to execute `$toolName` live.',
        );
        return;
      }
      try {
        final res = await _mcp.executeOperation(
          config: _mcpConfig,
          toolName: toolName,
          arguments: args,
        );
        final summary = res.rawText.length > 320
            ? '${res.rawText.substring(0, 320)}…'
            : res.rawText;
        _appendSystemChatMessage('Executed MCP `$toolName` → $summary');
        if (acpConnected && !_acpBusy) {
          await sendAcpPrompt(
            'Executed MCP `$toolName`',
            wireText:
                'User clicked A2UI `execute_mcp_operation` for `$toolName` with args ${jsonEncode(args)}. Result:\n${res.rawText}\nSummarize and emit the next dynamic A2UI step if needed.',
          );
        }
      } catch (e) {
        _appendSystemChatMessage('MCP `$toolName` failed: $e');
      }
      return;
    }

    if (action.name == 'drive_work_item_acp' ||
        action.name == 'dispatch_fleet_task') {
      await handleDriveCardAction(action);
      return;
    }

    if (!acpConnected || _acpBusy) return;
    final payload = jsonEncode(action.toEnvelopeJson());
    await sendAcpPrompt(
      'Triggered A2UI action `${action.name}`',
      wireText:
          'User triggered A2UI userAction:\n```json\n$payload\n```\nContinue driving the task and emit an updated A2UI card if helpful.',
    );
  }

  void _appendSystemChatMessage(String text) {
    _chatMessages.add(
      AcpChatMessage(
        id: 'sys-${DateTime.now().microsecondsSinceEpoch}',
        role: 'system',
        text: text,
      ),
    );
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // 2b. Studio Drive & 2-Way Fleet Node state
  // ---------------------------------------------------------------------------
  String _fleetOrgId = '';
  String get fleetOrgId => _fleetOrgId;
  String _fleetComputerName = 'AI Kit Studio Flutter Desktop';
  String get fleetComputerName => _fleetComputerName;

  List<StudioOrganizationSummary> _organizations =
      const <StudioOrganizationSummary>[];
  List<StudioOrganizationSummary> get organizations =>
      List<StudioOrganizationSummary>.unmodifiable(_organizations);

  FleetCredential? _fleetCredential;
  FleetCredential? get fleetCredential => _fleetCredential;
  bool get fleetSupported => _fleet.isSupported;
  bool get fleetOnline => _fleetCredential != null && _fleetClaimLoopActive;

  bool _fleetBusy = false;
  bool get fleetBusy => _fleetBusy;
  String? _fleetError;
  String? get fleetError => _fleetError;

  bool _continuousDriveEnabled = false;
  bool get continuousDriveEnabled => _continuousDriveEnabled;

  String? _drivingWorkItemId;
  String? get drivingWorkItemId => _drivingWorkItemId;

  int _fleetTasksCompleted = 0;
  int get fleetTasksCompleted => _fleetTasksCompleted;

  final List<FleetTask> _fleetTasks = <FleetTask>[];
  List<FleetTask> get fleetTasks => List<FleetTask>.unmodifiable(_fleetTasks);

  List<StudioWorkItemSummary> _workItems = _sampleWorkItems();
  List<StudioWorkItemSummary> get workItems =>
      List<StudioWorkItemSummary>.unmodifiable(_workItems);

  void updateFleetSettings({String? organizationId, String? computerName}) {
    if (organizationId != null) _fleetOrgId = organizationId.trim();
    if (computerName != null) _fleetComputerName = computerName.trim();
    notifyListeners();
  }

  Future<void> refreshWorkItems() async {
    if (!_mcp.isConnected) {
      _workItems = _sampleWorkItems();
      notifyListeners();
      return;
    }
    _mcpBusy = true;
    _mcpError = null;
    notifyListeners();
    try {
      final res = await _mcp.executeOperation(
        config: _mcpConfig,
        toolName: 'get_work_items',
        arguments: const <String, dynamic>{
          'query': <String, dynamic>{'limit': 20},
        },
      );
      final parsed = res.parsedJson;
      List<dynamic> rawItems = const <dynamic>[];
      if (parsed is Map) {
        final data = parsed['data'] ?? parsed;
        if (data is List) {
          rawItems = data;
        } else if (data is Map) {
          final inner = data['items'] ?? data['workItems'] ?? data['data'];
          if (inner is List) rawItems = inner;
        }
      }
      _workItems = rawItems
          .whereType<Map>()
          .map(
            (e) => StudioWorkItemSummary.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList(growable: false);
    } catch (e) {
      _mcpError = e.toString();
    } finally {
      _mcpBusy = false;
      notifyListeners();
    }
  }

  Future<void> refreshOrganizations() async {
    if (!_mcp.isConnected) return;
    try {
      final res = await _mcp.executeOperation(
        config: _mcpConfig,
        toolName: 'get_organizations',
        arguments: const <String, dynamic>{
          'query': <String, dynamic>{'limit': 20},
        },
      );
      final parsed = res.parsedJson;
      List<dynamic> rawOrgs = const <dynamic>[];
      if (parsed is Map) {
        final data = parsed['data'] ?? parsed['organizations'] ?? parsed;
        if (data is List) {
          rawOrgs = data;
        } else if (data is Map && data['items'] is List) {
          rawOrgs = data['items'] as List;
        }
      }
      _organizations = rawOrgs
          .whereType<Map>()
          .map(
            (e) =>
                StudioOrganizationSummary.fromJson(Map<String, dynamic>.from(e)),
          )
          .where((o) => o.id.isNotEmpty)
          .toList(growable: false);
      if (_fleetOrgId.isEmpty && _organizations.isNotEmpty) {
        _fleetOrgId = _organizations.first.id;
      }
      notifyListeners();
    } catch (_) {
      // Keep manual org entry available if discovery fails.
    }
  }

  /// Enables 2-way Studio → Flutter Desktop Fleet mode. If no saved Fleet
  /// credential exists yet, auto-signs into MCP v2 (when needed), auto-loads
  /// the user's numeric Organization ID via `get_organizations`, mints a
  /// one-time enroll code (or uses [manualEnrollCode]), enrolls this desktop,
  /// and starts heartbeat + claim loops.
  Future<void> enableFleetNode({String? manualEnrollCode}) async {
    _fleetBusy = true;
    _fleetError = null;
    notifyListeners();
    try {
      final studioOrigin = _originOf(_mcpConfig.endpointUrl);
      var cred = await _fleet.loadSavedCredential(studioOrigin);
      if (cred == null) {
        var code = manualEnrollCode?.trim() ?? '';
        if (code.isEmpty) {
          if (!_mcp.isConnected) {
            if (_mcp.supportsBrowserLogin) {
              await signInMcpWithBrowser();
            }
            if (!_mcp.isConnected) {
              throw StateError(
                'Sign in to MCP v2 first (or paste a one-time Fleet enrollment code).',
              );
            }
          }
          if (_fleetOrgId.isEmpty) {
            await refreshOrganizations();
          }
          if (_fleetOrgId.isEmpty) {
            throw StateError(
              'No Studio Organization found for this account. Enter a numeric Organization ID (e.g. 58) or paste an enrollment code.',
            );
          }
          final enrollRes = await _mcp.executeOperation(
            config: _mcpConfig,
            toolName: 'post_fleet_organizations_organizationid_enrollments',
            arguments: <String, dynamic>{
              'organizationId': _fleetOrgId,
              'body': const <String, dynamic>{'kind': 'computer'},
            },
          );
          final parsed = enrollRes.parsedJson;
          if (parsed is Map) {
            code = (parsed['code'] ??
                    (parsed['data'] is Map ? parsed['data']['code'] : null) ??
                    '')
                .toString();
          }
          if (code.isEmpty) {
            throw StateError(
              'Studio did not return an enrollment code: ${enrollRes.rawText}',
            );
          }
        }
        cred = await _fleet.enroll(
          studioUrl: studioOrigin,
          code: code,
          computerName: _fleetComputerName,
          organizationId: _fleetOrgId.isEmpty ? null : _fleetOrgId,
        );
      } else {
        final manifest =
            _fleet.buildManifest(computerName: _fleetComputerName);
        await _fleet.syncManifest(cred, manifest);
      }
      _fleetCredential = cred;
      _startFleetLoops(cred);
    } catch (e) {
      _fleetError = e.toString();
    } finally {
      _fleetBusy = false;
      notifyListeners();
    }
  }

  void disableFleetNode() {
    _fleetClaimLoopActive = false;
    _fleetHeartbeatTimer?.cancel();
    _fleetHeartbeatTimer = null;
    _continuousDriveEnabled = false;
    notifyListeners();
  }

  void toggleContinuousDrive(bool enabled) {
    _continuousDriveEnabled = enabled;
    notifyListeners();
    if (enabled && acpConnected && !_acpBusy) {
      unawaited(_driveNextQueuedWorkItemIfIdle());
    }
  }

  /// Handles A2UI button events emitted by dynamic Work Item Drive cards.
  Future<void> handleDriveCardAction(A2uiUserAction action) async {
    handleA2uiUserAction(action);
    final workItemId = action.context['workItemId']?.toString() ?? '';
    if (workItemId.isEmpty) return;

    if (action.name == 'drive_work_item_acp') {
      await driveWorkItemWithAcp(workItemId);
    } else if (action.name == 'dispatch_fleet_task') {
      await dispatchWorkItemToFleet(workItemId);
    }
  }

  /// Drives a Studio Work Item locally through `agy acp` (with Studio MCP v2
  /// attached), instructing the agent to emit inline ```a2ui``` approval cards
  /// whenever human decisions are needed.
  Future<void> driveWorkItemWithAcp(String workItemId) async {
    final item = _workItems.where((w) => w.id == workItemId).firstOrNull;
    if (item == null) return;

    if (!acpConnected) {
      _fleetError = 'Start your local AGY ACP session first (ACP Chat tab).';
      notifyListeners();
      return;
    }

    _drivingWorkItemId = workItemId;
    _fleetError = null;
    _selectedTab = 0; // Switch to Chat & A2UI so user sees live stream + A2UI cards
    notifyListeners();

    final drivePrompt = '''
Drive AI Kit Studio Work Item `${item.id}` locally:
- Title: ${item.title}
- State: ${item.state} | Severity: ${item.severity}
- GitHub: ${item.githubUrl ?? 'none'}
- Brief: ${item.summary}

Instructions:
1) Use local workspace tools and attached `aikit-studio` MCP v2 tools as needed.
2) If you need a user decision or Tier B approval, emit an interactive A2UI v0.8 JSONL card inside a ```a2ui``` fenced code block (with surfaceUpdate, dataModelUpdate, beginRendering).
3) Summarize progress, files touched, verification results, and clear next action.
''';

    try {
      await sendAcpPrompt(drivePrompt);
    } finally {
      _drivingWorkItemId = null;
      notifyListeners();
      if (_continuousDriveEnabled) {
        unawaited(_driveNextQueuedWorkItemIfIdle());
      }
    }
  }

  /// Dispatches a Work Item through Studio's Fleet Router (`post_fleet_..._tasks`)
  /// targeting `antigravity-acp`, proving full 2-way Studio -> Fleet -> Flutter drive.
  Future<void> dispatchWorkItemToFleet(String workItemId) async {
    final item = _workItems.where((w) => w.id == workItemId).firstOrNull;
    if (item == null) return;
    if (!_mcp.isConnected) {
      _fleetError =
          'Connect to Studio MCP v2 first to dispatch tasks via Studio Fleet.';
      notifyListeners();
      return;
    }
    if (_fleetOrgId.isEmpty) {
      await refreshOrganizations();
    }
    if (_fleetOrgId.isEmpty) {
      _fleetError =
          'Select or enter a numeric Studio Organization ID (e.g. 58) to dispatch via Studio Fleet.';
      notifyListeners();
      return;
    }

    _fleetBusy = true;
    _fleetError = null;
    notifyListeners();
    try {
      final res = await _mcp.executeOperation(
        config: _mcpConfig,
        toolName: 'post_fleet_organizations_organizationid_tasks',
        arguments: <String, dynamic>{
          'organizationId': _fleetOrgId,
          'body': <String, dynamic>{
            'requirement': const <String, dynamic>{
              'botCapabilities': <String>['computer.use'],
              'computerCapabilities': <String>[],
              'labels': <String, String>{},
            },
            'botKey': FleetNodeService.botKey,
            'call': <String, dynamic>{
              'name': 'computer.use',
              'arguments': <String, dynamic>{
                'prompt':
                    'Work Item ${item.id}: ${item.title}\n${item.summary}\n${item.githubUrl ?? ''}',
              },
            },
          },
        },
      );
      _lastMcpOutput = res.rawText;
    } catch (e) {
      _fleetError = e.toString();
    } finally {
      _fleetBusy = false;
      notifyListeners();
    }
  }

  void _startFleetLoops(FleetCredential cred) {
    _fleetClaimLoopActive = true;
    final manifest = _fleet.buildManifest(computerName: _fleetComputerName);
    final hash = _fleet.hashManifest(manifest);

    _fleetHeartbeatTimer?.cancel();
    _fleetHeartbeatTimer = Timer.periodic(
      const Duration(seconds: 25),
      (_) async {
        try {
          final stale = await _fleet.heartbeat(
            cred: cred,
            manifestHash: hash,
            activeTaskCount: _acpBusy ? 1 : 0,
            botStatus: _acpBusy ? 'working' : 'idle',
          );
          if (stale) {
            await _fleet.syncManifest(cred, manifest);
          }
        } catch (e) {
          _fleetError = 'Heartbeat error: $e';
          notifyListeners();
        }
      },
    );

    unawaited(_runFleetClaimLoop(cred));
  }

  Future<void> _runFleetClaimLoop(FleetCredential cred) async {
    while (_fleetClaimLoopActive) {
      try {
        if (_acpBusy || !acpConnected) {
          await Future<void>.delayed(const Duration(seconds: 2));
          continue;
        }
        final claimed = await _fleet.claimTasks(cred: cred, maxTasks: 1, waitMs: 8000);
        for (final task in claimed) {
          await _executeClaimedFleetTask(cred, task);
        }
      } catch (e) {
        if (!_fleetClaimLoopActive) break;
        _fleetError = 'Fleet poll: $e';
        notifyListeners();
        await Future<void>.delayed(const Duration(seconds: 4));
      }
    }
  }

  Future<void> _executeClaimedFleetTask(
    FleetCredential cred,
    FleetTask task,
  ) async {
    _fleetTasks.insert(0, task);
    notifyListeners();
    try {
      await _fleet.postTaskMessage(
        cred: cred,
        taskId: task.taskId,
        kind: 'progress',
        text: '[antigravity-acp] Driving task via Flutter Desktop ACP...',
      );
      final beforeCount = _chatMessages.length;
      await sendAcpPrompt(task.promptText);
      final reply = _chatMessages.length > beforeCount
          ? _chatMessages.last.text
          : 'Completed via AGY ACP.';
      await _fleet.postTaskMessage(
        cred: cred,
        taskId: task.taskId,
        kind: 'artifact',
        text: reply,
      );
      await _fleet.reportTask(
        cred: cred,
        taskId: task.taskId,
        success: true,
        outputText: reply,
      );
      _fleetTasksCompleted += 1;
      _updateFleetTask(task.taskId, status: 'completed', output: reply);
    } catch (e) {
      await _fleet.reportTask(
        cred: cred,
        taskId: task.taskId,
        success: false,
        outputText: e.toString(),
        errorCode: 'execution_failed',
      );
      _updateFleetTask(task.taskId, status: 'failed', output: e.toString());
    }
  }

  void _updateFleetTask(String taskId, {required String status, String? output}) {
    final idx = _fleetTasks.indexWhere((t) => t.taskId == taskId);
    if (idx >= 0) {
      _fleetTasks[idx] = _fleetTasks[idx].copyWith(status: status, output: output);
      notifyListeners();
    }
  }

  Future<void> _driveNextQueuedWorkItemIfIdle() async {
    if (!_continuousDriveEnabled || !acpConnected || _acpBusy || _pendingPermission != null) {
      return;
    }
    final next = _workItems.where((w) => w.state == 'stopped').firstOrNull;
    if (next == null) return;
    await driveWorkItemWithAcp(next.id);
  }

  static String _originOf(String url) {
    final uri = Uri.tryParse(url);
    if (uri != null && uri.hasScheme) {
      return '${uri.scheme}://${uri.authority}';
    }
    return 'https://studio-api.ai-kit.net';
  }

  static List<StudioWorkItemSummary> _sampleWorkItems() {
    return const <StudioWorkItemSummary>[
      StudioWorkItemSummary(
        id: 'ecfa9efe-a38e-46ac-807a-1a9fc9467841',
        title: '[self-learn] Tighten review sweep brief & outcome verdict',
        state: 'stopped',
        severity: 'S1',
        summary:
            'Auto-generated by Retro Schedule #8: enforce pulls_number_files first and structured APPROVE/BLOCK outcome.',
      ),
      StudioWorkItemSummary(
        id: 'b0a302e6-b3f1-4971-a3e7-127d8559f298',
        title: '[review] #7682 Bound schedule turn tool results in DO memory',
        state: 'stopped',
        severity: 'S1',
        summary:
            'Verify DO 128 MB memory cap guard and emit APPROVE/BLOCK verdict.',
        githubUrl: 'https://github.com/AIKitLLC/lumilink-be/pull/7682',
      ),
      StudioWorkItemSummary(
        id: 'cfdbbb58-02ce-4fe2-a2c8-8150b2218911',
        title: '#7693 ARCADE drift job fails on self-hosted macOS runner',
        state: 'needs_input',
        severity: 'S2',
        summary:
            'Plan ready: pin analyze job to ubuntu-latest and assert runs-on in arch test.',
        githubUrl: 'https://github.com/AIKitLLC/lumilink-be/issues/7693',
      ),
    ];
  }

  Future<void> disconnectAcp() async {
    await _acp.disconnect();
    _pendingPermission = null;
    _acpError = null;
    _acpSessionPrimed = false;
    notifyListeners();
  }

  Future<void> selectAcpModel(String modelId) async {
    try {
      await _acp.selectModel(modelId);
      notifyListeners();
    } catch (e) {
      _acpError = e.toString();
      notifyListeners();
    }
  }

  Future<void> sendAcpPrompt(String text, {String? wireText}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _acpBusy) return;

    var outbound = (wireText ?? trimmed).trim();
    if (_proactiveA2uiEnabled && !_acpSessionPrimed) {
      final primer = AcpProactiveProtocol.buildSessionPrimer(
        mcpConnected: _mcp.isConnected,
        mcpReadOnly: mcpReadOnlySurface,
        autoApproveMcp: _autoApproveMcpPermissions,
        fleetOnline: fleetOnline,
        continuousDrive: _continuousDriveEnabled,
        uiPrefs: _uiPreferences,
      );
      outbound = '$primer\nUser message:\n$outbound';
      _acpSessionPrimed = true;
    }

    _chatMessages.add(
      AcpChatMessage(
        id: 'usr-${DateTime.now().microsecondsSinceEpoch}',
        role: 'user',
        text: trimmed,
      ),
    );
    _chatMessages.add(
      AcpChatMessage(
        id: 'ast-${DateTime.now().microsecondsSinceEpoch}',
        role: 'assistant',
        text: '',
        isStreaming: true,
      ),
    );
    _acpBusy = true;
    _acpError = null;
    notifyListeners();

    try {
      await _acp.prompt(outbound);
    } catch (e) {
      _acpError = e.toString();
      _appendToLatestAssistant('\n[Error: $e]');
    } finally {
      _finalizeLatestAssistant();
      _acpBusy = false;
      notifyListeners();
    }
  }

  Future<void> answerAcpPermission(String optionId) async {
    final req = _pendingPermission;
    if (req == null) return;
    _pendingPermission = null;
    notifyListeners();
    await _acp.respondPermission(rpcId: req.rpcId, optionId: optionId);
  }

  void _listenToAcp() {
    _acpUpdateSub = _acp.updates.listen((update) {
      switch (update.kind) {
        case AcpUpdateKind.messageChunk:
          _appendToLatestAssistant(update.text);
          break;
        case AcpUpdateKind.thoughtChunk:
          _appendThoughtToLatestAssistant(update.text);
          break;
        case AcpUpdateKind.toolCall:
        case AcpUpdateKind.toolCallUpdate:
          _appendToolEventToLatestAssistant(
            '${update.toolTitle} (${update.toolStatus})',
          );
          break;
        case AcpUpdateKind.usageUpdate:
          _acpTokensUsed = update.tokensUsed;
          _acpTokenWindow = update.tokenWindow;
          break;
        case AcpUpdateKind.availableCommands:
        case AcpUpdateKind.unknown:
          break;
      }
      notifyListeners();
    });

    _acpPermSub = _acp.permissionRequests.listen((request) {
      if (shouldAutoApprovePermission(request)) {
        final allowId = request.preferredAllowOptionId();
        if (allowId != null) {
          _autoApprovedMcpCount += 1;
          _appendToolEventToLatestAssistant(
            '✓ Auto-Approved: ${request.title}',
          );
          notifyListeners();
          unawaited(
            _acp.respondPermission(rpcId: request.rpcId, optionId: allowId),
          );
          return;
        }
      }
      _pendingPermission = request;
      notifyListeners();
    });
  }

  void _appendToLatestAssistant(String chunk) {
    if (_chatMessages.isEmpty || _chatMessages.last.role != 'assistant') return;
    final last = _chatMessages.last;
    _chatMessages[_chatMessages.length - 1] =
        last.copyWith(text: last.text + chunk);
  }

  void _appendThoughtToLatestAssistant(String chunk) {
    if (_chatMessages.isEmpty || _chatMessages.last.role != 'assistant') return;
    final last = _chatMessages.last;
    _chatMessages[_chatMessages.length - 1] =
        last.copyWith(thought: last.thought + chunk);
  }

  void _appendToolEventToLatestAssistant(String event) {
    if (_chatMessages.isEmpty || _chatMessages.last.role != 'assistant') return;
    final last = _chatMessages.last;
    _chatMessages[_chatMessages.length - 1] =
        last.copyWith(toolEvents: <String>[...last.toolEvents, event]);
  }

  void _finalizeLatestAssistant() {
    if (_chatMessages.isEmpty || _chatMessages.last.role != 'assistant') return;
    _chatMessages[_chatMessages.length - 1] =
        _chatMessages.last.copyWith(isStreaming: false);
  }

  // ---------------------------------------------------------------------------
  // 3. AGUL (`agul-app/1`) Sandbox state
  // ---------------------------------------------------------------------------
  late AgulAppSpec _agulSpec;
  AgulAppSpec get agulSpec => _agulSpec;

  Map<String, dynamic> _agulResultData = const <String, dynamic>{};
  Map<String, dynamic> get agulResultData => _agulResultData;

  void runAgulApp(Map<String, dynamic> input) {
    final prsOpen = (input['openPrs'] as num?)?.toDouble() ?? 10;
    final zombies = (input['zombieThreads'] as num?)?.toDouble() ?? 0;
    final passRate = (input['schedulePassRate'] as num?)?.toDouble() ?? 100;
    final mode = (input['cadenceMode'] ?? 'staggered').toString();

    final penalty = (zombies * 20) + (prsOpen > 12 ? (prsOpen - 12) * 2 : 0);
    final bonus = mode == 'staggered' ? 5 : 0;
    final score = (passRate - penalty + bonus).clamp(0, 100);

    _agulResultData = <String, dynamic>{
      'headline': score >= 80
          ? 'Studio Dogfood Loop is Healthy ($mode)'
          : 'Attention Needed: Queue / Zombie Pressure Detected',
      'score': score,
      'metrics': <String, dynamic>{
        'freeSlots': '${(3 - zombies).clamp(0, 3).toInt()} / 3',
        'openPrs': prsOpen.toInt(),
      },
      'benchmark': <String, dynamic>{
        'current': '${score.toStringAsFixed(0)}%',
        'target': '≥ 85%',
      },
      'trend': <Map<String, dynamic>>[
        {'label': 'D-3', 'value': 55},
        {'label': 'D-2', 'value': 68},
        {'label': 'D-1', 'value': 82},
        {'label': 'Now', 'value': score.round()},
      ],
      'actions': <String>[
        if (zombies > 0)
          'Unstick ${zombies.toInt()} zombie thread(s) via Maintenance #7 before Review #6 fires',
        if (prsOpen > 8)
          'Sweep oldest non-draft PRs with anti-preamble review brief',
        'Keep staggered :00 / :10 / :20 schedule cadence to maintain 0× HTTP 429',
      ],
      'tips': <String>[
        'Never pass autoStart:true from scheduled sweeps; omit it so full slots queue as stopped.',
        'Attach A2UI approval cards for Tier B writes and WHY suggestion selection.',
      ],
    };
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // 4. A2UI v0.8 Interactive Surfaces state
  // ---------------------------------------------------------------------------
  final A2uiSurfaceStore _a2uiStore = A2uiSurfaceStore();
  List<A2uiSurfaceState> get a2uiSurfaces => _a2uiStore.renderingSurfaces;

  final List<String> _a2uiActionLog = <String>[];
  List<String> get a2uiActionLog => List<String>.unmodifiable(_a2uiActionLog);

  void handleA2uiDataChange(String surfaceId, String path, Object? value) {
    _a2uiStore.updateLocalValue(surfaceId, path, value);
    notifyListeners();
  }

  void handleA2uiUserAction(A2uiUserAction action) {
    final pretty = const JsonEncoder.withIndent('  ')
        .convert(action.toEnvelopeJson());
    _a2uiActionLog.insert(0, pretty);
    if (_a2uiActionLog.length > 20) {
      _a2uiActionLog.removeLast();
    }
    notifyListeners();
  }

  String? injectA2uiJsonl(String rawJsonl) {
    try {
      for (final line in const LineSplitter().convert(rawJsonl)) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        final decoded = jsonDecode(trimmed);
        if (decoded is Map) {
          _a2uiStore.applyMessage(Map<String, dynamic>.from(decoded));
        }
      }
      notifyListeners();
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  void _seedInitialDemoState() {
    _chatMessages.add(
      AcpChatMessage(
        id: 'ast-welcome-a2ui',
        role: 'assistant',
        text: AcpProactiveProtocol.buildWelcomeDynamicA2uiMessage(
          autoApproveMcp: _autoApproveMcpPermissions,
          uiPrefs: _uiPreferences,
        ),
        toolEvents: const <String>[
          'MCP v2 Full Access (Default ON)',
          'Proactive A2UI Copilot Ready',
        ],
      ),
    );

    _agulSpec = AgulAppSpec.fromJson(<String, dynamic>{
      'specVersion': 'agul-app/1',
      'app': <String, dynamic>{
        'slug': 'dogfood-health-score',
        'title': 'AI Kit Studio · Dogfood Loop Health (agul-app/1)',
        'pain':
            'Score schedule reliability, 3-slot queue saturation, and PR throughput natively from JSON Schema.',
        'kind': 'tool',
      },
      'input': <String, dynamic>{
        'schema': <String, dynamic>{
          'type': 'object',
          'required': <String>['openPrs', 'schedulePassRate'],
          'properties': <String, dynamic>{
            'cadenceMode': <String, dynamic>{
              'type': 'string',
              'title': 'Schedule Cadence',
              'x-agul-widget': 'choice-cards',
              'x-agul-choices': <Map<String, String>>[
                {'value': 'staggered', 'label': 'Staggered (:00/:10/:20)'},
                {'value': 'parallel', 'label': 'Parallel Burst'},
              ],
              'default': 'staggered',
            },
            'schedulePassRate': <String, dynamic>{
              'type': 'number',
              'title': 'Schedule Pass Rate',
              'x-agul-unit': '%',
              'default': 100,
            },
            'openPrs': <String, dynamic>{
              'type': 'integer',
              'title': 'Open Non-Draft PRs',
              'x-agul-unit': 'PRs',
              'default': 8,
            },
            'zombieThreads': <String, dynamic>{
              'type': 'integer',
              'title': 'Zombie Working Threads (>90m)',
              'default': 0,
            },
          },
        },
        'example': <String, dynamic>{
          'cadenceMode': 'staggered',
          'schedulePassRate': 100,
          'openPrs': 8,
          'zombieThreads': 0,
        },
        'primaryFields': <String>['cadenceMode', 'schedulePassRate'],
      },
      'result': <String, dynamic>{
        'view': <Map<String, dynamic>>[
          {'widget': 'headline', 'bind': '/headline'},
          {'widget': 'score-meter', 'bind': '/score', 'label': 'Loop Health Score'},
          {
            'widget': 'metric',
            'bind': '/metrics/freeSlots',
            'label': 'Available Working Thread Slots',
            'primary': true,
          },
          {
            'widget': 'benchmark',
            'bind': '/benchmark',
            'label': 'Dogfood Target Benchmark',
          },
          {'widget': 'chart', 'bind': '/trend', 'label': '4-Day Reliability Trend'},
          {'widget': 'actions', 'bind': '/actions', 'label': 'Recommended Actions'},
          {'widget': 'tips', 'bind': '/tips', 'label': 'Playbook Notes'},
        ],
      },
    });
    runAgulApp(_agulSpec.inputExample);

    // Seed 2 real AI Kit Studio A2UI v0.8 interactive surfaces
    const initialA2uiMessages = <Map<String, dynamic>>[
      // Surface 1: WHY Suggestion Picker (PR #7808)
      <String, dynamic>{
        'surfaceUpdate': <String, dynamic>{
          'surfaceId': 'why-approval-7808',
          'components': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'root',
              'component': <String, dynamic>{
                'Card': <String, dynamic>{'child': 'col'},
              },
            },
            <String, dynamic>{
              'id': 'col',
              'component': <String, dynamic>{
                'Column': <String, dynamic>{
                  'alignment': 'stretch',
                  'children': <String, dynamic>{
                    'explicitList': <String>[
                      'header-row',
                      'desc',
                      'choices',
                      'custom-note',
                      'divider',
                      'actions-row',
                    ],
                  },
                },
              },
            },
            <String, dynamic>{
              'id': 'header-row',
              'component': <String, dynamic>{
                'Row': <String, dynamic>{
                  'children': <String, dynamic>{
                    'explicitList': <String>['title', 'badge'],
                  },
                },
              },
            },
            <String, dynamic>{
              'id': 'title',
              'weight': 3,
              'component': <String, dynamic>{
                'Text': <String, dynamic>{
                  'text': <String, dynamic>{'path': '/title'},
                  'usageHint': 'h3',
                },
              },
            },
            <String, dynamic>{
              'id': 'badge',
              'weight': 1,
              'component': <String, dynamic>{
                'Badge': <String, dynamic>{
                  'text': <String, dynamic>{'literalString': 'WHY v4 · #7808'},
                  'tone': 'success',
                },
              },
            },
            <String, dynamic>{
              'id': 'desc',
              'component': <String, dynamic>{
                'Text': <String, dynamic>{
                  'text': <String, dynamic>{'path': '/question'},
                  'usageHint': 'caption',
                },
              },
            },
            <String, dynamic>{
              'id': 'choices',
              'component': <String, dynamic>{
                'MultipleChoice': <String, dynamic>{
                  'selections': <String, dynamic>{'path': '/selectedOption'},
                  'options': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'value': '1',
                      'label': <String, dynamic>{
                        'literalString':
                            '1. Use official ACP stdio (`agy acp`) — zero OAuth spoofing',
                      },
                    },
                    <String, dynamic>{
                      'value': '2',
                      'label': <String, dynamic>{
                        'literalString':
                            '2. Use org BYOK GEMINI_API_KEY via Google Cloud Credits',
                      },
                    },
                    <String, dynamic>{
                      'value': '3',
                      'label': <String, dynamic>{
                        'literalString':
                            '3. Support both ACP local & BYOK API Key (user-selectable)',
                      },
                    },
                  ],
                },
              },
            },
            <String, dynamic>{
              'id': 'custom-note',
              'component': <String, dynamic>{
                'TextField': <String, dynamic>{
                  'label': <String, dynamic>{
                    'literalString': 'Or write your own WHY wording',
                  },
                  'text': <String, dynamic>{'path': '/customWhy'},
                },
              },
            },
            <String, dynamic>{
              'id': 'divider',
              'component': <String, dynamic>{'Divider': <String, dynamic>{}},
            },
            <String, dynamic>{
              'id': 'actions-row',
              'component': <String, dynamic>{
                'Row': <String, dynamic>{
                  'children': <String, dynamic>{
                    'explicitList': <String>['approve-btn', 'reject-btn'],
                  },
                },
              },
            },
            <String, dynamic>{
              'id': 'approve-btn',
              'component': <String, dynamic>{
                'Button': <String, dynamic>{
                  'primary': true,
                  'label': 'Confirm WHY & Drive',
                  'action': <String, dynamic>{
                    'name': 'confirm_why_decision',
                    'context': <Map<String, dynamic>>[
                      <String, dynamic>{
                        'key': 'selectedOption',
                        'value': <String, dynamic>{'path': '/selectedOption'},
                      },
                      <String, dynamic>{
                        'key': 'customWhy',
                        'value': <String, dynamic>{'path': '/customWhy'},
                      },
                    ],
                  },
                },
              },
            },
            <String, dynamic>{
              'id': 'reject-btn',
              'component': <String, dynamic>{
                'Button': <String, dynamic>{
                  'primary': false,
                  'label': 'Reject Suggestions',
                  'action': <String, dynamic>{
                    'name': 'reject_why_decision',
                    'context': <Map<String, dynamic>>[],
                  },
                },
              },
            },
          ],
        },
      },
      <String, dynamic>{
        'dataModelUpdate': <String, dynamic>{
          'surfaceId': 'why-approval-7808',
          'contents': <Map<String, dynamic>>[
            <String, dynamic>{
              'key': 'title',
              'valueString': 'Confirm Project WHY for Desktop AI Provider',
            },
            <String, dynamic>{
              'key': 'question',
              'valueString':
                  'Once approved, the project coordinator remembers this WHY and autonomously drives future tasks (Tier B writes still require human approval).',
            },
            <String, dynamic>{'key': 'selectedOption', 'valueString': '3'},
            <String, dynamic>{'key': 'customWhy', 'valueString': ''},
          ],
        },
      },
      <String, dynamic>{
        'beginRendering': <String, dynamic>{
          'surfaceId': 'why-approval-7808',
          'root': 'root',
        },
      },
      // Surface 2: Tier B Security Approval Card (SEC-40)
      <String, dynamic>{
        'surfaceUpdate': <String, dynamic>{
          'surfaceId': 'tier-b-approval',
          'components': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'root',
              'component': <String, dynamic>{
                'Card': <String, dynamic>{'child': 'col'},
              },
            },
            <String, dynamic>{
              'id': 'col',
              'component': <String, dynamic>{
                'Column': <String, dynamic>{
                  'alignment': 'stretch',
                  'children': <String, dynamic>{
                    'explicitList': <String>[
                      'top',
                      'detail',
                      'confirm-check',
                      'btn-row',
                    ],
                  },
                },
              },
            },
            <String, dynamic>{
              'id': 'top',
              'component': <String, dynamic>{
                'Row': <String, dynamic>{
                  'children': <String, dynamic>{
                    'explicitList': <String>['t', 'b'],
                  },
                },
              },
            },
            <String, dynamic>{
              'id': 't',
              'weight': 3,
              'component': <String, dynamic>{
                'Text': <String, dynamic>{
                  'text': <String, dynamic>{
                    'literalString': 'Tier B Tool Approval Required (SEC-40)',
                  },
                  'usageHint': 'h3',
                },
              },
            },
            <String, dynamic>{
              'id': 'b',
              'weight': 1,
              'component': <String, dynamic>{
                'Badge': <String, dynamic>{
                  'text': <String, dynamic>{'literalString': 'Needs Approval'},
                  'tone': 'warning',
                },
              },
            },
            <String, dynamic>{
              'id': 'detail',
              'component': <String, dynamic>{
                'Text': <String, dynamic>{
                  'text': <String, dynamic>{'path': '/summary'},
                  'usageHint': 'caption',
                },
              },
            },
            <String, dynamic>{
              'id': 'confirm-check',
              'component': <String, dynamic>{
                'CheckBox': <String, dynamic>{
                  'label': <String, dynamic>{
                    'literalString': 'I verified target organization and scope',
                  },
                  'value': <String, dynamic>{'path': '/verified'},
                },
              },
            },
            <String, dynamic>{
              'id': 'btn-row',
              'component': <String, dynamic>{
                'Row': <String, dynamic>{
                  'children': <String, dynamic>{
                    'explicitList': <String>['allow', 'deny'],
                  },
                },
              },
            },
            <String, dynamic>{
              'id': 'allow',
              'component': <String, dynamic>{
                'Button': <String, dynamic>{
                  'primary': true,
                  'label': 'Approve Once',
                  'action': <String, dynamic>{
                    'name': 'approve_tool_call',
                    'context': <Map<String, dynamic>>[
                      <String, dynamic>{
                        'key': 'tool',
                        'value': <String, dynamic>{'path': '/tool'},
                      },
                      <String, dynamic>{
                        'key': 'verified',
                        'value': <String, dynamic>{'path': '/verified'},
                      },
                    ],
                  },
                },
              },
            },
            <String, dynamic>{
              'id': 'deny',
              'component': <String, dynamic>{
                'Button': <String, dynamic>{
                  'primary': false,
                  'label': 'Deny',
                  'action': <String, dynamic>{
                    'name': 'deny_tool_call',
                    'context': <Map<String, dynamic>>[
                      <String, dynamic>{
                        'key': 'tool',
                        'value': <String, dynamic>{'path': '/tool'},
                      },
                    ],
                  },
                },
              },
            },
          ],
        },
      },
      <String, dynamic>{
        'dataModelUpdate': <String, dynamic>{
          'surfaceId': 'tier-b-approval',
          'contents': <Map<String, dynamic>>[
            <String, dynamic>{
              'key': 'tool',
              'valueString': 'post_schedules_id_test',
            },
            <String, dynamic>{
              'key': 'summary',
              'valueString':
                  'Agent requested to execute `post_schedules_id_test` on Schedule #7 (Self-Healing Maintenance) in org 58.',
            },
            <String, dynamic>{'key': 'verified', 'valueBoolean': true},
          ],
        },
      },
      <String, dynamic>{
        'beginRendering': <String, dynamic>{
          'surfaceId': 'tier-b-approval',
          'root': 'root',
        },
      },
    ];

    for (final msg in initialA2uiMessages) {
      _a2uiStore.applyMessage(msg);
    }
  }

  @override
  void dispose() {
    _fleetClaimLoopActive = false;
    _fleetHeartbeatTimer?.cancel();
    _acpUpdateSub?.cancel();
    _acpPermSub?.cancel();
    _acp.disconnect();
    super.dispose();
  }
}

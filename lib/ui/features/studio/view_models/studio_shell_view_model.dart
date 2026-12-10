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
  Timer? _continuousDriveTimer;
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

  /// Maximum number of concurrent Work Items / Fleet Tasks executing in
  /// parallel over multiplexed ACP sessions (default 3 = AI Kit Studio slots).
  int _maxConcurrency = 3;
  int get maxConcurrency => _maxConcurrency;

  /// Workflow execution mode for Continuous Auto-Drive:
  /// - `'server_first'` (default): reuses Studio server's native workflow
  ///   (`post_work_items_id_start` / Coordinator / WHY / 3-slot queue) at 0 local tokens.
  /// - `'local_acp'`: drives queued items locally via `agy acp`, strictly bounded
  ///   by per-item cooldown & hourly run cap.
  String _autoDriveMode = 'server_first';
  String get autoDriveMode => _autoDriveMode;

  /// Hard hourly circuit-breaker for Continuous Auto-Drive (prevents runaway usage).
  int _maxAutoRunsPerHour = 6;
  int get maxAutoRunsPerHour => _maxAutoRunsPerHour;

  /// Automatically closes background worker ACP sessions (`work_item` / `fleet_task`)
  /// when a turn completes to avoid holding multiple 1M-token sessions open.
  bool _autoCloseWorkerSessions = true;
  bool get autoCloseWorkerSessions => _autoCloseWorkerSessions;

  static const Duration workItemCooldownDuration = Duration(minutes: 15);
  final Map<String, DateTime> _workItemCooldownUntil = <String, DateTime>{};
  final List<DateTime> _autoRunTimestamps = <DateTime>[];

  int _totalAcpPromptsSent = 0;
  int get totalAcpPromptsSent => _totalAcpPromptsSent;

  int _serverWorkflowCallsCount = 0;
  int get serverWorkflowCallsCount => _serverWorkflowCallsCount;

  int get autoRunsInLastHour {
    final cutoff = DateTime.now().subtract(const Duration(hours: 1));
    _autoRunTimestamps.removeWhere((t) => t.isBefore(cutoff));
    return _autoRunTimestamps.length;
  }

  bool isWorkItemOnCooldown(String workItemId) {
    final until = _workItemCooldownUntil[workItemId];
    if (until == null) return false;
    if (DateTime.now().isAfter(until)) {
      _workItemCooldownUntil.remove(workItemId);
      return false;
    }
    return true;
  }

  void _markWorkItemCooldown(String workItemId) {
    _workItemCooldownUntil[workItemId] =
        DateTime.now().add(workItemCooldownDuration);
  }

  bool _consumeAutoRunBudget() {
    if (autoRunsInLastHour >= _maxAutoRunsPerHour) return false;
    _autoRunTimestamps.add(DateTime.now());
    return true;
  }

  final List<AcpExecutionLane> _lanes = <AcpExecutionLane>[
    const AcpExecutionLane(
      laneId: 'main',
      title: 'Main Copilot',
      kind: 'copilot',
    ),
  ];
  List<AcpExecutionLane> get lanes => List<AcpExecutionLane>.unmodifiable(_lanes);

  String _activeLaneId = 'main';
  String get activeLaneId => _activeLaneId;

  AcpExecutionLane get activeLane => _laneById(_activeLaneId) ?? _lanes.first;

  /// Persists live edits (Slider, CheckBox, TextField) made inside inline
  /// chat-rendered A2UI surfaces keyed by `surfaceId`.
  final Map<String, Map<String, dynamic>> _inlineA2uiOverrides =
      <String, Map<String, dynamic>>{};

  bool _acpConnecting = false;
  bool get acpBusy => _acpConnecting || activeLane.isBusy;
  bool get anyLaneBusy => _lanes.any((l) => l.isBusy);
  int get activeRunningLaneCount => _lanes.where((l) => l.isBusy).length;
  int get activeWorkSlotCount =>
      _lanes.where((l) => l.isWorkerSlot && l.isBusy).length;
  int get availableWorkSlots =>
      (_maxConcurrency - activeWorkSlotCount).clamp(0, _maxConcurrency);

  /// All Work Item IDs currently executing concurrently across ACP lanes.
  Set<String> get drivingWorkItemIds => _lanes
      .where((l) => l.kind == 'work_item' && l.isBusy && l.workItemId != null)
      .map((l) => l.workItemId!)
      .toSet();

  String? get drivingWorkItemId =>
      drivingWorkItemIds.isEmpty ? null : drivingWorkItemIds.first;

  String? _acpError;
  String? get acpError => activeLane.error ?? _acpError;
  int? get acpTokensUsed => activeLane.tokensUsed;
  int? get acpTokenWindow => activeLane.tokenWindow;

  List<AcpChatMessage> get chatMessages =>
      List<AcpChatMessage>.unmodifiable(activeLane.messages);

  AcpPermissionRequest? _pendingPermission;
  AcpPermissionRequest? get pendingPermission => _pendingPermission;

  void selectLane(String laneId) {
    if (_laneById(laneId) == null || _activeLaneId == laneId) return;
    _activeLaneId = laneId;
    notifyListeners();
  }

  /// Opens a new parallel Copilot chat lane so users can run multiple
  /// independent conversations or audits side-by-side.
  Future<AcpExecutionLane> createCopilotLane({String? title}) async {
    final nextNum = _lanes.where((l) => l.kind == 'copilot').length + 1;
    final laneId = 'copilot-${DateTime.now().microsecondsSinceEpoch}';
    final lane = AcpExecutionLane(
      laneId: laneId,
      title: (title != null && title.trim().isNotEmpty)
          ? title.trim()
          : 'Thread #$nextNum',
      kind: 'copilot',
    );
    _lanes.add(lane);
    _activeLaneId = laneId;
    notifyListeners();
    if (acpConnected) {
      try {
        await _ensureLaneSession(laneId);
      } catch (e) {
        _mutateLane(laneId, (l) => l.copyWith(error: e.toString()));
      }
    }
    return _laneById(laneId) ?? lane;
  }

  /// Closes a non-main lane and frees its multiplexed ACP session if open.
  Future<void> closeLane(String laneId) async {
    if (laneId == 'main') return;
    final lane = _laneById(laneId);
    if (lane == null) return;
    if (lane.sessionId != null && acpConnected) {
      if (lane.isBusy) {
        await _acp.cancelSessionById(lane.sessionId!);
      }
      await _acp.closeSession(lane.sessionId!);
    }
    _lanes.removeWhere((l) => l.laneId == laneId);
    if (_activeLaneId == laneId) {
      _activeLaneId = 'main';
    }
    notifyListeners();
  }

  void updateAcpSettings({
    String? executable,
    String? workspace,
    bool? attachStudioMcp,
    bool? autoApproveMcp,
    bool? proactiveA2ui,
    int? maxConcurrency,
    String? autoDriveMode,
    int? maxAutoRunsPerHour,
    bool? autoCloseWorkerSessions,
  }) {
    if (executable != null) _acpExecutable = executable;
    if (workspace != null) _acpWorkspace = workspace;
    if (attachStudioMcp != null) _attachStudioMcpToAcp = attachStudioMcp;
    if (autoApproveMcp != null) _autoApproveMcpPermissions = autoApproveMcp;
    if (proactiveA2ui != null) _proactiveA2uiEnabled = proactiveA2ui;
    if (maxConcurrency != null) {
      _maxConcurrency = maxConcurrency.clamp(1, 6);
    }
    if (autoDriveMode == 'server_first' || autoDriveMode == 'local_acp') {
      _autoDriveMode = autoDriveMode!;
    }
    if (maxAutoRunsPerHour != null) {
      _maxAutoRunsPerHour = maxAutoRunsPerHour.clamp(1, 30);
    }
    if (autoCloseWorkerSessions != null) {
      _autoCloseWorkerSessions = autoCloseWorkerSessions;
    }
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

  List<Map<String, dynamic>> _buildAcpMcpServers() {
    return <Map<String, dynamic>>[
      if (_attachStudioMcpToAcp && _mcpConfig.hasToken)
        LocalAcpRepository.buildStudioMcpServer(_mcpConfig),
    ];
  }

  Future<void> connectAcp() async {
    _acpConnecting = true;
    _acpError = null;
    for (var i = 0; i < _lanes.length; i++) {
      _lanes[i] = _lanes[i].copyWith(
        clearSessionId: true,
        isPrimed: false,
        isBusy: false,
        clearError: true,
      );
    }
    notifyListeners();
    try {
      final mcpServers = _buildAcpMcpServers();
      final result = await _acp.connect(
        executable: _acpExecutable,
        workspacePath: _acpWorkspace,
        mcpServers: mcpServers,
        modeId: _autoApproveMcpPermissions ? 'auto' : null,
      );
      _mutateLane(
        'main',
        (l) => l.copyWith(
          sessionId: result.session.sessionId,
          modelId: result.session.currentModelId,
          isPrimed: false,
        ),
        notify: false,
      );
      final mcpBadge = mcpServers.isNotEmpty
          ? ' • Studio MCP v2 attached • $_maxConcurrency parallel slots'
          : ' • $_maxConcurrency parallel slots';
      _appendSystemChatMessage(
        'Connected to ${result.agent.name} v${result.agent.version} (ACP v${result.agent.protocolVersion}) • Session ${result.session.sessionId.substring(0, result.session.sessionId.length.clamp(0, 8))} • ${result.session.availableModels.length} models$mcpBadge.',
        laneId: 'main',
      );
    } catch (e) {
      _acpError = e.toString();
    } finally {
      _acpConnecting = false;
      notifyListeners();
    }
  }

  Future<String> _ensureLaneSession(String laneId) async {
    final lane = _laneById(laneId);
    if (lane == null) {
      throw StateError('Unknown ACP lane: $laneId');
    }
    if (lane.sessionId != null && lane.sessionId!.isNotEmpty) {
      return lane.sessionId!;
    }
    if (laneId == 'main' && _acp.session != null) {
      final primary = _acp.session!;
      _mutateLane(
        'main',
        (l) => l.copyWith(
          sessionId: primary.sessionId,
          modelId: primary.currentModelId,
        ),
      );
      return primary.sessionId;
    }
    final preferredModel = lane.isWorkerSlot
        ? _pickLighterWorkerModelId()
        : _acp.session?.currentModelId;
    final created = await _acp.openAdditionalSession(
      workspacePath: _acpWorkspace,
      mcpServers: _buildAcpMcpServers(),
      preferredModelId: preferredModel,
      modeId: _autoApproveMcpPermissions ? 'auto' : null,
    );
    _mutateLane(
      laneId,
      (l) => l.copyWith(
        sessionId: created.sessionId,
        modelId: created.currentModelId,
        isPrimed: false,
      ),
    );
    return created.sessionId;
  }

  /// Prefers a cost-efficient `medium` / `low` model for background worker lanes
  /// (`work_item` / `fleet_task`) instead of burning `high`/`xhigh` quota.
  String? _pickLighterWorkerModelId() {
    final models = _acp.session?.availableModels ?? const <AcpModelInfo>[];
    if (models.isEmpty) return _acp.session?.currentModelId;
    for (final m in models) {
      final id = m.modelId.toLowerCase();
      if (id.contains('medium') && !id.contains('opus')) {
        return m.modelId;
      }
    }
    for (final m in models) {
      final id = m.modelId.toLowerCase();
      if (id.contains('low')) return m.modelId;
    }
    return _acp.session?.currentModelId;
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
      _appendSystemChatMessage(
        'Start your local AGY ACP session above to run "$label" live with Studio MCP v2.',
      );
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
        'Applied dynamic A2UI UI upgrade (0 tokens) → accent=${_uiPreferences.accentName}, density=${_uiPreferences.density}, width=${_uiPreferences.chatMaxWidth.round()}px, Auto-approve=${_autoApproveMcpPermissions ? 'ON' : 'OFF'}.',
      );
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
      if (ctx['maxConcurrency'] is num) {
        _maxConcurrency = (ctx['maxConcurrency'] as num).toInt().clamp(1, 6);
      }
      if (ctx['maxAutoRunsPerHour'] is num) {
        _maxAutoRunsPerHour =
            (ctx['maxAutoRunsPerHour'] as num).toInt().clamp(1, 30);
      }
      if (ctx['autoDriveMode'] == 'server_first' ||
          ctx['autoDriveMode'] == 'local_acp') {
        _autoDriveMode = ctx['autoDriveMode'].toString();
      }
      if (ctx['autoCloseWorkerSessions'] is bool) {
        _autoCloseWorkerSessions = ctx['autoCloseWorkerSessions'] as bool;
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
        'Saved dynamic A2UI config (0 tokens) → mode=$_autoDriveMode, cap=$_maxAutoRunsPerHour/hr, slots=$_maxConcurrency, auto-approve=${_autoApproveMcpPermissions ? 'ON' : 'OFF'}.',
      );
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
        _serverWorkflowCallsCount += 1;
        final summary = res.rawText.length > 320
            ? '${res.rawText.substring(0, 320)}…'
            : res.rawText;
        _appendSystemChatMessage('Executed MCP `$toolName` (0 local tokens) → $summary');
        if (ctx['continueInAcp'] == true && acpConnected && !acpBusy) {
          await sendAcpPrompt(
            'Executed MCP `$toolName`',
            wireText:
                'User clicked A2UI `execute_mcp_operation` for `$toolName`. Result:\n${res.rawText}',
          );
        }
      } catch (e) {
        _appendSystemChatMessage('MCP `$toolName` failed: $e');
      }
      return;
    }

    if (action.name == 'start_work_item_server' ||
        action.name == 'answer_work_item_server' ||
        action.name == 'resolve_work_item_server' ||
        action.name == 'inspect_work_item_thread' ||
        action.name == 'drive_work_item_acp' ||
        action.name == 'dispatch_fleet_task') {
      await handleDriveCardAction(action);
      return;
    }

    if (!acpConnected || acpBusy) return;
    final payload = jsonEncode(action.toEnvelopeJson());
    await sendAcpPrompt(
      'Triggered A2UI action `${action.name}`',
      wireText:
          'User triggered A2UI userAction:\n```json\n$payload\n```\nContinue driving the task and emit an updated A2UI card if helpful.',
    );
  }

  void _appendSystemChatMessage(String text, {String? laneId}) {
    final targetId = laneId ?? _activeLaneId;
    _mutateLane(
      targetId,
      (l) => l.copyWith(
        messages: <AcpChatMessage>[
          ...l.messages,
          AcpChatMessage(
            id: 'sys-${DateTime.now().microsecondsSinceEpoch}',
            role: 'system',
            text: text,
          ),
        ],
      ),
    );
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
    _continuousDriveTimer?.cancel();
    _continuousDriveTimer = null;
    _continuousDriveEnabled = false;
    notifyListeners();
  }

  /// Toggles Continuous Auto-Drive using a calm 60-second server-synced ticker
  /// (never a tight recursion loop) guarded by per-item 15m cooldown and
  /// [_maxAutoRunsPerHour] circuit-breaker.
  void toggleContinuousDrive(bool enabled) {
    _continuousDriveEnabled = enabled;
    _continuousDriveTimer?.cancel();
    _continuousDriveTimer = null;
    if (enabled) {
      _continuousDriveTimer = Timer.periodic(
        const Duration(seconds: 60),
        (_) => unawaited(runContinuousDriveTick()),
      );
      unawaited(runContinuousDriveTick());
    }
    notifyListeners();
  }

  /// One bounded, deduplicated Continuous Auto-Drive cycle:
  /// 1) Checks hourly budget cap ([_maxAutoRunsPerHour]).
  /// 2) Refreshes live server queue via `get_work_items` (when MCP connected).
  /// 3) Respects Studio server's 3-working-slot limit.
  /// 4) In `'server_first'` mode, calls `post_work_items_id_start` (0 local tokens!)
  ///    so Studio's native Coordinator / WHY / Fleet workflow drives execution.
  Future<int> runContinuousDriveTick() async {
    if (!_continuousDriveEnabled) return 0;
    if (autoRunsInLastHour >= _maxAutoRunsPerHour) {
      _fleetError =
          'Auto-Drive hourly budget reached ($autoRunsInLastHour/$_maxAutoRunsPerHour). Paused until next window.';
      notifyListeners();
      return 0;
    }

    if (_mcp.isConnected) {
      await refreshWorkItems();
    }

    final serverWorking = _workItems.where((w) => w.state == 'working').length;
    final serverFreeSlots = (3 - serverWorking).clamp(0, 3);
    if (_autoDriveMode == 'server_first') {
      if (!_mcp.isConnected) {
        _fleetError =
            'Sign in to Studio MCP v2 for Server-First Auto-Drive (0 local tokens), or switch mode to Local ACP.';
        notifyListeners();
        return 0;
      }
      if (serverFreeSlots <= 0) return 0;
      final remainingBudget =
          (_maxAutoRunsPerHour - autoRunsInLastHour).clamp(0, serverFreeSlots);
      final candidates = _workItems
          .where((w) => w.state == 'stopped' && !isWorkItemOnCooldown(w.id))
          .take(remainingBudget)
          .toList(growable: false);
      var started = 0;
      for (final item in candidates) {
        if (!_consumeAutoRunBudget()) break;
        final ok = await startWorkItemOnServer(item.id);
        if (ok) started += 1;
      }
      return started;
    }

    // Explicit `'local_acp'` mode — still strictly bounded by cooldown & budget.
    if (!acpConnected || availableWorkSlots <= 0) return 0;
    final budget = (_maxAutoRunsPerHour - autoRunsInLastHour)
        .clamp(0, availableWorkSlots);
    if (budget <= 0) return 0;
    return driveQueuedWorkItemsParallel(
      maxToStart: budget,
      consumeAutoBudget: true,
    );
  }

  /// Reuses AI Kit Studio server's native workflow (`POST /api/work-items/{id}/start`)
  /// at 0 local ACP tokens so the project's Coordinator, confirmed WHY notes,
  /// outputSchema validation, and Fleet router drive the work item.
  Future<bool> startWorkItemOnServer(
    String workItemId, {
    String? prompt,
  }) async {
    final item = _workItems.where((w) => w.id == workItemId).firstOrNull;
    if (item == null) return false;
    if (!_mcp.isConnected) {
      _fleetError = 'Sign in to Studio MCP v2 to start Work Items on Studio Server.';
      notifyListeners();
      return false;
    }
    _fleetBusy = true;
    _fleetError = null;
    notifyListeners();
    try {
      final body = <String, dynamic>{
        'prompt': (prompt != null && prompt.trim().isNotEmpty)
            ? prompt.trim()
            : 'Execute Work Item "${item.title}": ${item.summary}',
      };
      final res = await _mcp.executeOperation(
        config: _mcpConfig,
        toolName: 'post_work_items_id_start',
        arguments: <String, dynamic>{'id': item.id, 'body': body},
      );
      _serverWorkflowCallsCount += 1;
      _markWorkItemCooldown(item.id);
      _lastMcpOutput = res.rawText;
      _appendSystemChatMessage(
        'Started Work Item "${item.title}" on Studio Server (0 local tokens).',
      );
      await refreshWorkItems();
      return !res.isError;
    } catch (e) {
      _fleetError = e.toString();
      return false;
    } finally {
      _fleetBusy = false;
      notifyListeners();
    }
  }

  /// Answers a `needs_input` Work Item directly on Studio Server (`POST /api/work-items/{id}/answer`).
  Future<bool> answerWorkItemOnServer(String workItemId, String answer) async {
    final trimmed = answer.trim();
    if (trimmed.isEmpty) {
      _fleetError = 'Enter an answer in the Work Item card before sending to Server.';
      notifyListeners();
      return false;
    }
    if (!_mcp.isConnected) {
      _fleetError = 'Sign in to Studio MCP v2 to answer Work Items on Studio Server.';
      notifyListeners();
      return false;
    }
    _fleetBusy = true;
    _fleetError = null;
    notifyListeners();
    try {
      final res = await _mcp.executeOperation(
        config: _mcpConfig,
        toolName: 'post_work_items_id_answer',
        arguments: <String, dynamic>{
          'id': workItemId,
          'body': <String, dynamic>{'answer': trimmed},
        },
      );
      _serverWorkflowCallsCount += 1;
      _markWorkItemCooldown(workItemId);
      _lastMcpOutput = res.rawText;
      _appendSystemChatMessage(
        'Answered Work Item `$workItemId` on Studio Server (0 local tokens).',
      );
      await refreshWorkItems();
      return !res.isError;
    } catch (e) {
      _fleetError = e.toString();
      return false;
    } finally {
      _fleetBusy = false;
      notifyListeners();
    }
  }

  /// Resolves a `ready_to_review` Work Item directly on Studio Server (`POST /api/work-items/{id}/resolve`).
  Future<bool> resolveWorkItemOnServer(String workItemId) async {
    if (!_mcp.isConnected) {
      _fleetError = 'Sign in to Studio MCP v2 to resolve Work Items on Studio Server.';
      notifyListeners();
      return false;
    }
    _fleetBusy = true;
    _fleetError = null;
    notifyListeners();
    try {
      final res = await _mcp.executeOperation(
        config: _mcpConfig,
        toolName: 'post_work_items_id_resolve',
        arguments: <String, dynamic>{'id': workItemId},
      );
      _serverWorkflowCallsCount += 1;
      _lastMcpOutput = res.rawText;
      _appendSystemChatMessage(
        'Resolved Work Item `$workItemId` on Studio Server (0 local tokens).',
      );
      await refreshWorkItems();
      return !res.isError;
    } catch (e) {
      _fleetError = e.toString();
      return false;
    } finally {
      _fleetBusy = false;
      notifyListeners();
    }
  }

  /// Reads the Work Item's server Durable Object thread messages (`GET /api/work-items/{id}/messages`)
  /// directly via MCP v2 at 0 local LLM tokens.
  Future<void> inspectWorkItemThreadOnServer(String workItemId) async {
    final item = _workItems.where((w) => w.id == workItemId).firstOrNull;
    if (!_mcp.isConnected) {
      _fleetError = 'Sign in to Studio MCP v2 to inspect server Work Item threads.';
      notifyListeners();
      return;
    }
    _fleetBusy = true;
    _fleetError = null;
    notifyListeners();
    try {
      final res = await _mcp.executeOperation(
        config: _mcpConfig,
        toolName: 'get_work_items_id_messages',
        arguments: <String, dynamic>{'id': workItemId},
      );
      _serverWorkflowCallsCount += 1;
      _lastMcpOutput = res.rawText;
      final preview = res.rawText.length > 600
          ? '${res.rawText.substring(0, 600)}…'
          : res.rawText;
      _appendSystemChatMessage(
        'Server thread for "${item?.title ?? workItemId}" (0 local tokens):\n$preview',
      );
      _selectedTab = 0;
    } catch (e) {
      _fleetError = e.toString();
    } finally {
      _fleetBusy = false;
      notifyListeners();
    }
  }

  /// Handles A2UI button events emitted by dynamic Work Item Drive cards.
  Future<void> handleDriveCardAction(A2uiUserAction action) async {
    handleA2uiUserAction(action);
    final workItemId = action.context['workItemId']?.toString() ?? '';
    if (workItemId.isEmpty) return;

    if (action.name == 'start_work_item_server') {
      await startWorkItemOnServer(workItemId);
    } else if (action.name == 'answer_work_item_server') {
      final answer = action.context['answer']?.toString() ?? '';
      await answerWorkItemOnServer(workItemId, answer);
    } else if (action.name == 'resolve_work_item_server') {
      await resolveWorkItemOnServer(workItemId);
    } else if (action.name == 'inspect_work_item_thread') {
      await inspectWorkItemThreadOnServer(workItemId);
    } else if (action.name == 'drive_work_item_acp') {
      final existingLane = _laneById('wi:$workItemId');
      if (existingLane != null && existingLane.isBusy) {
        _activeLaneId = existingLane.laneId;
        _selectedTab = 0;
        notifyListeners();
        return;
      }
      await driveWorkItemWithAcp(workItemId);
    } else if (action.name == 'dispatch_fleet_task') {
      await dispatchWorkItemToFleet(workItemId);
    }
  }

  /// Launches up to [maxToStart] (defaults to [availableWorkSlots]) queued
  /// (`stopped`) Work Items concurrently across multiplexed ACP lanes,
  /// skipping any items currently running or on cooldown.
  Future<int> driveQueuedWorkItemsParallel({
    int? maxToStart,
    bool consumeAutoBudget = false,
  }) async {
    if (!acpConnected) {
      _fleetError = 'Start your local AGY ACP session first (Chat & A2UI tab).';
      notifyListeners();
      return 0;
    }
    final budget = (maxToStart ?? availableWorkSlots).clamp(0, availableWorkSlots);
    if (budget <= 0) return 0;

    final running = drivingWorkItemIds;
    final candidates = _workItems
        .where(
          (w) =>
              w.state == 'stopped' &&
              !running.contains(w.id) &&
              !isWorkItemOnCooldown(w.id),
        )
        .take(budget)
        .toList(growable: false);

    var started = 0;
    for (final item in candidates) {
      if (consumeAutoBudget && !_consumeAutoRunBudget()) break;
      _markWorkItemCooldown(item.id);
      started += 1;
      unawaited(driveWorkItemWithAcp(item.id, switchToChat: false));
    }
    return started;
  }

  /// Drives a Studio Work Item concurrently on its own dedicated multiplexed
  /// ACP lane (`wi:<workItemId>`). Never triggers an unbounded recursion loop.
  Future<void> driveWorkItemWithAcp(
    String workItemId, {
    bool switchToChat = true,
  }) async {
    final item = _workItems.where((w) => w.id == workItemId).firstOrNull;
    if (item == null) return;

    if (!acpConnected) {
      _fleetError = 'Start your local AGY ACP session first (Chat & A2UI tab).';
      notifyListeners();
      return;
    }

    final laneId = 'wi:${item.id}';
    final existing = _laneById(laneId);
    if (existing != null && existing.isBusy) {
      if (switchToChat) {
        _activeLaneId = laneId;
        _selectedTab = 0;
        notifyListeners();
      }
      return;
    }

    if (availableWorkSlots <= 0) {
      _fleetError =
          'All $_maxConcurrency concurrent ACP slots are busy. Increase Parallel Slots or wait for a lane to finish.';
      notifyListeners();
      return;
    }

    _markWorkItemCooldown(item.id);

    if (existing == null) {
      _lanes.add(
        AcpExecutionLane(
          laneId: laneId,
          title: item.title.length > 28
              ? '${item.title.substring(0, 28)}…'
              : item.title,
          kind: 'work_item',
          workItemId: item.id,
          status: 'running',
        ),
      );
    }

    _fleetError = null;
    if (switchToChat) {
      _activeLaneId = laneId;
      _selectedTab = 0;
    }
    notifyListeners();

    final drivePrompt = '''
Execute Studio Work Item `${item.id}` on lane `$laneId`:
Title: ${item.title} (${item.severity}, ${item.state})
GitHub: ${item.githubUrl ?? 'none'}
Brief: ${item.summary}
Be concise. Reuse attached `aikit-studio` MCP tools (`post_work_items_id_answer`/`resolve` if appropriate). Emit ```a2ui``` only if a human decision is required.
''';

    await sendAcpPrompt(
      'Drive Work Item: ${item.title}',
      wireText: drivePrompt,
      laneId: laneId,
    );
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
    final manifest = _fleet.buildManifest(
      computerName: _fleetComputerName,
      maxConcurrency: _maxConcurrency,
    );
    final hash = _fleet.hashManifest(manifest);

    _fleetHeartbeatTimer?.cancel();
    _fleetHeartbeatTimer = Timer.periodic(
      const Duration(seconds: 45),
      (_) async {
        try {
          final active = activeWorkSlotCount;
          final stale = await _fleet.heartbeat(
            cred: cred,
            manifestHash: hash,
            activeTaskCount: active,
            botStatus: active >= _maxConcurrency ? 'working' : 'idle',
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
    var errorBackoffSeconds = 4;
    while (_fleetClaimLoopActive) {
      try {
        final freeSlots = availableWorkSlots;
        if (!acpConnected || freeSlots <= 0) {
          await Future<void>.delayed(const Duration(seconds: 5));
          continue;
        }
        // Long-poll 20s (matching server byok-fleet-bridge.mjs) to minimize idle traffic.
        final claimed = await _fleet.claimTasks(
          cred: cred,
          maxTasks: freeSlots,
          waitMs: 20000,
        );
        errorBackoffSeconds = 4;
        for (final task in claimed) {
          unawaited(_executeClaimedFleetTask(cred, task));
        }
      } catch (e) {
        if (!_fleetClaimLoopActive) break;
        _fleetError = 'Fleet poll: $e';
        notifyListeners();
        await Future<void>.delayed(Duration(seconds: errorBackoffSeconds));
        errorBackoffSeconds = (errorBackoffSeconds * 2).clamp(4, 30);
      }
    }
  }

  Future<void> _executeClaimedFleetTask(
    FleetCredential cred,
    FleetTask task,
  ) async {
    _fleetTasks.insert(0, task);
    final laneId = 'fleet:${task.taskId}';
    if (_laneById(laneId) == null) {
      final shortId = task.taskId.substring(0, task.taskId.length.clamp(0, 8));
      _lanes.add(
        AcpExecutionLane(
          laneId: laneId,
          title: 'Fleet · $shortId',
          kind: 'fleet_task',
          fleetTaskId: task.taskId,
          status: 'running',
        ),
      );
    }
    notifyListeners();
    try {
      await _fleet.postTaskMessage(
        cred: cred,
        taskId: task.taskId,
        kind: 'progress',
        text:
            '[antigravity-acp] Driving task concurrently on lane `$laneId` (${activeWorkSlotCount + 1}/$_maxConcurrency slots)...',
      );
      await sendAcpPrompt(
        'Fleet Task ${task.taskId}: ${task.toolName}',
        wireText: task.promptText,
        laneId: laneId,
      );
      final lane = _laneById(laneId);
      final reply = (lane != null && lane.messages.isNotEmpty)
          ? lane.messages.last.text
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
        id: 'demo-work-item-doctrine-gate',
        title: '[doctrine] Enforce WHY-first, rules, and automated ratchet gates',
        state: 'stopped',
        severity: 'S1',
        summary:
            'Verify ARCH-01..05, COST-01, UX-01, and PR Doctrine CI gates pass with zero regressions.',
        githubUrl: 'https://github.com/AIKitLLC/aikit-studio-flutter',
      ),
      StudioWorkItemSummary(
        id: 'demo-work-item-fleet-repo',
        title: '[architecture] Extract FleetNodeRepository to drop ARCH-05 ratchet to 0',
        state: 'stopped',
        severity: 'S2',
        summary:
            'Wrap FleetNodeService behind a repository interface so view_models never import data/services directly.',
        githubUrl: 'https://github.com/AIKitLLC/aikit-studio-flutter',
      ),
      StudioWorkItemSummary(
        id: 'demo-work-item-a2ui-polish',
        title: '[ux] Non-friction 1-click OAuth & inline A2UI surface cards',
        state: 'needs_input',
        severity: 'S2',
        summary:
            'Keep 1-click browser PKCE approval and default-on proactive A2UI cards verified across platforms.',
        githubUrl: 'https://github.com/AIKitLLC/aikit-studio-flutter',
      ),
    ];
  }

  Future<void> disconnectAcp() async {
    await _acp.disconnect();
    _pendingPermission = null;
    _acpError = null;
    _acpConnecting = false;
    for (var i = 0; i < _lanes.length; i++) {
      _lanes[i] = _lanes[i].copyWith(
        clearSessionId: true,
        isBusy: false,
        isPrimed: false,
        status: _lanes[i].status == 'running' ? 'idle' : _lanes[i].status,
      );
    }
    notifyListeners();
  }

  Future<void> selectAcpModel(String modelId) async {
    try {
      final sid = activeLane.sessionId ?? _acp.session?.sessionId;
      if (sid != null) {
        await _acp.selectModelForSession(sid, modelId);
        _mutateLane(activeLane.laneId, (l) => l.copyWith(modelId: modelId));
      } else {
        await _acp.selectModel(modelId);
        notifyListeners();
      }
    } catch (e) {
      _acpError = e.toString();
      notifyListeners();
    }
  }

  Future<void> sendAcpPrompt(
    String text, {
    String? wireText,
    String? laneId,
  }) async {
    final trimmed = text.trim();
    final targetLaneId = laneId ?? _activeLaneId;
    final lane = _laneById(targetLaneId);
    if (trimmed.isEmpty || lane == null || lane.isBusy) return;

    _mutateLane(
      targetLaneId,
      (l) => l.copyWith(
        isBusy: true,
        status: 'running',
        clearError: true,
        messages: <AcpChatMessage>[
          ...l.messages,
          AcpChatMessage(
            id: 'usr-${DateTime.now().microsecondsSinceEpoch}',
            role: 'user',
            text: trimmed,
          ),
          AcpChatMessage(
            id: 'ast-${DateTime.now().microsecondsSinceEpoch}',
            role: 'assistant',
            text: '',
            isStreaming: true,
          ),
        ],
      ),
    );

    var succeeded = true;
    String? openedSessionId;
    try {
      final sessionId = await _ensureLaneSession(targetLaneId);
      openedSessionId = sessionId;
      final latestLane = _laneById(targetLaneId) ?? lane;
      var outbound = (wireText ?? trimmed).trim();
      // Skip UI protocol primer on headless Fleet tasks to save input tokens.
      final shouldPrime = _proactiveA2uiEnabled &&
          !latestLane.isPrimed &&
          latestLane.kind != 'fleet_task';
      if (shouldPrime) {
        final primer = AcpProactiveProtocol.buildSessionPrimer(
          mcpConnected: _mcp.isConnected,
          mcpReadOnly: mcpReadOnlySurface,
          autoApproveMcp: _autoApproveMcpPermissions,
          fleetOnline: fleetOnline,
          continuousDrive: _continuousDriveEnabled,
          uiPrefs: _uiPreferences,
        );
        outbound = '$primer\nUser message:\n$outbound';
        _mutateLane(targetLaneId, (l) => l.copyWith(isPrimed: true), notify: false);
      }
      _totalAcpPromptsSent += 1;
      await _acp.promptSession(sessionId, outbound);
    } catch (e) {
      succeeded = false;
      _mutateLane(targetLaneId, (l) => l.copyWith(error: e.toString()), notify: false);
      _appendToLatestAssistant(targetLaneId, '\n[Error: $e]');
    } finally {
      _finalizeLatestAssistant(targetLaneId, failed: !succeeded);
      final latest = _laneById(targetLaneId);
      if (_autoCloseWorkerSessions &&
          latest != null &&
          latest.isWorkerSlot &&
          openedSessionId != null &&
          acpConnected) {
        _mutateLane(
          targetLaneId,
          (l) => l.copyWith(clearSessionId: true, isPrimed: false),
          notify: false,
        );
        unawaited(_acp.closeSession(openedSessionId));
      }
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
      final laneId = _laneIdForSession(update.sessionId);
      switch (update.kind) {
        case AcpUpdateKind.messageChunk:
          _appendToLatestAssistant(laneId, update.text);
          break;
        case AcpUpdateKind.thoughtChunk:
          _appendThoughtToLatestAssistant(laneId, update.text);
          break;
        case AcpUpdateKind.toolCall:
        case AcpUpdateKind.toolCallUpdate:
          _appendToolEventToLatestAssistant(
            laneId,
            '${update.toolTitle} (${update.toolStatus})',
          );
          break;
        case AcpUpdateKind.usageUpdate:
          _mutateLane(
            laneId,
            (l) => l.copyWith(
              tokensUsed: update.tokensUsed,
              tokenWindow: update.tokenWindow,
            ),
            notify: false,
          );
          break;
        case AcpUpdateKind.availableCommands:
        case AcpUpdateKind.unknown:
          break;
      }
      notifyListeners();
    });

    _acpPermSub = _acp.permissionRequests.listen((request) {
      final laneId = _laneIdForSession(request.sessionId);
      if (shouldAutoApprovePermission(request)) {
        final allowId = request.preferredAllowOptionId();
        if (allowId != null) {
          _autoApprovedMcpCount += 1;
          _appendToolEventToLatestAssistant(
            laneId,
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

  AcpExecutionLane? _laneById(String laneId) {
    for (final l in _lanes) {
      if (l.laneId == laneId) return l;
    }
    return null;
  }

  String _laneIdForSession(String sessionId) {
    if (sessionId.isNotEmpty) {
      for (final l in _lanes) {
        if (l.sessionId == sessionId) return l.laneId;
      }
    }
    return _activeLaneId;
  }

  void _mutateLane(
    String laneId,
    AcpExecutionLane Function(AcpExecutionLane) update, {
    bool notify = true,
  }) {
    final idx = _lanes.indexWhere((l) => l.laneId == laneId);
    if (idx < 0) return;
    _lanes[idx] = update(_lanes[idx]);
    if (notify) notifyListeners();
  }

  void _appendToLatestAssistant(String laneId, String chunk) {
    _mutateLane(
      laneId,
      (lane) {
        if (lane.messages.isEmpty || lane.messages.last.role != 'assistant') {
          return lane;
        }
        final next = List<AcpChatMessage>.from(lane.messages);
        next[next.length - 1] =
            next.last.copyWith(text: next.last.text + chunk);
        return lane.copyWith(messages: next);
      },
      notify: false,
    );
  }

  void _appendThoughtToLatestAssistant(String laneId, String chunk) {
    _mutateLane(
      laneId,
      (lane) {
        if (lane.messages.isEmpty || lane.messages.last.role != 'assistant') {
          return lane;
        }
        final next = List<AcpChatMessage>.from(lane.messages);
        next[next.length - 1] =
            next.last.copyWith(thought: next.last.thought + chunk);
        return lane.copyWith(messages: next);
      },
      notify: false,
    );
  }

  void _appendToolEventToLatestAssistant(String laneId, String event) {
    _mutateLane(
      laneId,
      (lane) {
        if (lane.messages.isEmpty || lane.messages.last.role != 'assistant') {
          return lane;
        }
        final next = List<AcpChatMessage>.from(lane.messages);
        next[next.length - 1] = next.last.copyWith(
          toolEvents: <String>[...next.last.toolEvents, event],
        );
        return lane.copyWith(messages: next);
      },
      notify: false,
    );
  }

  void _finalizeLatestAssistant(String laneId, {required bool failed}) {
    _mutateLane(
      laneId,
      (lane) {
        final next = List<AcpChatMessage>.from(lane.messages);
        if (next.isNotEmpty && next.last.role == 'assistant') {
          next[next.length - 1] = next.last.copyWith(isStreaming: false);
        }
        return lane.copyWith(
          messages: next,
          isBusy: false,
          status: failed ? 'failed' : 'completed',
        );
      },
      notify: false,
    );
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
    _mutateLane(
      'main',
      (l) => l.copyWith(
        messages: <AcpChatMessage>[
          AcpChatMessage(
            id: 'ast-welcome-a2ui',
            role: 'assistant',
            text: AcpProactiveProtocol.buildWelcomeDynamicA2uiMessage(
              autoApproveMcp: _autoApproveMcpPermissions,
              uiPrefs: _uiPreferences,
            ),
            toolEvents: const <String>[
              'MCP v2 Full Access (Default ON)',
              'Multi-Session Pool (3 Parallel Slots)',
              'Proactive A2UI Copilot Ready',
            ],
          ),
        ],
      ),
      notify: false,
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
    _continuousDriveTimer?.cancel();
    _acpUpdateSub?.cancel();
    _acpPermSub?.cancel();
    _acp.disconnect();
    super.dispose();
  }
}

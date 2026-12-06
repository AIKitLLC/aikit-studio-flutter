import '../../domain/models/acp_models.dart';
import '../../domain/models/mcp_models.dart';
import '../services/acp_stdio_service.dart';

/// Repository managing an on-device ACP agent (`agy acp --stdio` or other
/// official ACP binary) with concurrent multi-session multiplexing for
/// policy-compliant BYO-Subscription execution.
class LocalAcpRepository {
  LocalAcpRepository({required AcpStdioService service}) : _service = service;

  final AcpStdioService _service;

  AcpAgentInfo? _agentInfo;
  String? _primarySessionId;
  final Map<String, AcpSessionInfo> _sessions = <String, AcpSessionInfo>{};

  bool get isSupported => _service.isSupported;
  bool get isRunning => _service.isRunning;
  AcpAgentInfo? get agentInfo => _agentInfo;
  AcpSessionInfo? get session =>
      _primarySessionId != null ? _sessions[_primarySessionId] : null;
  Map<String, AcpSessionInfo> get sessions =>
      Map<String, AcpSessionInfo>.unmodifiable(_sessions);

  Stream<AcpSessionUpdate> get updates => _service.updates;
  Stream<AcpPermissionRequest> get permissionRequests =>
      _service.permissionRequests;
  Stream<String> get stderrLines => _service.stderrLines;

  /// Builds an ACP `session/new` HTTP MCP server descriptor so `agy acp`
  /// directly inherits the user's authenticated AI Kit Studio `/mcp/v2` access.
  static Map<String, dynamic> buildStudioMcpServer(McpConnectionConfig config) {
    return <String, dynamic>{
      'type': 'http',
      'name': 'aikit-studio',
      'url': config.endpointUrl,
      'headers': <Map<String, String>>[
        if (config.hasToken)
          <String, String>{
            'name': 'Authorization',
            'value': 'Bearer ${config.bearerToken.trim()}',
          },
      ],
    };
  }

  Future<({AcpAgentInfo agent, AcpSessionInfo session})> connect({
    required String executable,
    required String workspacePath,
    List<String> arguments = const <String>['acp', '--stdio'],
    List<Map<String, dynamic>> mcpServers = const <Map<String, dynamic>>[],
    String? modeId,
  }) async {
    final agent = await _service.startAndInitialize(
      executable: executable,
      arguments: arguments,
      workingDirectory: workspacePath,
    );
    final primary = await _service.createSession(
      cwd: workspacePath,
      mcpServers: mcpServers,
    );
    if (modeId != null && modeId.isNotEmpty) {
      await _service.setMode(sessionId: primary.sessionId, modeId: modeId);
    }
    _agentInfo = agent;
    _sessions
      ..clear()
      ..[primary.sessionId] = primary;
    _primarySessionId = primary.sessionId;
    return (agent: agent, session: primary);
  }

  /// Opens an additional concurrent ACP session (`session/new`) multiplexed
  /// over the already-running `agy acp --stdio` process so multiple Work Items
  /// and Fleet tasks can stream and execute simultaneously.
  Future<AcpSessionInfo> openAdditionalSession({
    required String workspacePath,
    List<Map<String, dynamic>> mcpServers = const <Map<String, dynamic>>[],
    String? preferredModelId,
    String? modeId,
  }) async {
    if (!isRunning) {
      throw StateError('ACP process is not running. Connect first.');
    }
    var created = await _service.createSession(
      cwd: workspacePath,
      mcpServers: mcpServers,
    );
    if (modeId != null && modeId.isNotEmpty) {
      await _service.setMode(sessionId: created.sessionId, modeId: modeId);
    }
    if (preferredModelId != null &&
        preferredModelId.isNotEmpty &&
        preferredModelId != created.currentModelId) {
      try {
        await _service.setModel(
          sessionId: created.sessionId,
          modelId: preferredModelId,
        );
        created = AcpSessionInfo(
          sessionId: created.sessionId,
          availableModels: created.availableModels,
          currentModelId: preferredModelId,
        );
      } catch (_) {}
    }
    _sessions[created.sessionId] = created;
    return created;
  }

  Future<Map<String, dynamic>> prompt(String text) async {
    final active = session;
    if (active == null) {
      throw StateError('No active ACP session. Connect to an ACP binary first.');
    }
    return promptSession(active.sessionId, text);
  }

  Future<Map<String, dynamic>> promptSession(
    String sessionId,
    String text,
  ) async {
    if (!isRunning) {
      throw StateError('ACP process is not running.');
    }
    return _service.sendPrompt(sessionId: sessionId, text: text);
  }

  Future<void> selectModel(String modelId) async {
    final active = session;
    if (active == null) return;
    await selectModelForSession(active.sessionId, modelId);
  }

  Future<void> selectModelForSession(String sessionId, String modelId) async {
    final existing = _sessions[sessionId];
    await _service.setModel(sessionId: sessionId, modelId: modelId);
    if (existing != null) {
      _sessions[sessionId] = AcpSessionInfo(
        sessionId: existing.sessionId,
        availableModels: existing.availableModels,
        currentModelId: modelId,
      );
    }
  }

  Future<void> setModeForSession(String sessionId, String modeId) {
    return _service.setMode(sessionId: sessionId, modeId: modeId);
  }

  Future<void> cancel() async {
    final active = session;
    if (active == null) return;
    await cancelSessionById(active.sessionId);
  }

  Future<void> cancelSessionById(String sessionId) async {
    await _service.cancelSession(sessionId);
  }

  Future<void> closeSession(String sessionId) async {
    _sessions.remove(sessionId);
    if (_primarySessionId == sessionId) {
      _primarySessionId = _sessions.keys.isNotEmpty ? _sessions.keys.first : null;
    }
    await _service.closeSession(sessionId);
  }

  Future<void> respondPermission({
    required Object rpcId,
    required String optionId,
  }) {
    return _service.respondPermission(rpcId: rpcId, optionId: optionId);
  }

  Future<void> disconnect() async {
    _agentInfo = null;
    _primarySessionId = null;
    _sessions.clear();
    await _service.stop();
  }
}

import '../../domain/models/acp_models.dart';
import '../../domain/models/mcp_models.dart';
import '../services/acp_stdio_service.dart';

/// Repository managing an on-device ACP agent (`agy acp --stdio` or other
/// official ACP binary) for policy-compliant BYO-Subscription execution.
class LocalAcpRepository {
  LocalAcpRepository({required AcpStdioService service}) : _service = service;

  final AcpStdioService _service;

  AcpAgentInfo? _agentInfo;
  AcpSessionInfo? _session;

  bool get isSupported => _service.isSupported;
  bool get isRunning => _service.isRunning;
  AcpAgentInfo? get agentInfo => _agentInfo;
  AcpSessionInfo? get session => _session;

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
  }) async {
    final agent = await _service.startAndInitialize(
      executable: executable,
      arguments: arguments,
      workingDirectory: workspacePath,
    );
    final session = await _service.createSession(
      cwd: workspacePath,
      mcpServers: mcpServers,
    );
    _agentInfo = agent;
    _session = session;
    return (agent: agent, session: session);
  }

  Future<Map<String, dynamic>> prompt(String text) async {
    final active = _session;
    if (active == null) {
      throw StateError('No active ACP session. Connect to an ACP binary first.');
    }
    return _service.sendPrompt(sessionId: active.sessionId, text: text);
  }

  Future<void> selectModel(String modelId) async {
    final active = _session;
    if (active == null) return;
    await _service.setModel(sessionId: active.sessionId, modelId: modelId);
    _session = AcpSessionInfo(
      sessionId: active.sessionId,
      availableModels: active.availableModels,
      currentModelId: modelId,
    );
  }

  Future<void> cancel() async {
    final active = _session;
    if (active == null) return;
    await _service.cancelSession(active.sessionId);
  }

  Future<void> respondPermission({
    required Object rpcId,
    required String optionId,
  }) {
    return _service.respondPermission(rpcId: rpcId, optionId: optionId);
  }

  Future<void> disconnect() async {
    _agentInfo = null;
    _session = null;
    await _service.stop();
  }
}

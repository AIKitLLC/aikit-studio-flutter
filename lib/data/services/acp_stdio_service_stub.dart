import 'dart:async';

import '../../domain/models/acp_models.dart';

/// Web/non-IO stub for [AcpStdioService]. Local ACP binaries require desktop IO.
class AcpStdioService {
  bool get isSupported => false;
  bool get isRunning => false;

  Stream<AcpSessionUpdate> get updates => const Stream<AcpSessionUpdate>.empty();
  Stream<AcpPermissionRequest> get permissionRequests =>
      const Stream<AcpPermissionRequest>.empty();
  Stream<String> get stderrLines => const Stream<String>.empty();

  Future<AcpAgentInfo> startAndInitialize({
    required String executable,
    List<String> arguments = const <String>['acp', '--stdio'],
    String? workingDirectory,
  }) async {
    throw UnsupportedError(
      'Local ACP stdio binaries are only supported on desktop platforms (macOS, Linux, Windows).',
    );
  }

  Future<AcpSessionInfo> createSession({
    required String cwd,
    List<Map<String, dynamic>> mcpServers = const <Map<String, dynamic>>[],
  }) async {
    throw UnsupportedError('ACP stdio is not supported on this platform.');
  }

  Future<Map<String, dynamic>> sendPrompt({
    required String sessionId,
    required String text,
  }) async {
    throw UnsupportedError('ACP stdio is not supported on this platform.');
  }

  Future<void> setModel({
    required String sessionId,
    required String modelId,
  }) async {}

  Future<void> setMode({
    required String sessionId,
    required String modeId,
  }) async {}

  Future<void> closeSession(String sessionId) async {}

  Future<void> cancelSession(String sessionId) async {}

  Future<void> respondPermission({
    required Object rpcId,
    required String optionId,
  }) async {}

  Future<void> stop() async {}
}

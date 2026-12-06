import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../domain/models/acp_models.dart';

/// Native Desktop (`dart:io`) ACP JSON-RPC 2.0 client over `stdio`.
///
/// Spawns an official signed ACP binary (such as Google's `agy acp --stdio`)
/// so the user's local subscription (Google AI Pro/Ultra, Claude Code, Codex)
/// runs strictly on-device without ever exporting or spoofing OAuth tokens.
class AcpStdioService {
  Process? _process;
  int _nextId = 1;
  final Map<int, Completer<Map<String, dynamic>>> _pending =
      <int, Completer<Map<String, dynamic>>>{};

  final StreamController<AcpSessionUpdate> _updatesController =
      StreamController<AcpSessionUpdate>.broadcast();
  final StreamController<AcpPermissionRequest> _permissionsController =
      StreamController<AcpPermissionRequest>.broadcast();
  final StreamController<String> _stderrController =
      StreamController<String>.broadcast();

  bool get isSupported =>
      Platform.isMacOS || Platform.isLinux || Platform.isWindows;

  bool get isRunning => _process != null;

  Stream<AcpSessionUpdate> get updates => _updatesController.stream;
  Stream<AcpPermissionRequest> get permissionRequests =>
      _permissionsController.stream;
  Stream<String> get stderrLines => _stderrController.stream;

  /// Resolves common PATH locations on macOS/Linux (e.g. `~/.local/bin/agy`,
  /// `/opt/homebrew/bin`) because GUI desktop apps inherit a minimal PATH.
  static String resolveExecutable(String input) {
    final trimmed = input.trim();
    if (trimmed.contains('/') || trimmed.contains('\\')) return trimmed;
    final home = Platform.environment['HOME'] ?? '';
    final candidates = <String>[
      if (home.isNotEmpty) '$home/.local/bin/$trimmed',
      '/opt/homebrew/bin/$trimmed',
      '/usr/local/bin/$trimmed',
      '/usr/bin/$trimmed',
    ];
    for (final path in candidates) {
      if (File(path).existsSync()) return path;
    }
    return trimmed;
  }

  Future<AcpAgentInfo> startAndInitialize({
    required String executable,
    List<String> arguments = const <String>['acp', '--stdio'],
    String? workingDirectory,
  }) async {
    await stop();
    final resolved = resolveExecutable(executable);
    final home = Platform.environment['HOME'] ?? '';
    final basePath = Platform.environment['PATH'] ?? '/usr/bin:/bin';
    final enrichedPath = <String>[
      if (home.isNotEmpty) '$home/.local/bin',
      '/opt/homebrew/bin',
      '/usr/local/bin',
      basePath,
    ].join(Platform.isWindows ? ';' : ':');

    final proc = await Process.start(
      resolved,
      arguments,
      workingDirectory: workingDirectory,
      environment: <String, String>{
        ...Platform.environment,
        'PATH': enrichedPath,
      },
    );
    _process = proc;

    proc.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          _handleStdoutLine,
          onDone: _handleProcessExit,
        );

    proc.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      if (line.trim().isNotEmpty && !_stderrController.isClosed) {
        _stderrController.add(line);
      }
    });

    final initResult = await _sendRequest(
      'initialize',
      <String, dynamic>{
        'protocolVersion': 1,
        'clientCapabilities': const <String, dynamic>{},
        'clientInfo': const <String, dynamic>{
          'name': 'aikit-studio-flutter',
          'version': '0.1.0',
        },
      },
      timeout: const Duration(seconds: 20),
    );
    return AcpAgentInfo.fromInitializeResult(initResult);
  }

  Future<AcpSessionInfo> createSession({
    required String cwd,
    List<Map<String, dynamic>> mcpServers = const <Map<String, dynamic>>[],
  }) async {
    final result = await _sendRequest(
      'session/new',
      <String, dynamic>{
        'cwd': cwd,
        'mcpServers': mcpServers,
      },
      timeout: const Duration(seconds: 20),
    );
    return AcpSessionInfo.fromNewSessionResult(result);
  }

  Future<Map<String, dynamic>> sendPrompt({
    required String sessionId,
    required String text,
  }) async {
    return _sendRequest(
      'session/prompt',
      <String, dynamic>{
        'sessionId': sessionId,
        'prompt': <Map<String, dynamic>>[
          <String, dynamic>{'type': 'text', 'text': text},
        ],
      },
      timeout: const Duration(minutes: 5),
    );
  }

  Future<void> setModel({
    required String sessionId,
    required String modelId,
  }) async {
    await _sendRequest(
      'session/set_model',
      <String, dynamic>{
        'sessionId': sessionId,
        'modelId': modelId,
      },
      timeout: const Duration(seconds: 15),
    );
  }

  /// Sets the ACP execution mode (e.g. `auto`, `accept-edits`, `default`).
  /// Best-effort: ignored if the connected ACP binary does not support modes.
  Future<void> setMode({
    required String sessionId,
    required String modeId,
  }) async {
    try {
      await _sendRequest(
        'session/set_mode',
        <String, dynamic>{
          'sessionId': sessionId,
          'modeId': modeId,
        },
        timeout: const Duration(seconds: 10),
      );
    } catch (_) {
      // Non-fatal on ACP binaries that omit session/set_mode.
    }
  }

  /// Releases a multiplexed ACP session on the running binary.
  Future<void> closeSession(String sessionId) async {
    try {
      await _sendRequest(
        'session/close',
        <String, dynamic>{'sessionId': sessionId},
        timeout: const Duration(seconds: 10),
      );
    } catch (_) {
      // Ignore if already closed or unsupported.
    }
  }

  Future<void> cancelSession(String sessionId) async {
    _writeLine(<String, dynamic>{
      'jsonrpc': '2.0',
      'method': 'session/cancel',
      'params': <String, dynamic>{'sessionId': sessionId},
    });
  }

  Future<void> respondPermission({
    required Object rpcId,
    required String optionId,
  }) async {
    _writeLine(<String, dynamic>{
      'jsonrpc': '2.0',
      'id': rpcId,
      'result': <String, dynamic>{
        'outcome': <String, dynamic>{
          'outcome': 'selected',
          'optionId': optionId,
        },
      },
    });
  }

  Future<void> stop() async {
    final proc = _process;
    _process = null;
    if (proc != null) {
      proc.kill();
    }
    for (final completer in _pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(StateError('ACP process stopped.'));
      }
    }
    _pending.clear();
  }

  Future<Map<String, dynamic>> _sendRequest(
    String method,
    Map<String, dynamic> params, {
    required Duration timeout,
  }) async {
    if (_process == null) {
      throw StateError('ACP process is not running.');
    }
    final id = _nextId++;
    final completer = Completer<Map<String, dynamic>>();
    _pending[id] = completer;

    _writeLine(<String, dynamic>{
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      'params': params,
    });

    try {
      return await completer.future.timeout(timeout);
    } finally {
      _pending.remove(id);
    }
  }

  void _writeLine(Map<String, dynamic> message) {
    final proc = _process;
    if (proc == null) return;
    proc.stdin.writeln(jsonEncode(message));
  }

  void _handleStdoutLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || !trimmed.startsWith('{')) return;
    final dynamic decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      return;
    }
    if (decoded is! Map) return;
    final msg = Map<String, dynamic>.from(decoded);

    // 1. JSON-RPC response to one of our requests
    if (msg.containsKey('id') && !msg.containsKey('method')) {
      final rawId = msg['id'];
      final intId = rawId is int ? rawId : int.tryParse(rawId.toString());
      final completer = intId != null ? _pending.remove(intId) : null;
      if (completer != null && !completer.isCompleted) {
        if (msg['error'] is Map) {
          final err = Map<String, dynamic>.from(msg['error'] as Map);
          completer.completeError(
            StateError(
              'ACP error ${err['code'] ?? ''}: ${err['message'] ?? 'Unknown'}',
            ),
          );
        } else {
          final res = msg['result'];
          completer.complete(
            res is Map
                ? Map<String, dynamic>.from(res)
                : <String, dynamic>{'value': res},
          );
        }
      }
      return;
    }

    final method = msg['method']?.toString() ?? '';
    final params = msg['params'] is Map
        ? Map<String, dynamic>.from(msg['params'] as Map)
        : const <String, dynamic>{};

    // 2. Streaming session/update notification
    if (method == 'session/update' && !_updatesController.isClosed) {
      _updatesController.add(AcpSessionUpdate.fromNotificationParams(params));
      return;
    }

    // 3. Server-to-client permission prompt (surfaced via A2UI approval card)
    if (method == 'session/request_permission' &&
        msg.containsKey('id') &&
        !_permissionsController.isClosed) {
      final toolCall = params['toolCall'] is Map
          ? Map<String, dynamic>.from(params['toolCall'] as Map)
          : const <String, dynamic>{};
      final rawOptions = params['options'];
      final options = rawOptions is List
          ? rawOptions
              .whereType<Map>()
              .map(
                (o) => AcpPermissionOption(
                  optionId: (o['optionId'] ?? o['id'] ?? '').toString(),
                  name: (o['name'] ?? o['optionId'] ?? o['id'] ?? '').toString(),
                  kind: (o['kind'] ?? 'allow_once').toString(),
                ),
              )
              .toList(growable: false)
          : const <AcpPermissionOption>[];

      final title = (toolCall['title'] ?? 'Tool permission request').toString();
      final toolKind = (toolCall['kind'] ?? '').toString();
      final fingerprint =
          '${title.toLowerCase()} ${toolKind.toLowerCase()} ${jsonEncode(toolCall).toLowerCase()}';
      final isMcpTool = toolKind.toLowerCase() == 'mcp' ||
          fingerprint.contains('mcp') ||
          fingerprint.contains('aikit-studio') ||
          fingerprint.contains('studio_search') ||
          fingerprint.contains('studio_execute') ||
          fingerprint.contains('studio_get_started');

      _permissionsController.add(
        AcpPermissionRequest(
          rpcId: msg['id']!,
          sessionId: (params['sessionId'] ?? '').toString(),
          title: title,
          options: options,
          toolKind: toolKind,
          isMcpTool: isMcpTool,
        ),
      );
    }
  }

  void _handleProcessExit() {
    _process = null;
    for (final completer in _pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(StateError('ACP process exited unexpectedly.'));
      }
    }
    _pending.clear();
  }
}

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../../domain/models/fleet_models.dart';

/// Native Desktop Fleet Computer client (`/api/fleet/*`) allowing AI Kit Studio
/// (Web, Schedules, Coordinator, Telegram) to push and drive tasks 2-way on this
/// machine using the local `agy acp` session (BYO-Subscription compliant per ADR-016).
class FleetNodeService {
  FleetNodeService({
    http.Client? httpClient,
    String? storageFilePath,
  })  : _http = httpClient ?? http.Client(),
        _storageFilePath = storageFilePath;

  static const String clientVersion = '0.2.0';
  static const String mcpProtocolVersion = '2026-07-28';
  static const String botKey = 'antigravity-acp';

  final http.Client _http;
  final String? _storageFilePath;

  bool get isSupported =>
      Platform.isMacOS || Platform.isLinux || Platform.isWindows;

  /// Builds a valid Studio `FleetManifest` declaring this Flutter Desktop app
  /// and its on-device `antigravity-acp` Bot (capabilities: `computer.use`,
  /// `code.write`, `code.review`, `a2ui.render`).
  Map<String, dynamic> buildManifest({
    required String computerName,
    int maxConcurrency = 2,
  }) {
    Map<String, dynamic> makeDiscover(
      String name,
      String version, [
      Map<String, dynamic>? fleetMeta,
    ]) {
      return <String, dynamic>{
        'supportedVersions': <String>[mcpProtocolVersion],
        'capabilities': <String, dynamic>{'tools': const <String, dynamic>{}},
        '_meta': <String, dynamic>{
          'io.modelcontextprotocol/serverInfo': <String, dynamic>{
            'name': name,
            'version': version,
          },
          'net.ai-kit/fleet': ?fleetMeta,
        },
      };
    }

    Map<String, dynamic> makeTool(
      String name,
      String capability,
      String description, {
      bool destructive = false,
      bool readOnly = false,
    }) {
      return <String, dynamic>{
        'name': name,
        'description': description,
        'inputSchema': const <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'prompt': <String, dynamic>{
              'type': 'string',
              'description': 'Goal, instructions, and acceptance criteria.',
            },
            'workdir': <String, dynamic>{
              'type': 'string',
              'description': 'Optional working directory.',
            },
          },
          'required': <String>['prompt'],
        },
        'annotations': <String, dynamic>{
          'destructiveHint': destructive,
          'readOnlyHint': readOnly,
        },
        '_meta': <String, dynamic>{
          'net.ai-kit/fleet': <String, dynamic>{'capability': capability},
        },
      };
    }

    return <String, dynamic>{
      'computer': <String, dynamic>{
        'kind': 'desktop',
        'name': computerName,
        'clientVersion': clientVersion,
        'maxConcurrency': maxConcurrency,
        'discover': makeDiscover(
          'aikit-studio-flutter',
          clientVersion,
          <String, dynamic>{
            'os': Platform.operatingSystem,
            'arch': Platform.version.contains('arm64') ? 'arm64' : 'x64',
            'labels': const <String, String>{
              'mode': 'flutter-acp-desktop',
              'ui': 'a2ui+agul',
            },
          },
        ),
        'tools': const <dynamic>[],
      },
      'bots': <Map<String, dynamic>>[
        <String, dynamic>{
          'key': botKey,
          'name': 'Antigravity ACP (Flutter Desktop)',
          'protocol': 'cli',
          'discover': makeDiscover('antigravity-acp', clientVersion),
          'tools': <Map<String, dynamic>>[
            makeTool(
              'computer.use',
              'computer.use',
              'Execute local workspace tasks via signed `agy acp --stdio` with live A2UI approval cards.',
              destructive: true,
            ),
            makeTool(
              'code.write',
              'code.write',
              'Implement, test, and verify code changes locally via `agy acp`.',
              destructive: true,
            ),
            makeTool(
              'code.review',
              'code.review',
              'Inspect PRs and codebase diffs locally via `agy acp`.',
              readOnly: true,
            ),
            makeTool(
              'a2ui.render',
              'a2ui.render',
              'Render dynamic A2UI v0.8 / AGUL surfaces directly in the user desktop app.',
              readOnly: true,
            ),
          ],
        },
      ],
    };
  }

  /// Canonical JSON SHA-256 hash matching `byok-fleet-bridge.mjs`.
  String hashManifest(Map<String, dynamic> manifest) {
    final canonical = _canonicalJson(manifest);
    final digest = sha256.convert(utf8.encode(canonical)).toString();
    return 'sha256:$digest';
  }

  /// Enrolls this Flutter Desktop app using a one-time enrollment code from Studio.
  Future<FleetCredential> enroll({
    required String studioUrl,
    required String code,
    required String computerName,
    String? organizationId,
  }) async {
    final base = _cleanBase(studioUrl);
    final manifest = buildManifest(computerName: computerName);
    final json = await _post(
      '$base/api/fleet/enroll',
      body: <String, dynamic>{'code': code.trim(), 'manifest': manifest},
    );
    final credential = (json['credential'] ?? '').toString();
    final computer = json['computer'] is Map
        ? Map<String, dynamic>.from(json['computer'] as Map)
        : const <String, dynamic>{};
    final computerId = (computer['publicId'] ?? '').toString();
    if (credential.isEmpty || computerId.isEmpty) {
      throw StateError('Fleet enroll response missing credential or computerId.');
    }
    final saved = FleetCredential(
      studioUrl: base,
      computerId: computerId,
      credential: credential,
      organizationId: organizationId,
    );
    await saveCredential(saved);
    return saved;
  }

  Future<void> syncManifest(
    FleetCredential cred,
    Map<String, dynamic> manifest,
  ) async {
    await _post(
      '${_cleanBase(cred.studioUrl)}/api/fleet/computers/manifest',
      token: cred.credential,
      body: manifest,
    );
  }

  /// Sends Computer heartbeat; returns `true` if Studio reports `manifestStale`.
  Future<bool> heartbeat({
    required FleetCredential cred,
    required String manifestHash,
    required int activeTaskCount,
    required String botStatus,
  }) async {
    final res = await _post(
      '${_cleanBase(cred.studioUrl)}/api/fleet/computers/heartbeat',
      token: cred.credential,
      body: <String, dynamic>{
        'manifestHash': manifestHash,
        'activeTaskCount': activeTaskCount,
        'bots': <Map<String, String>>[
          <String, String>{'key': botKey, 'status': botStatus},
        ],
      },
    );
    return res['manifestStale'] == true;
  }

  Future<List<FleetTask>> claimTasks({
    required FleetCredential cred,
    int maxTasks = 1,
    int waitMs = 10000,
  }) async {
    final res = await _post(
      '${_cleanBase(cred.studioUrl)}/api/fleet/computers/claim',
      token: cred.credential,
      body: <String, dynamic>{'maxTasks': maxTasks, 'waitMs': waitMs},
    );
    final raw = res['tasks'];
    if (raw is! List) return const <FleetTask>[];
    return raw
        .whereType<Map>()
        .map((e) => FleetTask.fromClaimJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  Future<void> postTaskMessage({
    required FleetCredential cred,
    required String taskId,
    required String kind,
    required String text,
  }) async {
    await _post(
      '${_cleanBase(cred.studioUrl)}/api/fleet/computers/tasks/$taskId/messages',
      token: cred.credential,
      body: <String, dynamic>{
        'role': 'assistant',
        'kind': kind,
        'text': text.length > 7500 ? text.substring(text.length - 7500) : text,
      },
    );
  }

  Future<void> reportTask({
    required FleetCredential cred,
    required String taskId,
    required bool success,
    required String outputText,
    String? errorCode,
  }) async {
    await _post(
      '${_cleanBase(cred.studioUrl)}/api/fleet/computers/tasks/$taskId/report',
      token: cred.credential,
      body: <String, dynamic>{
        'status': success ? 'completed' : 'failed',
        if (!success && errorCode != null) 'errorCode': errorCode,
        'result': <String, dynamic>{
          'content': <Map<String, String>>[
            <String, String>{'type': 'text', 'text': outputText},
          ],
          'isError': !success,
        },
      },
    );
  }

  Future<void> saveCredential(FleetCredential cred) async {
    final file = File(_storagePath());
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(cred.toJson()),
    );
    if (!Platform.isWindows) {
      try {
        await Process.run('chmod', <String>['600', file.path]);
      } catch (_) {}
    }
  }

  Future<FleetCredential?> loadSavedCredential(String studioUrl) async {
    final file = File(_storagePath());
    if (!await file.exists()) return null;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      final cred = FleetCredential.fromJson(Map<String, dynamic>.from(decoded));
      if (cred.credential.isEmpty ||
          _cleanBase(cred.studioUrl) != _cleanBase(studioUrl)) {
        return null;
      }
      return cred;
    } catch (_) {
      return null;
    }
  }

  Future<void> clearSavedCredential() async {
    final file = File(_storagePath());
    if (await file.exists()) await file.delete();
  }

  Future<Map<String, dynamic>> _post(
    String url, {
    String? token,
    required Map<String, dynamic> body,
  }) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
    final resp = await _http.post(
      Uri.parse(url),
      headers: headers,
      body: jsonEncode(body),
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw StateError('Fleet HTTP ${resp.statusCode}: ${resp.body}');
    }
    if (resp.body.trim().isEmpty) return const <String, dynamic>{};
    final decoded = jsonDecode(resp.body);
    return decoded is Map
        ? Map<String, dynamic>.from(decoded)
        : <String, dynamic>{'value': decoded};
  }

  String _storagePath() {
    if (_storageFilePath != null && _storageFilePath.isNotEmpty) {
      return _storageFilePath;
    }
    final home = Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    return '$home/.aikit-studio-flutter-fleet.json';
  }

  static String _cleanBase(String url) {
    final uri = Uri.tryParse(url);
    if (uri != null && uri.hasScheme) {
      return '${uri.scheme}://${uri.authority}';
    }
    return url.replaceAll(RegExp(r'/+$'), '');
  }

  static String _canonicalJson(Object? value) {
    if (value == null || value is num || value is bool || value is String) {
      return jsonEncode(value);
    }
    if (value is List) {
      return '[${value.map(_canonicalJson).join(',')}]';
    }
    if (value is Map) {
      final keys = value.keys.map((k) => k.toString()).toList()..sort();
      return '{${keys.map((k) => '${jsonEncode(k)}:${_canonicalJson(value[k])}').join(',')}}';
    }
    return jsonEncode(value.toString());
  }
}

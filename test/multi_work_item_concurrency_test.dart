import 'dart:async';

import 'package:aikit_studio_flutter/data/repositories/local_acp_repository.dart';
import 'package:aikit_studio_flutter/data/repositories/studio_mcp_repository.dart';
import 'package:aikit_studio_flutter/data/services/acp_stdio_service.dart';
import 'package:aikit_studio_flutter/data/services/mcp_http_service.dart';
import 'package:aikit_studio_flutter/domain/models/a2ui_models.dart';
import 'package:aikit_studio_flutter/domain/models/acp_models.dart';
import 'package:aikit_studio_flutter/ui/features/studio/view_models/studio_shell_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeMultiSessionAcpService extends AcpStdioService {
  final StreamController<AcpSessionUpdate> _updates =
      StreamController<AcpSessionUpdate>.broadcast();
  final StreamController<AcpPermissionRequest> _perms =
      StreamController<AcpPermissionRequest>.broadcast();

  bool _running = false;
  int _sessionCounter = 0;

  final Map<String, Completer<Map<String, dynamic>>> activePrompts =
      <String, Completer<Map<String, dynamic>>>{};
  final List<String> closedSessions = <String>[];
  final List<String> setModes = <String>[];
  final List<String> setModels = <String>[];
  final List<({Object rpcId, String optionId})> permissionReplies =
      <({Object rpcId, String optionId})>[];

  @override
  bool get isSupported => true;

  @override
  bool get isRunning => _running;

  @override
  Stream<AcpSessionUpdate> get updates => _updates.stream;

  @override
  Stream<AcpPermissionRequest> get permissionRequests => _perms.stream;

  @override
  Future<AcpAgentInfo> startAndInitialize({
    required String executable,
    List<String> arguments = const <String>['acp', '--stdio'],
    String? workingDirectory,
  }) async {
    _running = true;
    return const AcpAgentInfo(
      name: 'Fake AGY ACP',
      version: '1.5.15',
      protocolVersion: 1,
    );
  }

  @override
  Future<AcpSessionInfo> createSession({
    required String cwd,
    List<Map<String, dynamic>> mcpServers = const <Map<String, dynamic>>[],
  }) async {
    _sessionCounter += 1;
    return AcpSessionInfo(
      sessionId: 'sess-$_sessionCounter',
      availableModels: const <AcpModelInfo>[
        AcpModelInfo(modelId: 'gemini-4-neon-high', name: 'Gemini 4 Neon High'),
        AcpModelInfo(
          modelId: 'gemini-4-neon-medium',
          name: 'Gemini 4 Neon Medium',
        ),
      ],
      currentModelId: 'gemini-4-neon-high',
    );
  }

  @override
  Future<void> setModel({
    required String sessionId,
    required String modelId,
  }) async {
    setModels.add('$sessionId:$modelId');
  }

  @override
  Future<void> setMode({
    required String sessionId,
    required String modeId,
  }) async {
    setModes.add('$sessionId:$modeId');
  }

  @override
  Future<Map<String, dynamic>> sendPrompt({
    required String sessionId,
    required String text,
  }) {
    final c = Completer<Map<String, dynamic>>();
    activePrompts[sessionId] = c;
    return c.future;
  }

  @override
  Future<void> respondPermission({
    required Object rpcId,
    required String optionId,
  }) async {
    permissionReplies.add((rpcId: rpcId, optionId: optionId));
  }

  @override
  Future<void> closeSession(String sessionId) async {
    closedSessions.add(sessionId);
  }

  @override
  Future<void> stop() async {
    _running = false;
  }

  void emitChunk(String sessionId, String text) {
    _updates.add(
      AcpSessionUpdate(
        sessionId: sessionId,
        kind: AcpUpdateKind.messageChunk,
        text: text,
      ),
    );
  }

  void emitPermission(String sessionId, Object rpcId, String title) {
    _perms.add(
      AcpPermissionRequest(
        rpcId: rpcId,
        sessionId: sessionId,
        title: title,
        options: const <AcpPermissionOption>[
          AcpPermissionOption(
            optionId: 'allow-always',
            name: 'Allow always',
            kind: 'allow_always',
          ),
        ],
      ),
    );
  }

  void completePrompt(String sessionId) {
    activePrompts.remove(sessionId)?.complete(const <String, dynamic>{'ok': true});
  }

  Future<void> disposeFake() async {
    await _updates.close();
    await _perms.close();
  }
}

void main() {
  test(
      'drives multiple Work Items concurrently with lighter worker models, auto-close, cooldowns, and zero-token local A2UI config',
      () async {
    final fakeAcp = _FakeMultiSessionAcpService();
    final vm = StudioShellViewModel(
      mcpRepository: StudioMcpRepository(service: McpHttpService()),
      acpRepository: LocalAcpRepository(service: fakeAcp),
    );
    addTearDown(() async {
      vm.dispose();
      await fakeAcp.disposeFake();
    });

    // Defaults favor server-first workflow & bounded usage
    expect(vm.autoDriveMode, 'server_first');
    expect(vm.maxAutoRunsPerHour, 6);
    expect(vm.autoCloseWorkerSessions, isTrue);

    // Connect primary ACP session (sess-1 bound to 'main' with mode='auto')
    await vm.connectAcp();
    expect(vm.acpConnected, isTrue);
    expect(vm.maxConcurrency, 3);
    expect(vm.availableWorkSlots, 3);
    expect(fakeAcp.setModes, contains('sess-1:auto'));

    // Launch all queued ('stopped') sample work items concurrently in parallel
    final started = await vm.driveQueuedWorkItemsParallel();
    expect(started, 2); // 2 'stopped' items in sample queue
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(vm.activeWorkSlotCount, 2);
    expect(vm.availableWorkSlots, 1);
    expect(vm.drivingWorkItemIds, hasLength(2));
    expect(fakeAcp.activePrompts.keys.toSet(), <String>{'sess-2', 'sess-3'});
    // Background worker lanes prefer lighter medium model instead of high
    expect(fakeAcp.setModels, contains('sess-2:gemini-4-neon-medium'));
    expect(fakeAcp.setModels, contains('sess-3:gemini-4-neon-medium'));

    // Stream interleaved chunks + permission on BOTH sessions simultaneously
    fakeAcp.emitChunk('sess-2', 'Lane A progress...');
    fakeAcp.emitChunk('sess-3', 'Lane B progress...');
    fakeAcp.emitPermission('sess-2', 901, 'Edit lib/main.dart');
    await Future<void>.delayed(const Duration(milliseconds: 20));

    // Verify permission auto-approved and routed ONLY to sess-2's lane
    expect(fakeAcp.permissionReplies, hasLength(1));
    expect(fakeAcp.permissionReplies.single.optionId, 'allow-always');

    final lane2 = vm.lanes.firstWhere((l) => l.sessionId == 'sess-2');
    final lane3 = vm.lanes.firstWhere((l) => l.sessionId == 'sess-3');
    expect(lane2.messages.last.text, 'Lane A progress...');
    expect(lane3.messages.last.text, 'Lane B progress...');
    expect(
      lane2.messages.last.toolEvents,
      contains('✓ Auto-Approved: Edit lib/main.dart'),
    );
    expect(lane3.messages.last.toolEvents, isEmpty);

    // Complete both prompts independently -> worker sessions auto-close!
    fakeAcp.completePrompt('sess-2');
    fakeAcp.completePrompt('sess-3');
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(vm.activeWorkSlotCount, 0);
    expect(vm.availableWorkSlots, 3);
    expect(vm.totalAcpPromptsSent, 2);
    expect(fakeAcp.closedSessions, containsAll(<String>['sess-2', 'sess-3']));

    // Re-running parallel drive immediately skips items on 15m cooldown (0 waste!)
    final secondBatch = await vm.driveQueuedWorkItemsParallel();
    expect(secondBatch, 0);
    expect(vm.totalAcpPromptsSent, 2);

    // Create and close an extra Copilot thread cleanly
    final extra = await vm.createCopilotLane(title: 'Ops Audit');
    expect(extra.sessionId, 'sess-4');
    expect(vm.activeLaneId, extra.laneId);
    await vm.closeLane(extra.laneId);
    expect(fakeAcp.closedSessions, contains('sess-4'));
    expect(vm.activeLaneId, 'main');

    // Live A2UI apply_app_config & apply_ui_theme apply locally at ZERO tokens
    final turnsBeforeConfig = vm.totalAcpPromptsSent;
    await vm.handleInlineA2uiActionInChat(
      A2uiUserAction(
        name: 'apply_app_config',
        surfaceId: 'cfg-pool',
        sourceComponentId: 'btn',
        timestamp: DateTime.utc(2026, 12, 6),
        context: const <String, dynamic>{
          'maxConcurrency': 5,
          'maxAutoRunsPerHour': 10,
          'autoDriveMode': 'local_acp',
        },
      ),
    );
    expect(vm.maxConcurrency, 5);
    expect(vm.maxAutoRunsPerHour, 10);
    expect(vm.autoDriveMode, 'local_acp');
    expect(vm.totalAcpPromptsSent, turnsBeforeConfig);
    expect(fakeAcp.activePrompts, isEmpty);
  });
}

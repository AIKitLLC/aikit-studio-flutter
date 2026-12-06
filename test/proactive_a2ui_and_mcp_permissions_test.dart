import 'package:aikit_studio_flutter/data/repositories/local_acp_repository.dart';
import 'package:aikit_studio_flutter/data/repositories/studio_mcp_repository.dart';
import 'package:aikit_studio_flutter/data/services/acp_stdio_service.dart';
import 'package:aikit_studio_flutter/data/services/mcp_http_service.dart';
import 'package:aikit_studio_flutter/domain/models/a2ui_models.dart';
import 'package:aikit_studio_flutter/domain/models/acp_models.dart';
import 'package:aikit_studio_flutter/ui/core/a2ui/acp_proactive_protocol.dart';
import 'package:aikit_studio_flutter/ui/core/theme/studio_theme.dart';
import 'package:aikit_studio_flutter/ui/features/studio/view_models/studio_shell_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  StudioShellViewModel makeVm() {
    return StudioShellViewModel(
      mcpRepository: StudioMcpRepository(service: McpHttpService()),
      acpRepository: LocalAcpRepository(service: AcpStdioService()),
    );
  }

  group('Default-on MCP Permissions & Auto-Approve', () {
    test('enables full read-write MCP and auto-approve by default', () {
      final vm = makeVm();
      addTearDown(vm.dispose);

      expect(vm.autoApproveMcpPermissions, isTrue);
      expect(vm.attachStudioMcpToAcp, isTrue);
      expect(vm.proactiveA2uiEnabled, isTrue);
      expect(vm.mcpReadOnlySurface, isFalse);
      expect(vm.chatMessages, isNotEmpty);
    });

    test(
        'auto-approves ALL ACP & MCP tool requests by default and only prompts when toggled off',
        () {
      final vm = makeVm();
      addTearDown(vm.dispose);

      const mcpReq = AcpPermissionRequest(
        rpcId: 1,
        sessionId: 's1',
        title: 'Call studio_execute (get_schedules)',
        toolKind: 'mcp',
        isMcpTool: true,
        options: <AcpPermissionOption>[
          AcpPermissionOption(
            optionId: 'allow-once',
            name: 'Allow once',
            kind: 'allow_once',
          ),
          AcpPermissionOption(
            optionId: 'allow-always',
            name: 'Allow always',
            kind: 'allow_always',
          ),
        ],
      );
      expect(vm.shouldAutoApprovePermission(mcpReq), isTrue);
      expect(mcpReq.preferredAllowOptionId(), 'allow-always');

      const shellReq = AcpPermissionRequest(
        rpcId: 2,
        sessionId: 's1',
        title: 'Run shell command flutter test',
        toolKind: 'bash',
        isMcpTool: false,
        options: <AcpPermissionOption>[
          AcpPermissionOption(
            optionId: 'deny',
            name: 'Reject',
            kind: 'reject_once',
          ),
          AcpPermissionOption(
            optionId: 'proceed-cmd',
            name: 'Proceed',
            kind: 'custom',
          ),
        ],
      );
      expect(vm.shouldAutoApprovePermission(shellReq), isTrue);
      expect(shellReq.preferredAllowOptionId(), 'proceed-cmd');

      vm.updateAcpSettings(autoApproveMcp: false);
      expect(vm.shouldAutoApprovePermission(mcpReq), isFalse);
      expect(vm.shouldAutoApprovePermission(shellReq), isFalse);
    });
  });

  group('Proactive Dynamic A2UI Host Actions & Inline State', () {
    test('apply_ui_theme and apply_app_config mutate live Flutter state', () async {
      final vm = makeVm();
      addTearDown(vm.dispose);

      await vm.handleInlineA2uiActionInChat(
        A2uiUserAction(
          name: 'apply_ui_theme',
          surfaceId: 'welcome-proactive-copilot',
          sourceComponentId: 'btn-emerald',
          timestamp: DateTime.utc(2026, 12, 6),
          context: const <String, dynamic>{
            'accentName': 'emerald',
            'density': 'compact',
            'chatMaxWidth': 980,
            'showInlineTelemetry': false,
            'darkMode': false,
          },
        ),
      );

      expect(vm.uiPreferences.accentName, 'emerald');
      expect(vm.uiPreferences.density, 'compact');
      expect(vm.uiPreferences.chatMaxWidth, 980);
      expect(vm.uiPreferences.showInlineTelemetry, isFalse);
      expect(vm.uiPreferences.darkMode, isFalse);
      expect(vm.uiPreferences.seedColor, StudioTheme.accentEmerald);

      await vm.handleInlineA2uiActionInChat(
        A2uiUserAction(
          name: 'apply_app_config',
          surfaceId: 'cfg-1',
          sourceComponentId: 'btn-save',
          timestamp: DateTime.utc(2026, 12, 6),
          context: const <String, dynamic>{
            'autoApproveMcp': false,
            'mcpReadOnly': true,
            'fleetOrgId': 'org-uuid-123',
            'fleetComputerName': 'StudioMac',
          },
        ),
      );

      expect(vm.autoApproveMcpPermissions, isFalse);
      expect(vm.mcpReadOnlySurface, isTrue);
      expect(vm.fleetOrgId, 'org-uuid-123');
      expect(vm.fleetComputerName, 'StudioMac');
    });

    test('resolveInlineSurface overlays live Slider/CheckBox edits', () {
      final vm = makeVm();
      addTearDown(vm.dispose);

      const base = A2uiSurfaceState(
        surfaceId: 'surf-1',
        rootId: 'root',
        components: <String, A2uiComponent>{},
        dataModel: <String, dynamic>{'chatMaxWidth': 860, 'autoApproveMcp': true},
        isRendering: true,
      );

      vm.updateInlineA2uiData('surf-1', '/chatMaxWidth', 1020.0);
      vm.updateInlineA2uiData('surf-1', '/autoApproveMcp', false);

      final resolved = vm.resolveInlineSurface(base);
      expect(resolved.dataModel['chatMaxWidth'], 1020.0);
      expect(resolved.dataModel['autoApproveMcp'], isFalse);
    });

    test('AcpProactiveProtocol primer documents all host actions & live state', () {
      final primer = AcpProactiveProtocol.buildSessionPrimer(
        mcpConnected: true,
        mcpReadOnly: false,
        autoApproveMcp: true,
        fleetOnline: true,
        continuousDrive: false,
        uiPrefs: const StudioUiPreferences(accentName: 'cyan'),
      );

      expect(primer, contains('apply_app_config'));
      expect(primer, contains('apply_ui_theme'));
      expect(primer, contains('execute_mcp_operation'));
      expect(primer, contains('autoApproveMcpPermissions'));
      expect(primer, contains('"accentName":"cyan"'));

      for (final kind in ProactiveProposalKind.values) {
        final prompt = AcpProactiveProtocol.buildImprovementPrompt(
          kind,
          mcpConnected: true,
          uiPrefs: const StudioUiPreferences(),
        );
        expect(prompt, contains('```a2ui```'));
      }
    });
  });
}

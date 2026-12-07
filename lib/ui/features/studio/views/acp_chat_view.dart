import 'package:material_ui/material_ui.dart';

import '../../../../domain/models/a2ui_models.dart';
import '../../../../domain/models/acp_models.dart';
import '../../../core/a2ui/a2ui_block_extractor.dart';
import '../../../core/a2ui/a2ui_surface_renderer.dart';
import '../../../core/a2ui/acp_proactive_protocol.dart';
import '../../../core/agul/agul_renderer.dart';
import '../view_models/studio_shell_view_model.dart';

/// Workspace 0: Chat-First Dynamic A2UI + AGUL Copilot (`agy acp --stdio`).
///
/// - Full Studio MCP v2 call permissions are auto-approved by default.
/// - `agy acp` proactively emits interactive A2UI v0.8 & AGUL cards inside
///   chat turns to propose and apply live Config, OPS, and UI improvements.
class AcpChatView extends StatefulWidget {
  const AcpChatView({super.key, required this.viewModel});

  final StudioShellViewModel viewModel;

  @override
  State<AcpChatView> createState() => _AcpChatViewState();
}

class _AcpChatViewState extends State<AcpChatView> {
  late final TextEditingController _binController;
  late final TextEditingController _cwdController;
  final TextEditingController _promptController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _binController = TextEditingController(text: widget.viewModel.acpExecutable);
    _cwdController = TextEditingController(text: widget.viewModel.acpWorkspace);
  }

  @override
  void dispose() {
    _binController.dispose();
    _cwdController.dispose();
    _promptController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    final theme = Theme.of(context);
    final session = vm.acpSession;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.auto_awesome_rounded,
                      color: vm.acpConnected
                          ? const Color(0xFF10B981)
                          : theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Local ACP Runtime (`agy acp` + Full MCP + Proactive Dynamic A2UI)',
                        style: theme.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Chip(
                      label: Text(
                        vm.acpConnected
                            ? 'ONLINE · ${vm.activeWorkSlotCount}/${vm.maxConcurrency} SLOTS · ${vm.totalAcpPromptsSent} TURNS'
                            : 'OFFLINE · ${vm.serverWorkflowCallsCount} SERVER OPS',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    SizedBox(
                      width: 150,
                      child: TextField(
                        controller: _binController,
                        decoration: const InputDecoration(
                          labelText: 'ACP Binary',
                          hintText: 'agy',
                        ),
                        onChanged: (v) => vm.updateAcpSettings(executable: v),
                      ),
                    ),
                    SizedBox(
                      width: 210,
                      child: TextField(
                        controller: _cwdController,
                        decoration: const InputDecoration(
                          labelText: 'Workspace Directory',
                          hintText: '/path/to/repo',
                        ),
                        onChanged: (v) => vm.updateAcpSettings(workspace: v),
                      ),
                    ),
                    FilterChip(
                      label: Text(
                        vm.autoApprovedMcpCount > 0
                            ? 'Auto-Approve All (${vm.autoApprovedMcpCount})'
                            : 'Auto-Approve All',
                      ),
                      selected: vm.autoApproveAllPermissions,
                      onSelected: (val) =>
                          vm.updateAcpSettings(autoApproveMcp: val),
                    ),
                    FilterChip(
                      label: Text(
                        vm.mcpConfig.hasToken
                            ? 'Attach Studio MCP v2'
                            : 'Attach Studio MCP v2 (Sign in first)',
                      ),
                      selected: vm.attachStudioMcpToAcp,
                      onSelected: vm.acpConnected
                          ? null
                          : (val) => vm.updateAcpSettings(attachStudioMcp: val),
                    ),
                    FilterChip(
                      label: const Text('Proactive A2UI'),
                      selected: vm.proactiveA2uiEnabled,
                      onSelected: (val) =>
                          vm.updateAcpSettings(proactiveA2ui: val),
                    ),
                    if (!vm.acpConnected)
                      FilledButton.icon(
                        onPressed:
                            (!vm.acpSupported || vm.acpBusy) ? null : vm.connectAcp,
                        icon: const Icon(Icons.power_settings_new_rounded, size: 18),
                        label: const Text('Start ACP Session'),
                      )
                    else
                      OutlinedButton.icon(
                        onPressed: vm.disconnectAcp,
                        icon: const Icon(Icons.stop_circle_outlined, size: 18),
                        label: const Text('Stop'),
                      ),
                  ],
                ),
                if (session != null && session.availableModels.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      const Text('Model: '),
                      const SizedBox(width: 8),
                      DropdownButton<String>(
                        value: session.currentModelId,
                        items: session.availableModels
                            .map(
                              (m) => DropdownMenuItem<String>(
                                value: m.modelId,
                                child: Text(m.name),
                              ),
                            )
                            .toList(growable: false),
                        onChanged: (id) {
                          if (id != null) vm.selectAcpModel(id);
                        },
                      ),
                      const Spacer(),
                      if (vm.acpTokensUsed != null && vm.acpTokenWindow != null)
                        Text(
                          'Context: ${vm.acpTokensUsed} / ${vm.acpTokenWindow}',
                          style: theme.textTheme.labelSmall,
                        ),
                    ],
                  ),
                ],
                if (vm.acpError != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    vm.acpError!,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.error),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (vm.pendingPermission != null)
          _PermissionCard(
            request: vm.pendingPermission!,
            onPick: vm.answerAcpPermission,
          ),
        const SizedBox(height: 8),
        _ExecutionLanesBar(viewModel: vm),
        const SizedBox(height: 6),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 6),
            itemCount: vm.chatMessages.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) => _ChatBubble(
              message: vm.chatMessages[index],
              maxWidth: vm.uiPreferences.chatMaxWidth,
              showInlineTelemetry: vm.uiPreferences.showInlineTelemetry,
              resolveSurface: vm.resolveInlineSurface,
              onInlineA2uiDataChanged: vm.updateInlineA2uiData,
              onInlineA2uiAction: vm.handleInlineA2uiActionInChat,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: <Widget>[
            ActionChip(
              avatar: const Icon(Icons.tune_rounded, size: 16),
              label: const Text('Propose Config'),
              onPressed: vm.acpBusy
                  ? null
                  : () => vm.requestProactiveImprovement(
                        ProactiveProposalKind.config,
                      ),
            ),
            ActionChip(
              avatar: const Icon(Icons.monitor_heart_outlined, size: 16),
              label: const Text('Propose OPS'),
              onPressed: vm.acpBusy
                  ? null
                  : () => vm.requestProactiveImprovement(
                        ProactiveProposalKind.ops,
                      ),
            ),
            ActionChip(
              avatar: const Icon(Icons.palette_outlined, size: 16),
              label: const Text('Propose UI'),
              onPressed: vm.acpBusy
                  ? null
                  : () => vm.requestProactiveImprovement(
                        ProactiveProposalKind.ui,
                      ),
            ),
            ActionChip(
              avatar: const Icon(Icons.auto_fix_high_rounded, size: 16),
              label: const Text('Full Audit (Config · OPS · UI)'),
              onPressed: vm.acpBusy
                  ? null
                  : () => vm.requestProactiveImprovement(
                        ProactiveProposalKind.full,
                      ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                controller: _promptController,
                enabled: vm.acpConnected && !vm.acpBusy,
                decoration: InputDecoration(
                  hintText: vm.acpConnected
                      ? 'Message "${vm.activeLane.title}" — other Work Item lanes keep streaming in parallel...'
                      : 'Start an ACP session above to chat & drive parallel Work Items...',
                ),
                onSubmitted: _submit,
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: (vm.acpConnected && !vm.acpBusy)
                  ? () => _submit(_promptController.text)
                  : null,
              icon: vm.acpBusy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send_rounded, size: 18),
              label: const Text('Send'),
            ),
          ],
        ),
      ],
    );
  }

  void _submit(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return;
    _promptController.clear();
    widget.viewModel.sendAcpPrompt(text);
  }
}

class _ExecutionLanesBar extends StatelessWidget {
  const _ExecutionLanesBar({required this.viewModel});

  final StudioShellViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: 40,
      child: Row(
        children: <Widget>[
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: viewModel.lanes.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, idx) {
                final lane = viewModel.lanes[idx];
                final selected = lane.laneId == viewModel.activeLaneId;
                final Widget avatar;
                if (lane.isBusy) {
                  avatar = const SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  );
                } else if (lane.status == 'completed') {
                  avatar = const Icon(
                    Icons.check_circle_rounded,
                    size: 14,
                    color: Color(0xFF10B981),
                  );
                } else if (lane.status == 'failed') {
                  avatar = Icon(
                    Icons.error_outline_rounded,
                    size: 14,
                    color: theme.colorScheme.error,
                  );
                } else {
                  avatar = Icon(
                    lane.kind == 'work_item'
                        ? Icons.assignment_outlined
                        : lane.kind == 'fleet_task'
                            ? Icons.sensors_rounded
                            : Icons.chat_bubble_outline_rounded,
                    size: 14,
                  );
                }
                return InputChip(
                  avatar: avatar,
                  label: Text(lane.title),
                  selected: selected,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => viewModel.selectLane(lane.laneId),
                  onDeleted: lane.laneId == 'main'
                      ? null
                      : () => viewModel.closeLane(lane.laneId),
                );
              },
            ),
          ),
          const SizedBox(width: 8),
          ActionChip(
            avatar: const Icon(Icons.add_rounded, size: 16),
            label: const Text('New Thread'),
            visualDensity: VisualDensity.compact,
            onPressed: () => viewModel.createCopilotLane(),
          ),
        ],
      ),
    );
  }
}

class _PermissionCard extends StatelessWidget {
  const _PermissionCard({required this.request, required this.onPick});

  final AcpPermissionRequest request;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Card(
        color: Theme.of(context)
            .colorScheme
            .tertiaryContainer
            .withValues(alpha: 0.35),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'ACP Permission Request (SEC-40): ${request.title}',
                style: Theme.of(context)
                    .textTheme
                    .titleSmall
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: request.options
                    .map(
                      (opt) => FilledButton.tonal(
                        onPressed: () => onPick(opt.optionId),
                        child: Text(opt.name),
                      ),
                    )
                    .toList(growable: false),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChatBubble extends StatelessWidget {
  const _ChatBubble({
    required this.message,
    required this.maxWidth,
    required this.showInlineTelemetry,
    required this.resolveSurface,
    required this.onInlineA2uiDataChanged,
    required this.onInlineA2uiAction,
  });

  final AcpChatMessage message;
  final double maxWidth;
  final bool showInlineTelemetry;
  final A2uiSurfaceState Function(A2uiSurfaceState) resolveSurface;
  final void Function(String surfaceId, String path, Object? value)
      onInlineA2uiDataChanged;
  final ValueChanged<A2uiUserAction> onInlineA2uiAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isUser = message.role == 'user';
    final isSystem = message.role == 'system';

    if (isSystem) {
      return Center(
        child: Chip(
          label: Text(message.text, style: theme.textTheme.labelSmall),
        ),
      );
    }

    final extracted = isUser
        ? ExtractedDynamicUi(prose: message.text)
        : extractDynamicUiBlocks(message.text);

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Card(
          color: isUser
              ? theme.colorScheme.primaryContainer.withValues(alpha: 0.45)
              : null,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  isUser ? 'You' : 'AGY ACP Copilot',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (showInlineTelemetry &&
                    message.toolEvents.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: message.toolEvents
                        .map(
                          (e) => Chip(
                            label: Text(e, style: theme.textTheme.labelSmall),
                            visualDensity: VisualDensity.compact,
                          ),
                        )
                        .toList(growable: false),
                  ),
                ],
                if (extracted.prose.isNotEmpty || message.isStreaming) ...<Widget>[
                  const SizedBox(height: 4),
                  SelectableText(
                    extracted.prose.isEmpty && message.isStreaming
                        ? 'Thinking...'
                        : extracted.prose,
                  ),
                ],
                for (final surface in extracted.a2uiSurfaces) ...<Widget>[
                  const SizedBox(height: 10),
                  A2uiSurfaceRenderer(
                    surface: resolveSurface(surface),
                    onUserAction: onInlineA2uiAction,
                    onDataChanged: onInlineA2uiDataChanged,
                  ),
                ],
                for (final app in extracted.agulApps) ...<Widget>[
                  const SizedBox(height: 10),
                  AgulResultView(
                    nodes: app.spec.resultView,
                    data: app.data,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

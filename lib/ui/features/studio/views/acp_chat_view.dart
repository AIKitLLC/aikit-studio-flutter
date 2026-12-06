import 'package:flutter/material.dart';

import '../../../../domain/models/a2ui_models.dart';
import '../../../../domain/models/acp_models.dart';
import '../../../core/a2ui/a2ui_block_extractor.dart';
import '../../../core/a2ui/a2ui_surface_renderer.dart';
import '../../../core/agul/agul_renderer.dart';
import '../view_models/studio_shell_view_model.dart';

/// Workspace 1: Native Local ACP Chat (`agy acp --stdio`) with MCP-in-ACP
/// attachment and inline dynamic A2UI v0.8 & AGUL rendering inside chat turns.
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
                      Icons.terminal_rounded,
                      color: vm.acpConnected
                          ? const Color(0xFF10B981)
                          : theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Local ACP Runtime (`agy acp` + MCP-in-ACP + Inline A2UI/AGUL)',
                        style: theme.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Chip(
                      label: Text(
                        vm.acpConnected
                            ? 'ONLINE · ${vm.acpAgentInfo?.name ?? 'ACP'}'
                            : 'OFFLINE',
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
                      width: 180,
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
                      width: 240,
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
                        vm.mcpConfig.hasToken
                            ? 'Attach Studio MCP v2'
                            : 'Attach Studio MCP v2 (Sign in first)',
                      ),
                      selected: vm.attachStudioMcpToAcp,
                      onSelected: vm.acpConnected
                          ? null
                          : (val) => vm.updateAcpSettings(attachStudioMcp: val),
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
        const SizedBox(height: 10),
        Expanded(
          child: vm.chatMessages.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.auto_awesome_rounded,
                          size: 42,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Official ACP Client + Dynamic Inline A2UI & AGUL',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Starts `agy acp --stdio` on-device with your Studio MCP v2 attached. Any ```a2ui``` or ```agul``` block emitted by the agent renders live interactive Flutter widgets inline.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  itemCount: vm.chatMessages.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) => _ChatBubble(
                    message: vm.chatMessages[index],
                    onInlineA2uiAction: vm.handleInlineA2uiActionInChat,
                  ),
                ),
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
                      ? 'Ask AGY ACP (can drive Studio MCP & emit ```a2ui``` / ```agul``` UIs)...'
                      : 'Start an ACP session above to chat locally...',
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
    required this.onInlineA2uiAction,
  });

  final AcpChatMessage message;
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
        constraints: const BoxConstraints(maxWidth: 780),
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
                  isUser ? 'You' : 'AGY ACP Agent',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (message.toolEvents.isNotEmpty) ...<Widget>[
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
                    surface: surface,
                    onUserAction: onInlineA2uiAction,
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

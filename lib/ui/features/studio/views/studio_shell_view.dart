import 'package:material_ui/material_ui.dart';

import '../../../core/a2ui/a2ui_surface_renderer.dart';
import '../view_models/studio_shell_view_model.dart';

/// Compact Antigravity-style single-canvas shell:
/// Slim 44px top header · Centered server-driven A2UI v0.8 canvas · Floating command bar.
class StudioShellView extends StatefulWidget {
  const StudioShellView({super.key, required this.viewModel});

  final StudioShellViewModel viewModel;

  @override
  State<StudioShellView> createState() => _StudioShellViewState();
}

class _StudioShellViewState extends State<StudioShellView> {
  final TextEditingController _commandCtrl = TextEditingController();
  late final TextEditingController _endpointCtrl;

  @override
  void initState() {
    super.initState();
    _endpointCtrl = TextEditingController(
      text: widget.viewModel.mcpConfig.endpointUrl,
    );
  }

  @override
  void dispose() {
    _commandCtrl.dispose();
    _endpointCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitCommand() async {
    final text = _commandCtrl.text.trim();
    if (text.isEmpty) return;
    _commandCtrl.clear();
    await widget.viewModel.runCommand(text);
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    return ListenableBuilder(
      listenable: vm,
      builder: (context, _) {
        final theme = Theme.of(context);
        final surface = vm.activeSurface;
        final isDark = theme.brightness == Brightness.dark;
        final borderColor =
            (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08);

        return Scaffold(
          body: SafeArea(
            child: Column(
              children: <Widget>[
                _buildCompactTopBar(theme, vm, borderColor),
                if (vm.showConnectionBar)
                  _buildConnectionBar(theme, vm, borderColor),
                if (vm.mcpLoading)
                  const LinearProgressIndicator(minHeight: 2),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: vm.uiPreferences.canvasMaxWidth,
                      ),
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                        children: <Widget>[
                          _buildTelemetryStrip(theme, vm),
                          if (vm.error != null) ...<Widget>[
                            const SizedBox(height: 8),
                            _buildErrorBanner(theme, vm.error!),
                          ],
                          const SizedBox(height: 10),
                          if (surface != null)
                            A2uiSurfaceRenderer(
                              surface: surface,
                              onUserAction: vm.handleA2uiAction,
                              onDataChanged: vm.updateA2uiDataValue,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                _buildFloatingCommandBar(theme, vm, borderColor),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCompactTopBar(
    ThemeData theme,
    StudioShellViewModel vm,
    Color borderColor,
  ) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: borderColor)),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.auto_awesome_rounded,
            size: 16,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: 8),
          Text(
            'AI Kit Studio',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(width: 10),
          _StatusPill(
            connected: vm.mcpConnected,
            label: vm.mcpConnected
                ? 'MCP · ${vm.cachedUiSurfaceCount} cached'
                : (vm.oauthInProgress ? 'Signing in...' : 'Sign in MCP'),
            onTap: vm.mcpConnected
                ? vm.toggleConnectionBar
                : vm.signInWithBrowser,
          ),
          const Spacer(),
          if (vm.mcpConnected)
            IconButton(
              tooltip: 'Refresh surface from server',
              iconSize: 16,
              visualDensity: VisualDensity.compact,
              onPressed: vm.mcpLoading
                  ? null
                  : () => vm.loadServerView(vm.activeView, bypassCache: true),
              icon: const Icon(Icons.refresh_rounded),
            ),
          IconButton(
            tooltip: 'MCP connection & cache',
            iconSize: 16,
            visualDensity: VisualDensity.compact,
            onPressed: vm.toggleConnectionBar,
            icon: const Icon(Icons.tune_rounded),
          ),
          IconButton(
            tooltip: 'Toggle light/dark',
            iconSize: 16,
            visualDensity: VisualDensity.compact,
            onPressed: vm.toggleDarkMode,
            icon: Icon(
              vm.uiPreferences.darkMode
                  ? Icons.light_mode_outlined
                  : Icons.dark_mode_outlined,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectionBar(
    ThemeData theme,
    StudioShellViewModel vm,
    Color borderColor,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(bottom: BorderSide(color: borderColor)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: TextField(
              controller: _endpointCtrl,
              style: theme.textTheme.bodySmall,
              decoration: const InputDecoration(
                labelText: 'MCP v2 Endpoint',
                hintText: 'https://studio-api.ai-kit.net/mcp/v2',
              ),
              onSubmitted: vm.updateMcpEndpoint,
            ),
          ),
          const SizedBox(width: 8),
          if (vm.mcpConnected) ...<Widget>[
            TextButton(
              onPressed: vm.clearCache,
              child: const Text('Clear Cache'),
            ),
            TextButton(
              onPressed: vm.signOutMcp,
              child: const Text('Sign out'),
            ),
          ] else ...<Widget>[
            FilledButton(
              onPressed: vm.oauthInProgress
                  ? vm.cancelBrowserSignIn
                  : () {
                      vm.updateMcpEndpoint(_endpointCtrl.text);
                      vm.signInWithBrowser();
                    },
              child: Text(vm.oauthInProgress ? 'Cancel' : 'Sign in'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTelemetryStrip(ThemeData theme, StudioShellViewModel vm) {
    final key = vm.lastRenderResult?.cacheKey;
    final shortKey = key != null && key.length >= 8 ? key.substring(0, 8) : null;
    return Row(
      children: <Widget>[
        Text(
          vm.statusLine,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const Spacer(),
        if (shortKey != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              'A2UI · $shortKey · ${vm.cacheStatusBadge}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.primary,
                fontSize: 11,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildErrorBanner(ThemeData theme, String message) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        message,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.error,
        ),
      ),
    );
  }

  Widget _buildFloatingCommandBar(
    ThemeData theme,
    StudioShellViewModel vm,
    Color borderColor,
  ) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: borderColor)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: vm.uiPreferences.canvasMaxWidth,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (vm.mcpConnected)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      _QuickViewChip(
                        label: 'Workspace',
                        selected: vm.activeView == 'workspace',
                        onTap: () => vm.loadServerView('workspace'),
                      ),
                      _QuickViewChip(
                        label: 'Work Items',
                        selected: vm.activeView == 'work_items',
                        onTap: () => vm.loadServerView('work_items'),
                      ),
                      _QuickViewChip(
                        label: 'Projects',
                        selected: vm.activeView == 'projects',
                        onTap: () => vm.loadServerView('projects'),
                      ),
                      _QuickViewChip(
                        label: 'MCP Tools',
                        selected: vm.activeView == 'tools',
                        onTap: () => vm.loadServerView('tools'),
                      ),
                    ],
                  ),
                ),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _commandCtrl,
                      style: theme.textTheme.bodySmall,
                      decoration: InputDecoration(
                        hintText: vm.mcpConnected
                            ? 'Search MCP, /work-items, /projects, /exec <tool> {...}, /replay <key>'
                            : 'Press Enter or click Sign in MCP to start...',
                      ),
                      onSubmitted: (_) => _submitCommand(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: vm.mcpLoading ? null : _submitCommand,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      minimumSize: Size.zero,
                    ),
                    child: const Icon(Icons.arrow_upward_rounded, size: 16),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.connected,
    required this.label,
    required this.onTap,
  });

  final bool connected;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = connected ? const Color(0xFF10B981) : const Color(0xFFF59E0B);
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.circle, size: 7, color: color),
            const SizedBox(width: 6),
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w600,
                    fontSize: 11,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickViewChip extends StatelessWidget {
  const _QuickViewChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 11)),
      selected: selected,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      onSelected: (_) => onTap(),
    );
  }
}

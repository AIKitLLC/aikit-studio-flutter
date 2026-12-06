import 'package:material_ui/material_ui.dart';

import '../../../core/agul/agul_renderer.dart';
import '../view_models/studio_shell_view_model.dart';

/// Workspace 2: Live AI Kit Studio MCP v2 Explorer.
/// Supports 1-click Browser OAuth 2.1 + PKCE sign-in, searches operations via
/// `studio_search`, and renders every operation's `inputSchema` natively using
/// [AgulSchemaForm].
class McpExplorerView extends StatefulWidget {
  const McpExplorerView({super.key, required this.viewModel});

  final StudioShellViewModel viewModel;

  @override
  State<McpExplorerView> createState() => _McpExplorerViewState();
}

class _McpExplorerViewState extends State<McpExplorerView> {
  late final TextEditingController _urlController;
  late final TextEditingController _tokenController;
  final TextEditingController _searchController = TextEditingController();
  String _selectedArea = 'all';
  bool _showManualOptions = false;

  static const List<String> _areas = <String>[
    'all',
    'projects',
    'work_items',
    'schedules',
    'chat_sessions',
    'fleet',
    'knowledge_bases',
    'integrations',
  ];

  @override
  void initState() {
    super.initState();
    _urlController =
        TextEditingController(text: widget.viewModel.mcpConfig.endpointUrl);
    _tokenController =
        TextEditingController(text: widget.viewModel.mcpConfig.bearerToken);
  }

  @override
  void dispose() {
    _urlController.dispose();
    _tokenController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    final theme = Theme.of(context);
    final selected = vm.selectedTool;
    if (_urlController.text != vm.mcpConfig.endpointUrl) {
      _urlController.text = vm.mcpConfig.endpointUrl;
    }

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
                      Icons.hub_outlined,
                      color: vm.mcpConnected
                          ? const Color(0xFF10B981)
                          : theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'AI Kit Studio MCP v2 (OAuth 2.1 Browser Sign-In + Auto-AGUL Forms)',
                        style: theme.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Chip(
                      label: Text(
                        vm.mcpConnected
                            ? 'CONNECTED'
                            : vm.mcpSigningIn
                                ? 'WAITING FOR BROWSER...'
                                : 'OFFLINE PREVIEW',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    if (!vm.mcpConnected && !vm.mcpSigningIn)
                      FilledButton.icon(
                        onPressed:
                            (!vm.mcpSupportsBrowserLogin || vm.mcpBusy)
                                ? null
                                : vm.signInMcpWithBrowser,
                        icon: const Icon(Icons.open_in_browser_rounded, size: 18),
                        label: const Text('Sign in with AI Kit Studio'),
                      )
                    else if (vm.mcpSigningIn) ...<Widget>[
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      Text(
                        'Complete sign-in in your browser...',
                        style: theme.textTheme.bodySmall,
                      ),
                      OutlinedButton.icon(
                        onPressed: vm.cancelMcpBrowserSignIn,
                        icon: const Icon(Icons.close_rounded, size: 16),
                        label: const Text('Cancel'),
                      ),
                    ] else ...<Widget>[
                      FilledButton.tonalIcon(
                        onPressed: vm.disconnectMcp,
                        icon: const Icon(Icons.link_off_rounded, size: 18),
                        label: const Text('Disconnect'),
                      ),
                      OutlinedButton.icon(
                        onPressed: vm.signOutMcp,
                        icon: const Icon(Icons.logout_rounded, size: 16),
                        label: const Text('Sign out'),
                      ),
                    ],
                    SegmentedButton<bool>(
                      segments: const <ButtonSegment<bool>>[
                        ButtonSegment<bool>(
                          value: false,
                          label: Text('/mcp/v2'),
                          icon: Icon(Icons.edit_outlined, size: 15),
                        ),
                        ButtonSegment<bool>(
                          value: true,
                          label: Text('/mcp/v2/read'),
                          icon: Icon(Icons.visibility_outlined, size: 15),
                        ),
                      ],
                      selected: <bool>{vm.mcpReadOnlySurface},
                      onSelectionChanged: vm.mcpConnected
                          ? null
                          : (selection) =>
                              vm.setMcpReadOnlySurface(selection.first),
                    ),
                    TextButton.icon(
                      onPressed: () => setState(
                        () => _showManualOptions = !_showManualOptions,
                      ),
                      icon: Icon(
                        _showManualOptions
                            ? Icons.expand_less_rounded
                            : Icons.tune_rounded,
                        size: 16,
                      ),
                      label: const Text('Advanced / Token'),
                    ),
                  ],
                ),
                if (_showManualOptions) ...<Widget>[
                  const Divider(height: 20),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      SizedBox(
                        width: 300,
                        child: TextField(
                          controller: _urlController,
                          decoration: const InputDecoration(
                            labelText: 'Custom MCP v2 Endpoint',
                          ),
                          onChanged: (v) => vm.updateMcpConfig(endpointUrl: v),
                        ),
                      ),
                      SizedBox(
                        width: 260,
                        child: TextField(
                          controller: _tokenController,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: 'Manual Bearer Token (optional)',
                          ),
                          onChanged: (v) => vm.updateMcpConfig(bearerToken: v),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: vm.mcpBusy ? null : vm.connectMcp,
                        icon: const Icon(Icons.key_rounded, size: 16),
                        label: const Text('Connect with Token'),
                      ),
                    ],
                  ),
                ],
                if (vm.mcpError != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    vm.mcpError!,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.error),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                controller: _searchController,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search_rounded),
                  hintText:
                      'Search 220 Studio operations (e.g. schedules, work_items)...',
                ),
                onSubmitted: (q) =>
                    vm.searchMcpTools(query: q, area: _selectedArea),
              ),
            ),
            const SizedBox(width: 8),
            DropdownButton<String>(
              value: _selectedArea,
              items: _areas
                  .map((a) => DropdownMenuItem<String>(value: a, child: Text(a)))
                  .toList(growable: false),
              onChanged: (area) {
                if (area == null) return;
                setState(() => _selectedArea = area);
                vm.searchMcpTools(query: _searchController.text, area: area);
              },
            ),
            const SizedBox(width: 8),
            FilledButton.tonal(
              onPressed: () => vm.searchMcpTools(
                query: _searchController.text,
                area: _selectedArea,
              ),
              child: const Text('Search'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(
                width: 280,
                child: Card(
                  child: ListView.separated(
                    padding: const EdgeInsets.all(6),
                    itemCount: vm.mcpTools.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final tool = vm.mcpTools[index];
                      final isSelected = selected?.name == tool.name;
                      return ListTile(
                        dense: true,
                        selected: isSelected,
                        title: Text(
                          tool.name,
                          style: theme.textTheme.bodySmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${tool.method} ${tool.path}'.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Badge(
                          label: Text(tool.access),
                          backgroundColor: tool.access == 'write'
                              ? const Color(0xFFF59E0B)
                              : const Color(0xFF10B981),
                        ),
                        onTap: () => vm.selectMcpTool(tool),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      if (selected != null)
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  selected.name,
                                  style: theme.textTheme.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  selected.description,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                const Divider(height: 20),
                                AgulSchemaForm(
                                  key: ValueKey<String>(selected.name),
                                  schema: selected.inputSchema,
                                  submitLabel: 'Execute via MCP v2',
                                  isSubmitting: vm.mcpBusy,
                                  onSubmit: vm.executeSelectedMcpTool,
                                ),
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(height: 10),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                'MCP Result Payload',
                                style: theme.textTheme.titleSmall,
                              ),
                              const SizedBox(height: 8),
                              SelectableText(
                                vm.lastMcpOutput,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';

import '../../../core/agul/agul_renderer.dart';
import '../view_models/studio_shell_view_model.dart';

/// Workspace 2: Live AI Kit Studio MCP v2 Explorer.
/// Connects to `/mcp/v2`, searches operations via `studio_search`, and renders
/// every operation's `inputSchema` natively using [AgulSchemaForm].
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
                    const Icon(Icons.hub_outlined),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'AI Kit Studio MCP v2 (Streamable HTTP + Auto-AGUL Forms)',
                        style: theme.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Chip(
                      label: Text(
                        vm.mcpConnected ? 'CONNECTED' : 'OFFLINE PREVIEW',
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
                      width: 300,
                      child: TextField(
                        controller: _urlController,
                        decoration: const InputDecoration(
                          labelText: 'MCP v2 Endpoint',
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
                          labelText: 'OAuth / Bearer Token',
                          hintText: 'Optional for offline preview',
                        ),
                        onChanged: (v) => vm.updateMcpConfig(bearerToken: v),
                      ),
                    ),
                    if (!vm.mcpConnected)
                      FilledButton.icon(
                        onPressed: vm.mcpBusy ? null : vm.connectMcp,
                        icon: const Icon(Icons.link_rounded, size: 18),
                        label: const Text('Connect MCP v2'),
                      )
                    else
                      OutlinedButton.icon(
                        onPressed: vm.disconnectMcp,
                        icon: const Icon(Icons.link_off_rounded, size: 18),
                        label: const Text('Disconnect'),
                      ),
                  ],
                ),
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
                  hintText: 'Search 220 Studio operations (e.g. schedules, work_items)...',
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

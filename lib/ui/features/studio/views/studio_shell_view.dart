import 'package:material_ui/material_ui.dart';

import '../view_models/studio_shell_view_model.dart';
import 'a2ui_surfaces_view.dart';
import 'acp_chat_view.dart';
import 'agul_sandbox_view.dart';
import 'mcp_explorer_view.dart';
import 'studio_drive_view.dart';

/// Adaptive Desktop & Mobile shell hosting all 5 layers of AI Kit Studio Flutter:
/// Chat & A2UI (chat-first dynamic UI) · Drive & Fleet · MCP v2 · AGUL UI · A2UI.
class StudioShellView extends StatelessWidget {
  const StudioShellView({super.key, required this.viewModel});

  final StudioShellViewModel viewModel;

  static const List<({String label, IconData icon})> _destinations =
      <({String label, IconData icon})>[
    (label: 'Chat & A2UI', icon: Icons.auto_awesome_rounded),
    (label: 'Drive', icon: Icons.rocket_launch_outlined),
    (label: 'MCP v2', icon: Icons.hub_outlined),
    (label: 'AGUL UI', icon: Icons.dashboard_customize_outlined),
    (label: 'A2UI', icon: Icons.auto_awesome_mosaic_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) {
        final wide = MediaQuery.sizeOf(context).width >= 760;
        final body = Padding(
          padding: const EdgeInsets.all(16),
          child: _buildTab(viewModel.selectedTab),
        );

        return Scaffold(
          appBar: AppBar(
            title: const Row(
              children: <Widget>[
                Icon(Icons.auto_awesome_rounded, size: 22),
                SizedBox(width: 10),
                Text('AI Kit Studio'),
              ],
            ),
            actions: <Widget>[
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Wrap(
                  spacing: 8,
                  children: <Widget>[
                    ActionChip(
                      avatar: Icon(
                        Icons.circle,
                        size: 10,
                        color: viewModel.acpConnected
                            ? const Color(0xFF10B981)
                            : Colors.grey,
                      ),
                      label: Text(
                        viewModel.activeWorkSlotCount > 0
                            ? 'ACP · ${viewModel.activeWorkSlotCount}/${viewModel.maxConcurrency}'
                            : 'ACP',
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => viewModel.selectTab(0),
                    ),
                    ActionChip(
                      avatar: Icon(
                        Icons.circle,
                        size: 10,
                        color: viewModel.fleetOnline
                            ? const Color(0xFF10B981)
                            : Colors.grey,
                      ),
                      label: const Text('Fleet'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => viewModel.selectTab(1),
                    ),
                    ActionChip(
                      avatar: Icon(
                        Icons.circle,
                        size: 10,
                        color: viewModel.mcpConnected
                            ? const Color(0xFF10B981)
                            : (viewModel.autoApproveMcpPermissions
                                ? const Color(0xFFF59E0B)
                                : Colors.grey),
                      ),
                      label: Text(
                        viewModel.mcpConnected
                            ? (viewModel.autoApproveMcpPermissions
                                ? 'MCP Auto'
                                : 'MCP v2')
                            : 'Sign in MCP',
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => viewModel.selectTab(2),
                    ),
                  ],
                ),
              ),
            ],
          ),
          body: wide
              ? Row(
                  children: <Widget>[
                    NavigationRail(
                      selectedIndex: viewModel.selectedTab,
                      onDestinationSelected: viewModel.selectTab,
                      labelType: NavigationRailLabelType.all,
                      destinations: _destinations
                          .map(
                            (d) => NavigationRailDestination(
                              icon: Icon(d.icon),
                              label: Text(d.label),
                            ),
                          )
                          .toList(growable: false),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: body),
                  ],
                )
              : body,
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  selectedIndex: viewModel.selectedTab,
                  onDestinationSelected: viewModel.selectTab,
                  destinations: _destinations
                      .map(
                        (d) => NavigationDestination(
                          icon: Icon(d.icon),
                          label: d.label,
                        ),
                      )
                      .toList(growable: false),
                ),
        );
      },
    );
  }

  Widget _buildTab(int index) {
    switch (index) {
      case 0:
        return AcpChatView(viewModel: viewModel);
      case 1:
        return StudioDriveView(viewModel: viewModel);
      case 2:
        return McpExplorerView(viewModel: viewModel);
      case 3:
        return AgulSandboxView(viewModel: viewModel);
      case 4:
        return A2uiSurfacesView(viewModel: viewModel);
      default:
        return AcpChatView(viewModel: viewModel);
    }
  }
}

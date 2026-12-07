import 'package:material_ui/material_ui.dart';

import '../../../core/a2ui/a2ui_block_extractor.dart';
import '../../../core/a2ui/a2ui_surface_renderer.dart';
import '../../../core/agul/agul_renderer.dart';
import '../view_models/studio_shell_view_model.dart';

/// Workspace 0: 2-Way Studio Drive & Fleet Mission Control.
///
/// Built dynamically using BOTH protocols:
/// - **AGUL (`agul-app/1`)** renders live telemetry, queue charts, and autonomy readiness.
/// - **A2UI v0.8** renders each Studio Work Item as an interactive Drive Card
///   (`Drive with AGY ACP (Local)` & `Dispatch via Studio Fleet`).
class StudioDriveView extends StatefulWidget {
  const StudioDriveView({super.key, required this.viewModel});

  final StudioShellViewModel viewModel;

  @override
  State<StudioDriveView> createState() => _StudioDriveViewState();
}

class _StudioDriveViewState extends State<StudioDriveView> {
  late final TextEditingController _orgController;
  late final TextEditingController _nameController;
  final TextEditingController _codeController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _orgController = TextEditingController(text: widget.viewModel.fleetOrgId);
    _nameController =
        TextEditingController(text: widget.viewModel.fleetComputerName);
  }

  @override
  void dispose() {
    _orgController.dispose();
    _nameController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    final theme = Theme.of(context);
    final missionAgul = StudioDynamicUiBuilder.buildMissionControlAgul(
      workItems: vm.workItems,
      fleetOnline: vm.fleetOnline,
      acpConnected: vm.acpConnected,
      continuousDriveOn: vm.continuousDriveEnabled,
      fleetTasksCompleted: vm.fleetTasksCompleted,
      localActiveSlots: vm.activeWorkSlotCount,
      maxConcurrency: vm.maxConcurrency,
      autoRunsLastHour: vm.autoRunsInLastHour,
      maxAutoRunsPerHour: vm.maxAutoRunsPerHour,
      localAcpTurns: vm.totalAcpPromptsSent,
      serverWorkflowCalls: vm.serverWorkflowCallsCount,
      autoDriveMode: vm.autoDriveMode,
    );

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
                      Icons.rocket_launch_rounded,
                      color: vm.fleetOnline
                          ? const Color(0xFF10B981)
                          : theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '2-Way Studio Drive & Fleet Node (AGUL + A2UI + AGY ACP)',
                        style: theme.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Chip(
                      label: Text(
                        vm.fleetOnline
                            ? 'FLEET ONLINE · ${vm.fleetCredential?.computerId.substring(0, (vm.fleetCredential?.computerId.length ?? 0).clamp(0, 8))}'
                            : 'FLEET STANDBY',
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
                    if (vm.organizations.isNotEmpty)
                      SizedBox(
                        width: 260,
                        child: DropdownButtonFormField<String>(
                          initialValue: vm.organizations
                                  .any((o) => o.id == vm.fleetOrgId)
                              ? vm.fleetOrgId
                              : vm.organizations.first.id,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Studio Organization',
                          ),
                          items: vm.organizations
                              .map(
                                (o) => DropdownMenuItem<String>(
                                  value: o.id,
                                  child: Text(
                                    '${o.name} (#${o.id})',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(growable: false),
                          onChanged: (v) {
                            if (v != null) {
                              _orgController.text = v;
                              vm.updateFleetSettings(organizationId: v);
                            }
                          },
                        ),
                      )
                    else
                      SizedBox(
                        width: 240,
                        child: TextField(
                          controller: _orgController,
                          decoration: const InputDecoration(
                            labelText: 'Organization ID (auto via MCP)',
                            hintText: 'Numeric ID, e.g. 58',
                          ),
                          onChanged: (v) =>
                              vm.updateFleetSettings(organizationId: v),
                        ),
                      ),
                    if (!vm.mcpConnected && vm.mcpSupportsBrowserLogin)
                      OutlinedButton.icon(
                        onPressed: vm.mcpBusy ? null : vm.signInMcpWithBrowser,
                        icon: const Icon(Icons.login_rounded, size: 18),
                        label: const Text('Sign in MCP v2'),
                      ),
                    SizedBox(
                      width: 220,
                      child: TextField(
                        controller: _nameController,
                        decoration: const InputDecoration(
                          labelText: 'Fleet Computer Name',
                        ),
                        onChanged: (v) =>
                            vm.updateFleetSettings(computerName: v),
                      ),
                    ),
                    SizedBox(
                      width: 190,
                      child: TextField(
                        controller: _codeController,
                        decoration: const InputDecoration(
                          labelText: 'Enroll Code (optional)',
                          hintText: 'Auto via MCP v2',
                        ),
                      ),
                    ),
                    if (!vm.fleetOnline)
                      FilledButton.icon(
                        onPressed: (!vm.fleetSupported || vm.fleetBusy)
                            ? null
                            : () => vm.enableFleetNode(
                                  manualEnrollCode: _codeController.text,
                                ),
                        icon: const Icon(Icons.sensors_rounded, size: 18),
                        label: const Text('Enable Fleet Node'),
                      )
                    else
                      OutlinedButton.icon(
                        onPressed: vm.disableFleetNode,
                        icon: const Icon(Icons.stop_circle_outlined, size: 18),
                        label: const Text('Stop Fleet Node'),
                      ),
                    SizedBox(
                      width: 195,
                      child: DropdownButtonFormField<String>(
                        initialValue: vm.autoDriveMode,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Workflow Mode',
                        ),
                        items: const <DropdownMenuItem<String>>[
                          DropdownMenuItem<String>(
                            value: 'server_first',
                            child: Text('Server-First (0 tok)'),
                          ),
                          DropdownMenuItem<String>(
                            value: 'local_acp',
                            child: Text('Local AGY ACP'),
                          ),
                        ],
                        onChanged: (m) {
                          if (m != null) {
                            vm.updateAcpSettings(autoDriveMode: m);
                          }
                        },
                      ),
                    ),
                    SizedBox(
                      width: 136,
                      child: DropdownButtonFormField<int>(
                        initialValue: const <int>[3, 6, 12, 20]
                                .contains(vm.maxAutoRunsPerHour)
                            ? vm.maxAutoRunsPerHour
                            : 6,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Auto Cap/hr',
                        ),
                        items: const <int>[3, 6, 12, 20]
                            .map(
                              (n) => DropdownMenuItem<int>(
                                value: n,
                                child: Text('$n / hr'),
                              ),
                            )
                            .toList(growable: false),
                        onChanged: (n) {
                          if (n != null) {
                            vm.updateAcpSettings(maxAutoRunsPerHour: n);
                          }
                        },
                      ),
                    ),
                    SizedBox(
                      width: 156,
                      child: DropdownButtonFormField<int>(
                        initialValue: vm.maxConcurrency,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Parallel Slots',
                        ),
                        items: const <int>[1, 2, 3, 4, 5, 6]
                            .map(
                              (n) => DropdownMenuItem<int>(
                                value: n,
                                child: Text('$n slots'),
                              ),
                            )
                            .toList(growable: false),
                        onChanged: (n) {
                          if (n != null) {
                            vm.updateAcpSettings(maxConcurrency: n);
                          }
                        },
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: (vm.acpConnected && vm.availableWorkSlots > 0)
                          ? () => vm.driveQueuedWorkItemsParallel()
                          : null,
                      icon: const Icon(Icons.bolt_rounded, size: 18),
                      label: Text(
                        'Drive Parallel (${vm.availableWorkSlots}/${vm.maxConcurrency})',
                      ),
                    ),
                    FilterChip(
                      label: Text(
                        'Continuous Auto-Drive (${vm.autoRunsInLastHour}/${vm.maxAutoRunsPerHour})',
                      ),
                      selected: vm.continuousDriveEnabled,
                      onSelected: vm.toggleContinuousDrive,
                    ),
                    IconButton(
                      tooltip: 'Refresh Work Items via MCP v2',
                      onPressed: vm.mcpBusy ? null : vm.refreshWorkItems,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ],
                ),
                if (vm.fleetError != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    vm.fleetError!,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.error),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 860;
              final leftColumn = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    'Live AGUL Telemetry (`agul-app/1`)',
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  AgulResultView(
                    nodes: missionAgul.spec.resultView,
                    data: missionAgul.data,
                  ),
                  if (vm.fleetTasks.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      'Recent Fleet Tasks Driven by Studio (${vm.fleetTasks.length})',
                      style: theme.textTheme.labelLarge,
                    ),
                    const SizedBox(height: 6),
                    for (final task in vm.fleetTasks.take(5))
                      Card(
                        child: ListTile(
                          dense: true,
                          title: Text('${task.toolName} · ${task.taskId}'),
                          subtitle: Text(
                            task.output.isNotEmpty
                                ? task.output
                                : task.promptText,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Chip(label: Text(task.status)),
                        ),
                      ),
                  ],
                ],
              );

              final rightColumn = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          'Dynamic A2UI Work Item Cards (${vm.workItems.length})',
                          style: theme.textTheme.labelLarge,
                        ),
                      ),
                      Text(
                        vm.mcpConnected
                            ? 'Live from Studio MCP v2'
                            : 'Sample queue (Sign in MCP for live)',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (final item in vm.workItems) ...<Widget>[
                    A2uiSurfaceRenderer(
                      surface: vm.resolveInlineSurface(
                        StudioDynamicUiBuilder.buildWorkItemDriveSurface(
                          item,
                          canDrive: vm.acpConnected &&
                              (vm.availableWorkSlots > 0 ||
                                  vm.drivingWorkItemIds.contains(item.id)),
                          isDriving: vm.drivingWorkItemIds.contains(item.id),
                          mcpConnected: vm.mcpConnected,
                          onCooldown: vm.isWorkItemOnCooldown(item.id),
                        ),
                      ),
                      onUserAction: vm.handleDriveCardAction,
                      onDataChanged: vm.updateInlineA2uiData,
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
              );

              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    SizedBox(
                      width: 390,
                      child: SingleChildScrollView(child: leftColumn),
                    ),
                    const SizedBox(width: 16),
                    Expanded(child: SingleChildScrollView(child: rightColumn)),
                  ],
                );
              }

              return SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    leftColumn,
                    const SizedBox(height: 12),
                    rightColumn,
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

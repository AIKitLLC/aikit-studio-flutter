import 'package:material_ui/material_ui.dart';

import '../../../core/a2ui/a2ui_surface_renderer.dart';
import '../view_models/studio_shell_view_model.dart';

/// Workspace 4: Live A2UI v0.8 Declarative Agent-to-UI Surfaces.
/// Demonstrates WHY suggestion approval (#7808), Tier B tool approval (SEC-40),
/// and a live JSONL injector that updates native Flutter surfaces in real time.
class A2uiSurfacesView extends StatefulWidget {
  const A2uiSurfacesView({super.key, required this.viewModel});

  final StudioShellViewModel viewModel;

  @override
  State<A2uiSurfacesView> createState() => _A2uiSurfacesViewState();
}

class _A2uiSurfacesViewState extends State<A2uiSurfacesView> {
  final TextEditingController _jsonlController = TextEditingController(
    text:
        '{"surfaceUpdate":{"surfaceId":"retro-score","components":[{"id":"root","component":{"Card":{"child":"c"}}},{"id":"c","component":{"Column":{"children":{"explicitList":["h","m"]}}}},{"id":"h","component":{"Text":{"text":{"literalString":"Self-Learning Retro (#8)"},"usageHint":"h3"}}},{"id":"m","component":{"Badge":{"text":{"path":"/status"},"tone":"success"}}}]}}\n'
        '{"dataModelUpdate":{"surfaceId":"retro-score","contents":[{"key":"status","valueString":"6/6 Schedules Green · 0× 429"}]}}\n'
        '{"beginRendering":{"surfaceId":"retro-score","root":"root"}}',
  );
  String? _injectError;

  @override
  void dispose() {
    _jsonlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    final theme = Theme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 860;
        final surfacesList = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (final surface in vm.a2uiSurfaces) ...<Widget>[
              A2uiSurfaceRenderer(
                surface: surface,
                onDataChanged: vm.handleA2uiDataChange,
                onUserAction: vm.handleA2uiUserAction,
              ),
              const SizedBox(height: 12),
            ],
          ],
        );

        final inspector = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Inject A2UI v0.8 JSONL Messages',
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _jsonlController,
                      maxLines: 5,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                    ),
                    if (_injectError != null) ...<Widget>[
                      const SizedBox(height: 6),
                      Text(
                        _injectError!,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.error),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.icon(
                        onPressed: () {
                          final err = vm.injectA2uiJsonl(_jsonlController.text);
                          setState(() => _injectError = err);
                        },
                        icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                        label: const Text('Apply A2UI JSONL'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Emitted `userAction` Events (${vm.a2uiActionLog.length})',
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    if (vm.a2uiActionLog.isEmpty)
                      Text(
                        'Interact with any A2UI surface to inspect the A2UI v0.8 client-to-server `userAction` payload.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      )
                    else
                      for (final log in vm.a2uiActionLog.take(5))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: SelectableText(
                            log,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            ),
          ],
        );

        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(flex: 6, child: SingleChildScrollView(child: surfacesList)),
              const SizedBox(width: 16),
              Expanded(flex: 5, child: SingleChildScrollView(child: inspector)),
            ],
          );
        }

        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              surfacesList,
              const SizedBox(height: 12),
              inspector,
            ],
          ),
        );
      },
    );
  }
}

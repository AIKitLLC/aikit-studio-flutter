import 'package:material_ui/material_ui.dart';

import '../../../core/agul/agul_renderer.dart';
import '../view_models/studio_shell_view_model.dart';

/// Workspace 3: Live AGUL (`agul-app/1`) Native Flutter Renderer Playground.
/// Renders deterministic schema-driven input forms and all 10 `agul-app/1`
/// result widgets without any webview or runtime HTML generation.
class AgulSandboxView extends StatelessWidget {
  const AgulSandboxView({super.key, required this.viewModel});

  final StudioShellViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final spec = viewModel.agulSpec;
    final theme = Theme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 820;
        final formCard = Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Chip(label: Text(spec.specVersion)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        spec.title,
                        style: theme.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                if (spec.pain.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    spec.pain,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                const Divider(height: 24),
                AgulSchemaForm(
                  schema: spec.inputSchema,
                  initialValues: spec.inputExample,
                  submitLabel: 'Evaluate AGUL View',
                  onSubmit: viewModel.runAgulApp,
                ),
              ],
            ),
          ),
        );

        final resultPanel = AgulResultView(
          nodes: spec.resultView,
          data: viewModel.agulResultData,
          onActionTap: (node) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('AGUL action tapped: ${node.label ?? node.widget}')),
            );
          },
        );

        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(width: 380, child: SingleChildScrollView(child: formCard)),
              const SizedBox(width: 16),
              Expanded(child: SingleChildScrollView(child: resultPanel)),
            ],
          );
        }

        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              formCard,
              const SizedBox(height: 16),
              resultPanel,
            ],
          ),
        );
      },
    );
  }
}

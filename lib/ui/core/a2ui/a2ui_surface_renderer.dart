import 'package:material_ui/material_ui.dart';

import '../../../domain/models/a2ui_models.dart';

/// Native Flutter renderer for A2UI v0.8 declarative surfaces
/// (`a2ui.org:standard_catalog_0_8_0`).
///
/// Renders `Column`, `Row`, `Card`, `Text`, `Button`, `TextField`, `CheckBox`,
/// `MultipleChoice`, `Divider`, `Icon`, and `Badge` directly into native Flutter
/// widgets, resolving `BoundValue` pointers against [surface.dataModel] and
/// emitting A2UI v0.8 `userAction` payloads via [onUserAction].
class A2uiSurfaceRenderer extends StatelessWidget {
  const A2uiSurfaceRenderer({
    super.key,
    required this.surface,
    required this.onUserAction,
    this.onDataChanged,
  });

  final A2uiSurfaceState surface;
  final ValueChanged<A2uiUserAction> onUserAction;
  final void Function(String surfaceId, String path, Object? value)?
      onDataChanged;

  @override
  Widget build(BuildContext context) {
    final rootId = surface.rootId;
    if (!surface.isRendering || rootId == null) {
      return const SizedBox.shrink();
    }
    final root = surface.components[rootId];
    if (root == null) return const SizedBox.shrink();
    return _buildComponent(context, root);
  }

  Widget _buildComponent(BuildContext context, A2uiComponent component) {
    final props = component.props;
    final theme = Theme.of(context);

    switch (component.type) {
      case 'Column':
        final children = _resolveExplicitChildren(props);
        return Column(
          crossAxisAlignment: _crossAxis(props['alignment']?.toString()),
          mainAxisSize: MainAxisSize.min,
          children: children
              .map((child) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _buildComponent(context, child),
                  ))
              .toList(growable: false),
        );

      case 'Row':
        final children = _resolveExplicitChildren(props);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: children.map((child) {
            final widget = Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _buildComponent(context, child),
            );
            if (child.weight != null && child.weight! > 0) {
              return Expanded(
                flex: (child.weight! * 10).round().clamp(1, 100),
                child: widget,
              );
            }
            return Flexible(child: widget);
          }).toList(growable: false),
        );

      case 'Card':
        final childId = props['child']?.toString();
        final child = childId != null ? surface.components[childId] : null;
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: child != null
                ? _buildComponent(context, child)
                : const SizedBox.shrink(),
          ),
        );

      case 'Text':
        final text = A2uiSurfaceStore.resolveBoundValue(
              props['text'],
              surface.dataModel,
            )?.toString() ??
            '';
        final hint = props['usageHint']?.toString();
        return Text(text, style: _textStyleForHint(theme, hint));

      case 'Badge':
        final text = A2uiSurfaceStore.resolveBoundValue(
              props['text'],
              surface.dataModel,
            )?.toString() ??
            '';
        final tone = props['tone']?.toString();
        final color = tone == 'success'
            ? const Color(0xFF10B981)
            : tone == 'warning'
                ? const Color(0xFFF59E0B)
                : tone == 'danger'
                    ? const Color(0xFFF43F5E)
                    : theme.colorScheme.primary;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: color.withValues(alpha: 0.4)),
          ),
          child: Text(
            text,
            style: theme.textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        );

      case 'Button':
        final childId = props['child']?.toString();
        final childComp = childId != null ? surface.components[childId] : null;
        final isPrimary = props['primary'] == true;
        final childWidget = childComp != null
            ? _buildComponent(context, childComp)
            : Text(props['label']?.toString() ?? 'Action');

        void handlePress() {
          final action = props['action'] is Map
              ? Map<String, dynamic>.from(props['action'] as Map)
              : const <String, dynamic>{};
          final name = (action['name'] ?? component.id).toString();
          final ctx = <String, dynamic>{};
          final rawContext = action['context'];
          if (rawContext is List) {
            for (final entry in rawContext.whereType<Map>()) {
              final k = (entry['key'] ?? '').toString();
              if (k.isEmpty) continue;
              ctx[k] = A2uiSurfaceStore.resolveBoundValue(
                entry['value'],
                surface.dataModel,
              );
            }
          }
          onUserAction(
            A2uiUserAction(
              name: name,
              surfaceId: surface.surfaceId,
              sourceComponentId: component.id,
              timestamp: DateTime.now().toUtc(),
              context: ctx,
            ),
          );
        }

        if (isPrimary) {
          return FilledButton(onPressed: handlePress, child: childWidget);
        }
        return OutlinedButton(onPressed: handlePress, child: childWidget);

      case 'TextField':
        final label = A2uiSurfaceStore.resolveBoundValue(
              props['label'],
              surface.dataModel,
            )?.toString() ??
            '';
        final textBinding = props['text'];
        final path = textBinding is Map ? textBinding['path']?.toString() : null;
        final current = A2uiSurfaceStore.resolveBoundValue(
              textBinding,
              surface.dataModel,
            )?.toString() ??
            '';
        return _A2uiBoundTextField(
          key: ValueKey<String>('${surface.surfaceId}:${component.id}'),
          label: label,
          initialValue: current,
          onChanged: (value) {
            if (path != null && onDataChanged != null) {
              onDataChanged!(surface.surfaceId, path, value);
            }
          },
        );

      case 'CheckBox':
        final label = A2uiSurfaceStore.resolveBoundValue(
              props['label'],
              surface.dataModel,
            )?.toString() ??
            '';
        final valBinding = props['value'];
        final path = valBinding is Map ? valBinding['path']?.toString() : null;
        final checked = A2uiSurfaceStore.resolveBoundValue(
              valBinding,
              surface.dataModel,
            ) ==
            true;
        return CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(label),
          value: checked,
          onChanged: (val) {
            if (path != null && onDataChanged != null) {
              onDataChanged!(surface.surfaceId, path, val ?? false);
            }
          },
        );

      case 'MultipleChoice':
        final options = props['options'] is List
            ? (props['options'] as List).whereType<Map>().toList(growable: false)
            : const <Map<dynamic, dynamic>>[];
        final selBinding = props['selections'];
        final path = selBinding is Map ? selBinding['path']?.toString() : null;
        final current = A2uiSurfaceStore.resolveBoundValue(
          selBinding,
          surface.dataModel,
        )?.toString();
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: options.map((opt) {
            final val = (opt['value'] ?? '').toString();
            final lbl = A2uiSurfaceStore.resolveBoundValue(
                  opt['label'],
                  surface.dataModel,
                )?.toString() ??
                val;
            return ChoiceChip(
              label: Text(lbl),
              selected: current == val,
              onSelected: (selected) {
                if (selected && path != null && onDataChanged != null) {
                  onDataChanged!(surface.surfaceId, path, val);
                }
              },
            );
          }).toList(growable: false),
        );

      case 'ProgressBar':
        final label = A2uiSurfaceStore.resolveBoundValue(
              props['label'],
              surface.dataModel,
            )?.toString() ??
            '';
        final rawVal = A2uiSurfaceStore.resolveBoundValue(
          props['value'],
          surface.dataModel,
        );
        final progress =
            rawVal is num ? rawVal.toDouble().clamp(0.0, 1.0) : null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (label.isNotEmpty) ...<Widget>[
              Text(label, style: theme.textTheme.labelSmall),
              const SizedBox(height: 6),
            ],
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(value: progress, minHeight: 8),
            ),
          ],
        );

      case 'CodeBlock':
        final code = A2uiSurfaceStore.resolveBoundValue(
              props['code'] ?? props['text'],
              surface.dataModel,
            )?.toString() ??
            '';
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: SelectableText(
            code,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
        );

      case 'Slider':
        final label = A2uiSurfaceStore.resolveBoundValue(
              props['label'],
              surface.dataModel,
            )?.toString() ??
            '';
        final valBinding = props['value'];
        final path = valBinding is Map ? valBinding['path']?.toString() : null;
        final min = (props['min'] as num?)?.toDouble() ?? 0.0;
        final max = (props['max'] as num?)?.toDouble() ?? 100.0;
        final raw = A2uiSurfaceStore.resolveBoundValue(
          valBinding,
          surface.dataModel,
        );
        final current =
            (raw is num ? raw.toDouble() : min).clamp(min, max).toDouble();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              label.isEmpty
                  ? current.toStringAsFixed(0)
                  : '$label: ${current.toStringAsFixed(0)}',
              style: theme.textTheme.labelMedium,
            ),
            Slider(
              value: current,
              min: min,
              max: max,
              onChanged: (next) {
                if (path != null && onDataChanged != null) {
                  onDataChanged!(surface.surfaceId, path, next);
                }
              },
            ),
          ],
        );

      case 'Divider':
        return const Divider(height: 16);

      case 'Icon':
        final name = A2uiSurfaceStore.resolveBoundValue(
              props['name'],
              surface.dataModel,
            )?.toString() ??
            'bolt';
        return Icon(_resolveIcon(name), size: 20, color: theme.colorScheme.primary);

      default:
        return const SizedBox.shrink();
    }
  }

  List<A2uiComponent> _resolveExplicitChildren(Map<String, dynamic> props) {
    final children = props['children'];
    if (children is Map && children['explicitList'] is List) {
      return (children['explicitList'] as List)
          .map((id) => surface.components[id.toString()])
          .whereType<A2uiComponent>()
          .toList(growable: false);
    }
    return const <A2uiComponent>[];
  }

  static CrossAxisAlignment _crossAxis(String? alignment) {
    switch (alignment) {
      case 'center':
        return CrossAxisAlignment.center;
      case 'end':
        return CrossAxisAlignment.end;
      case 'stretch':
        return CrossAxisAlignment.stretch;
      default:
        return CrossAxisAlignment.start;
    }
  }

  static TextStyle? _textStyleForHint(ThemeData theme, String? hint) {
    switch (hint) {
      case 'h1':
        return theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold);
      case 'h2':
        return theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold);
      case 'h3':
        return theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600);
      case 'caption':
        return theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        );
      default:
        return theme.textTheme.bodyMedium;
    }
  }

  static IconData _resolveIcon(String name) {
    switch (name) {
      case 'shield':
      case 'security':
        return Icons.verified_user_outlined;
      case 'check':
        return Icons.check_circle_outline;
      case 'warning':
        return Icons.warning_amber_rounded;
      case 'sparkle':
      case 'auto_awesome':
        return Icons.auto_awesome;
      default:
        return Icons.bolt_rounded;
    }
  }
}

class _A2uiBoundTextField extends StatefulWidget {
  const _A2uiBoundTextField({
    super.key,
    required this.label,
    required this.initialValue,
    required this.onChanged,
  });

  final String label;
  final String initialValue;
  final ValueChanged<String> onChanged;

  @override
  State<_A2uiBoundTextField> createState() => _A2uiBoundTextFieldState();
}

class _A2uiBoundTextFieldState extends State<_A2uiBoundTextField> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      decoration: InputDecoration(labelText: widget.label),
      onChanged: widget.onChanged,
    );
  }
}

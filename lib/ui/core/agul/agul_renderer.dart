import 'package:material_ui/material_ui.dart';

import '../../../domain/models/agul_models.dart';

/// Native Flutter schema-driven form renderer for AGUL (`x-agul-*`) and
/// Studio MCP v2 JSON Schemas.
class AgulSchemaForm extends StatefulWidget {
  const AgulSchemaForm({
    super.key,
    required this.schema,
    this.initialValues = const <String, dynamic>{},
    this.submitLabel = 'Run',
    this.isSubmitting = false,
    required this.onSubmit,
  });

  final Map<String, dynamic> schema;
  final Map<String, dynamic> initialValues;
  final String submitLabel;
  final bool isSubmitting;
  final ValueChanged<Map<String, dynamic>> onSubmit;

  @override
  State<AgulSchemaForm> createState() => _AgulSchemaFormState();
}

class _AgulSchemaFormState extends State<AgulSchemaForm> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late Map<String, dynamic> _values;
  final Map<String, TextEditingController> _controllers =
      <String, TextEditingController>{};

  @override
  void initState() {
    super.initState();
    _initValues();
  }

  @override
  void didUpdateWidget(covariant AgulSchemaForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.schema != widget.schema ||
        oldWidget.initialValues != widget.initialValues) {
      _disposeControllers();
      _initValues();
    }
  }

  void _initValues() {
    _values = Map<String, dynamic>.from(widget.initialValues);
    final props = _extractFlatProperties(widget.schema);
    for (final entry in props.entries) {
      final field = entry.value;
      if (!_values.containsKey(entry.key) && field.containsKey('default')) {
        _values[entry.key] = field['default'];
      }
      final current = _values[entry.key];
      _controllers[entry.key] = TextEditingController(
        text: current == null ? '' : current.toString(),
      );
    }
  }

  void _disposeControllers() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    _controllers.clear();
  }

  @override
  void dispose() {
    _disposeControllers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final props = _extractFlatProperties(widget.schema);
    final requiredSet = _extractRequiredSet(widget.schema);

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (props.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'No parameters required for this operation.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ),
          for (final entry in props.entries) ...<Widget>[
            _buildField(
              context,
              keyName: entry.key,
              fieldSchema: entry.value,
              isRequired: requiredSet.contains(entry.key),
            ),
            const SizedBox(height: 12),
          ],
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: widget.isSubmitting ? null : _handleSubmit,
              icon: widget.isSubmitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.play_arrow_rounded, size: 18),
              label: Text(widget.submitLabel),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildField(
    BuildContext context, {
    required String keyName,
    required Map<String, dynamic> fieldSchema,
    required bool isRequired,
  }) {
    final title = (fieldSchema['title'] ?? keyName).toString();
    final label = isRequired ? '$title *' : title;
    final placeholder = fieldSchema['x-agul-placeholder']?.toString() ??
        fieldSchema['description']?.toString();
    final unit = fieldSchema['x-agul-unit']?.toString();
    final widgetHint = fieldSchema['x-agul-widget']?.toString();
    final type = fieldSchema['type']?.toString() ?? 'string';

    // 1. x-agul-widget: choice-cards OR enum choices
    final choices = _readChoices(fieldSchema);
    if (widgetHint == 'choice-cards' || choices.isNotEmpty) {
      final selected = _values[keyName]?.toString();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(label, style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: choices.map((choice) {
              final value = choice['value'] ?? '';
              final display = choice['label'] ?? value;
              final isSelected = selected == value;
              return ChoiceChip(
                label: Text(display),
                selected: isSelected,
                onSelected: (picked) {
                  setState(() {
                    _values[keyName] = picked ? value : null;
                  });
                },
              );
            }).toList(growable: false),
          ),
        ],
      );
    }

    // 2. Boolean switch
    if (type == 'boolean') {
      final current = _values[keyName] == true;
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        subtitle: placeholder != null ? Text(placeholder) : null,
        value: current,
        onChanged: (val) => setState(() => _values[keyName] = val),
      );
    }

    // 3. String / Number / Integer text input
    final controller = _controllers.putIfAbsent(
      keyName,
      () => TextEditingController(text: _values[keyName]?.toString() ?? ''),
    );
    final isNumeric = type == 'number' || type == 'integer';

    return TextFormField(
      controller: controller,
      keyboardType: isNumeric
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      decoration: InputDecoration(
        labelText: label,
        hintText: placeholder,
        suffixText: unit,
      ),
      validator: (raw) {
        final text = (raw ?? '').trim();
        if (isRequired && text.isEmpty) {
          return '$title is required';
        }
        if (isNumeric && text.isNotEmpty && num.tryParse(text) == null) {
          return '$title must be a number';
        }
        return null;
      },
      onChanged: (raw) {
        final text = raw.trim();
        if (text.isEmpty) {
          _values.remove(keyName);
        } else if (type == 'integer') {
          _values[keyName] = int.tryParse(text) ?? text;
        } else if (type == 'number') {
          _values[keyName] = num.tryParse(text) ?? text;
        } else {
          _values[keyName] = text;
        }
      },
    );
  }

  void _handleSubmit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final payload = _reconstructNestedPayload(widget.schema, _values);
    widget.onSubmit(payload);
  }

  static List<Map<String, String>> _readChoices(Map<String, dynamic> field) {
    final agulChoices = field['x-agul-choices'];
    if (agulChoices is List) {
      return agulChoices.whereType<Map>().map((item) {
        final val = (item['value'] ?? '').toString();
        final lbl = (item['label'] ?? val).toString();
        return <String, String>{'value': val, 'label': lbl};
      }).toList(growable: false);
    }
    final enumList = field['enum'];
    if (enumList is List) {
      return enumList
          .map((e) => <String, String>{
                'value': e.toString(),
                'label': e.toString(),
              })
          .toList(growable: false);
    }
    return const <Map<String, String>>[];
  }

  /// Flattens top-level properties and Studio's `query`/`body` wrapper objects
  /// into dot-notated field keys (`query.limit`, `body.title`) for clean UX.
  static Map<String, Map<String, dynamic>> _extractFlatProperties(
    Map<String, dynamic> schema,
  ) {
    final out = <String, Map<String, dynamic>>{};
    final rawProps = schema['properties'];
    if (rawProps is! Map) return out;
    for (final entry in rawProps.entries) {
      final key = entry.key.toString();
      final val = entry.value;
      if (val is! Map) continue;
      final map = Map<String, dynamic>.from(val);
      if ((key == 'query' || key == 'body') &&
          map['type'] == 'object' &&
          map['properties'] is Map) {
        final nested = map['properties'] as Map;
        for (final sub in nested.entries) {
          if (sub.value is Map) {
            out['$key.${sub.key}'] = Map<String, dynamic>.from(sub.value as Map);
          }
        }
      } else {
        out[key] = map;
      }
    }
    return out;
  }

  static Set<String> _extractRequiredSet(Map<String, dynamic> schema) {
    final required = <String>{};
    if (schema['required'] is List) {
      for (final item in schema['required'] as List) {
        required.add(item.toString());
      }
    }
    final rawProps = schema['properties'];
    if (rawProps is Map) {
      for (final wrapper in const <String>['query', 'body']) {
        final sub = rawProps[wrapper];
        if (sub is Map && sub['required'] is List) {
          for (final item in sub['required'] as List) {
            required.add('$wrapper.$item');
          }
        }
      }
    }
    return required;
  }

  static Map<String, dynamic> _reconstructNestedPayload(
    Map<String, dynamic> schema,
    Map<String, dynamic> flatValues,
  ) {
    final out = <String, dynamic>{};
    for (final entry in flatValues.entries) {
      if (entry.value == null) continue;
      if (entry.key.contains('.')) {
        final parts = entry.key.split('.');
        final parent = parts.first;
        final child = parts.sublist(1).join('.');
        final bag = (out[parent] as Map<String, dynamic>?) ??
            <String, dynamic>{};
        bag[child] = entry.value;
        out[parent] = bag;
      } else {
        out[entry.key] = entry.value;
      }
    }
    return out;
  }
}

/// Native Flutter renderer for `agul-app/1` `result.view[]` nodes.
/// Supports all 10 official widgets: `headline`, `metric`, `chart`, `benchmark`,
/// `score-meter`, `actions`, `gate`, `cta`, `items`, `tips`.
class AgulResultView extends StatelessWidget {
  const AgulResultView({
    super.key,
    required this.nodes,
    required this.data,
    this.onActionTap,
  });

  final List<AgulViewNode> nodes;
  final Map<String, dynamic> data;
  final ValueChanged<AgulViewNode>? onActionTap;

  @override
  Widget build(BuildContext context) {
    final visible = nodes.where((n) => !n.hidden).toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final node in visible) ...<Widget>[
          _renderNode(context, node),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _renderNode(BuildContext context, AgulViewNode node) {
    final bound = resolveJsonPointer(data, node.bind);
    final theme = Theme.of(context);

    switch (node.widget) {
      case 'headline':
        return Text(
          (bound ?? node.label ?? '').toString(),
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        );

      case 'metric':
        final valueText = '${bound ?? '—'}';
        final compactValue = valueText.length > 10;
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: compactValue
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        node.label ?? node.bind ?? 'Metric',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        valueText,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: node.primary
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurface,
                        ),
                      ),
                    ],
                  )
                : Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          node.label ?? node.bind ?? 'Metric',
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          valueText,
                          textAlign: TextAlign.end,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: node.primary
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        );

      case 'score-meter':
        final score = (bound is num) ? bound.toDouble() : double.tryParse('$bound') ?? 0;
        final clamped = (score.clamp(0, 100)) / 100.0;
        final bandColor = score >= 80
            ? const Color(0xFF10B981)
            : score >= 50
                ? const Color(0xFFF59E0B)
                : const Color(0xFFF43F5E);
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        node.label ?? 'Score',
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    Text(
                      '${score.toStringAsFixed(0)} / 100',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: bandColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: clamped,
                    minHeight: 10,
                    color: bandColor,
                    backgroundColor: bandColor.withValues(alpha: 0.18),
                  ),
                ),
              ],
            ),
          ),
        );

      case 'benchmark':
        final map = bound is Map ? bound : const <String, dynamic>{};
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      node.label ?? 'Benchmark',
                      style: theme.textTheme.labelMedium,
                    ),
                    Text(
                      '${map['current'] ?? bound ?? '—'}',
                      style: theme.textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                Chip(
                  label: Text('Target: ${map['target'] ?? '100%'}'),
                ),
              ],
            ),
          ),
        );

      case 'chart':
        final series = bound is List ? bound : const <dynamic>[];
        final numeric = series
            .map((e) => e is Map ? (e['value'] as num?)?.toDouble() ?? 0 : (e as num?)?.toDouble() ?? 0)
            .toList(growable: false);
        final peak = numeric.isEmpty
            ? 1.0
            : numeric.reduce((a, b) => a > b ? a : b).clamp(1.0, double.infinity);
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(node.label ?? 'Trend', style: theme.textTheme.titleSmall),
                const SizedBox(height: 10),
                SizedBox(
                  height: 76,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: List<Widget>.generate(series.length, (i) {
                      final label = series[i] is Map
                          ? (series[i]['label'] ?? '$i').toString()
                          : '#${i + 1}';
                      final frac = (numeric[i] / peak).clamp(0.08, 1.0);
                      return Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: <Widget>[
                              Expanded(
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: FractionallySizedBox(
                                    heightFactor: frac,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: theme.colorScheme.primary,
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                label,
                                style: theme.textTheme.labelSmall,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ),
                ),
              ],
            ),
          ),
        );

      case 'items':
      case 'tips':
      case 'actions':
        final list = bound is List ? bound : const <dynamic>[];
        final capped = node.max != null && list.length > node.max!
            ? list.take(node.max!).toList(growable: false)
            : list;
        final icon = node.widget == 'tips'
            ? Icons.lightbulb_outline_rounded
            : node.widget == 'actions'
                ? Icons.bolt_rounded
                : Icons.check_circle_outline_rounded;
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  node.label ?? node.widget.toUpperCase(),
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                for (final item in capped)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Icon(icon, size: 18, color: theme.colorScheme.primary),
                        const SizedBox(width: 8),
                        Expanded(child: Text(item.toString())),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );

      case 'gate':
        return Card(
          color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.35),
          child: ListTile(
            leading: const Icon(Icons.lock_outline_rounded),
            title: Text(node.label ?? 'Unlock full report'),
            subtitle: node.reason != null ? Text(node.reason!) : null,
            trailing: FilledButton(
              onPressed: onActionTap == null ? null : () => onActionTap!(node),
              child: Text(node.cta ?? 'Continue'),
            ),
          ),
        );

      case 'cta':
        return Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonalIcon(
            onPressed: onActionTap == null ? null : () => onActionTap!(node),
            icon: const Icon(Icons.arrow_forward_rounded, size: 18),
            label: Text(node.cta ?? node.label ?? 'Open'),
          ),
        );

      default:
        // Per `docs/aikit-studio/use-cases.feature`: unknown widgets are skipped cleanly.
        debugPrint('agul.unknown_widget: ${node.widget}');
        return const SizedBox.shrink();
    }
  }
}

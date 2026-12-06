import 'package:flutter/foundation.dart';

/// Pure Dart model for AI Kit Studio's `agul-app/1` specification
/// (`docs/aikit-studio/contracts/agul-app-1.schema.json`).
@immutable
class AgulAppSpec {
  const AgulAppSpec({
    required this.specVersion,
    required this.slug,
    required this.title,
    this.pain = '',
    this.kind = 'tool',
    this.primaryColorHex,
    required this.inputSchema,
    this.inputExample = const <String, dynamic>{},
    this.primaryFields = const <String>[],
    required this.resultView,
  });

  final String specVersion;
  final String slug;
  final String title;
  final String pain;
  final String kind;
  final String? primaryColorHex;
  final Map<String, dynamic> inputSchema;
  final Map<String, dynamic> inputExample;
  final List<String> primaryFields;
  final List<AgulViewNode> resultView;

  factory AgulAppSpec.fromJson(Map<String, dynamic> json) {
    final app = _asMap(json['app']);
    final branding = _asMap(app['branding']);
    final input = _asMap(json['input']);
    final result = _asMap(json['result']);
    final viewList = result['view'];

    return AgulAppSpec(
      specVersion: (json['specVersion'] ?? 'agul-app/1').toString(),
      slug: (app['slug'] ?? 'custom-app').toString(),
      title: (app['title'] ?? 'AGUL App').toString(),
      pain: (app['pain'] ?? '').toString(),
      kind: (app['kind'] ?? 'tool').toString(),
      primaryColorHex: branding['primaryColor']?.toString(),
      inputSchema: _asMap(input['schema']),
      inputExample: _asMap(input['example']),
      primaryFields: (input['primaryFields'] is List)
          ? (input['primaryFields'] as List)
              .map((e) => e.toString())
              .toList(growable: false)
          : const <String>[],
      resultView: viewList is List
          ? viewList
              .whereType<Map>()
              .map((e) => AgulViewNode.fromJson(Map<String, dynamic>.from(e)))
              .toList(growable: false)
          : const <AgulViewNode>[],
    );
  }
}

/// One node in `result.view[]` from `agul-app/1`.
@immutable
class AgulViewNode {
  const AgulViewNode({
    required this.widget,
    this.bind,
    this.label,
    this.cta,
    this.type,
    this.kind,
    this.reason,
    this.path,
    this.href,
    this.url,
    this.primary = false,
    this.hidden = false,
    this.max,
    this.schema,
  });

  final String widget;
  final String? bind;
  final String? label;
  final String? cta;
  final String? type;
  final String? kind;
  final String? reason;
  final String? path;
  final String? href;
  final String? url;
  final bool primary;
  final bool hidden;
  final int? max;
  final Map<String, dynamic>? schema;

  factory AgulViewNode.fromJson(Map<String, dynamic> json) {
    return AgulViewNode(
      widget: (json['widget'] ?? '').toString(),
      bind: json['bind']?.toString(),
      label: json['label']?.toString(),
      cta: json['cta']?.toString(),
      type: json['type']?.toString(),
      kind: json['kind']?.toString(),
      reason: json['reason']?.toString(),
      path: json['path']?.toString(),
      href: json['href']?.toString(),
      url: json['url']?.toString(),
      primary: json['primary'] == true,
      hidden: json['hidden'] == true,
      max: (json['max'] as num?)?.toInt(),
      schema: json['schema'] is Map
          ? Map<String, dynamic>.from(json['schema'] as Map)
          : null,
    );
  }
}

/// Resolves an RFC 6901 JSON Pointer (e.g. `/score/total` or `/items/0`) against [data].
Object? resolveJsonPointer(Object? data, String? pointer) {
  if (pointer == null || pointer.isEmpty || pointer == '/') return data;
  final normalized = pointer.startsWith('/') ? pointer.substring(1) : pointer;
  final segments = normalized.split('/');
  Object? current = data;
  for (final raw in segments) {
    final segment = raw.replaceAll('~1', '/').replaceAll('~0', '~');
    if (current is Map) {
      current = current[segment];
    } else if (current is List) {
      final index = int.tryParse(segment);
      if (index == null || index < 0 || index >= current.length) return null;
      current = current[index];
    } else {
      return null;
    }
  }
  return current;
}

Map<String, dynamic> _asMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return const <String, dynamic>{};
}

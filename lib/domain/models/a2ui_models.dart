import 'package:flutter/foundation.dart';

/// Pure Dart model for the A2UI v0.8 declarative Agent-to-UI protocol
/// (`server_to_client.json` & `client_to_server.json`).
@immutable
class A2uiComponent {
  const A2uiComponent({
    required this.id,
    required this.type,
    required this.props,
    this.weight,
  });

  final String id;
  final String type;
  final Map<String, dynamic> props;
  final double? weight;

  factory A2uiComponent.fromJson(Map<String, dynamic> json) {
    final compRaw = json['component'];
    final compMap = compRaw is Map
        ? Map<String, dynamic>.from(compRaw)
        : const <String, dynamic>{};
    final entry = compMap.entries.isNotEmpty ? compMap.entries.first : null;
    final props = entry?.value is Map
        ? Map<String, dynamic>.from(entry!.value as Map)
        : const <String, dynamic>{};

    return A2uiComponent(
      id: (json['id'] ?? '').toString(),
      type: entry?.key ?? 'Unknown',
      props: props,
      weight: (json['weight'] as num?)?.toDouble(),
    );
  }
}

/// Client-to-server `userAction` payload matching A2UI v0.8 `client_to_server.json`.
@immutable
class A2uiUserAction {
  const A2uiUserAction({
    required this.name,
    required this.surfaceId,
    required this.sourceComponentId,
    required this.timestamp,
    this.context = const <String, dynamic>{},
  });

  final String name;
  final String surfaceId;
  final String sourceComponentId;
  final DateTime timestamp;
  final Map<String, dynamic> context;

  Map<String, dynamic> toEnvelopeJson() => <String, dynamic>{
        'userAction': <String, dynamic>{
          'name': name,
          'surfaceId': surfaceId,
          'sourceComponentId': sourceComponentId,
          'timestamp': timestamp.toUtc().toIso8601String(),
          'context': context,
        },
      };
}

/// Mutable-free snapshot of a single A2UI surface managed by [A2uiSurfaceStore].
@immutable
class A2uiSurfaceState {
  const A2uiSurfaceState({
    required this.surfaceId,
    this.rootId,
    this.catalogId = 'a2ui.org:standard_catalog_0_8_0',
    this.components = const <String, A2uiComponent>{},
    this.dataModel = const <String, dynamic>{},
    this.styles = const <String, dynamic>{},
    this.isRendering = false,
  });

  final String surfaceId;
  final String? rootId;
  final String catalogId;
  final Map<String, A2uiComponent> components;
  final Map<String, dynamic> dataModel;
  final Map<String, dynamic> styles;
  final bool isRendering;

  A2uiSurfaceState copyWith({
    String? rootId,
    String? catalogId,
    Map<String, A2uiComponent>? components,
    Map<String, dynamic>? dataModel,
    Map<String, dynamic>? styles,
    bool? isRendering,
  }) {
    return A2uiSurfaceState(
      surfaceId: surfaceId,
      rootId: rootId ?? this.rootId,
      catalogId: catalogId ?? this.catalogId,
      components: components ?? this.components,
      dataModel: dataModel ?? this.dataModel,
      styles: styles ?? this.styles,
      isRendering: isRendering ?? this.isRendering,
    );
  }
}

/// Applies A2UI v0.8 JSONL messages (`surfaceUpdate`, `dataModelUpdate`,
/// `beginRendering`, `deleteSurface`) into immutable [A2uiSurfaceState] snapshots.
class A2uiSurfaceStore {
  final Map<String, A2uiSurfaceState> _surfaces = <String, A2uiSurfaceState>{};

  Map<String, A2uiSurfaceState> get surfaces =>
      Map<String, A2uiSurfaceState>.unmodifiable(_surfaces);

  List<A2uiSurfaceState> get renderingSurfaces => _surfaces.values
      .where((s) => s.isRendering && s.rootId != null)
      .toList(growable: false);

  void applyMessage(Map<String, dynamic> message) {
    if (message.containsKey('surfaceUpdate')) {
      final body = _asMap(message['surfaceUpdate']);
      final id = (body['surfaceId'] ?? '').toString();
      if (id.isEmpty) return;
      final existing = _surfaces[id] ?? A2uiSurfaceState(surfaceId: id);
      final updated = Map<String, A2uiComponent>.from(existing.components);
      final comps = body['components'];
      if (comps is List) {
        for (final item in comps.whereType<Map>()) {
          final c = A2uiComponent.fromJson(Map<String, dynamic>.from(item));
          if (c.id.isNotEmpty) updated[c.id] = c;
        }
      }
      _surfaces[id] = existing.copyWith(components: updated);
      return;
    }

    if (message.containsKey('dataModelUpdate')) {
      final body = _asMap(message['dataModelUpdate']);
      final id = (body['surfaceId'] ?? '').toString();
      if (id.isEmpty) return;
      final existing = _surfaces[id] ?? A2uiSurfaceState(surfaceId: id);
      final nextModel = Map<String, dynamic>.from(existing.dataModel);
      final contents = body['contents'];
      final path = body['path']?.toString();
      final decoded = _decodeContents(contents);
      if (path == null || path.isEmpty || path == '/') {
        nextModel.addAll(decoded);
      } else {
        _setAtPath(nextModel, path, decoded);
      }
      _surfaces[id] = existing.copyWith(dataModel: nextModel);
      return;
    }

    if (message.containsKey('beginRendering')) {
      final body = _asMap(message['beginRendering']);
      final id = (body['surfaceId'] ?? '').toString();
      final root = body['root']?.toString();
      if (id.isEmpty || root == null || root.isEmpty) return;
      final existing = _surfaces[id] ?? A2uiSurfaceState(surfaceId: id);
      _surfaces[id] = existing.copyWith(
        rootId: root,
        catalogId: body['catalogId']?.toString() ?? existing.catalogId,
        styles: body['styles'] is Map
            ? Map<String, dynamic>.from(body['styles'] as Map)
            : existing.styles,
        isRendering: true,
      );
      return;
    }

    if (message.containsKey('deleteSurface')) {
      final body = _asMap(message['deleteSurface']);
      final id = (body['surfaceId'] ?? '').toString();
      _surfaces.remove(id);
    }
  }

  /// Resolves a BoundValue (`literalString` / `literalNumber` / `literalBoolean` / `path`).
  static Object? resolveBoundValue(
    Object? bound,
    Map<String, dynamic> dataModel,
  ) {
    if (bound == null) return null;
    if (bound is String || bound is num || bound is bool) return bound;
    if (bound is! Map) return bound;
    if (bound.containsKey('literalString')) return bound['literalString'];
    if (bound.containsKey('literalNumber')) return bound['literalNumber'];
    if (bound.containsKey('literalBoolean')) return bound['literalBoolean'];
    final path = bound['path']?.toString();
    if (path != null && path.isNotEmpty) {
      return _readAtPath(dataModel, path);
    }
    return null;
  }

  /// Updates a single value inside a surface's local dataModel (e.g. TextField/CheckBox edit).
  void updateLocalValue(String surfaceId, String path, Object? value) {
    final existing = _surfaces[surfaceId];
    if (existing == null) return;
    final nextModel = Map<String, dynamic>.from(existing.dataModel);
    _setAtPath(nextModel, path, value);
    _surfaces[surfaceId] = existing.copyWith(dataModel: nextModel);
  }

  static Map<String, dynamic> _decodeContents(Object? contents) {
    final result = <String, dynamic>{};
    if (contents is! List) return result;
    for (final item in contents.whereType<Map>()) {
      final key = (item['key'] ?? '').toString();
      if (key.isEmpty) continue;
      if (item.containsKey('valueString')) {
        result[key] = item['valueString'];
      } else if (item.containsKey('valueNumber')) {
        result[key] = item['valueNumber'];
      } else if (item.containsKey('valueBoolean')) {
        result[key] = item['valueBoolean'];
      } else if (item.containsKey('valueMap')) {
        result[key] = _decodeContents(item['valueMap']);
      }
    }
    return result;
  }

  static Object? _readAtPath(Map<String, dynamic> model, String path) {
    final clean = path.startsWith('/') ? path.substring(1) : path;
    if (clean.isEmpty) return model;
    Object? current = model;
    for (final part in clean.split('/')) {
      if (current is Map) {
        current = current[part];
      } else {
        return null;
      }
    }
    return current;
  }

  static void _setAtPath(
    Map<String, dynamic> model,
    String path,
    Object? value,
  ) {
    final clean = path.startsWith('/') ? path.substring(1) : path;
    final parts = clean.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return;
    Map<String, dynamic> cursor = model;
    for (var i = 0; i < parts.length - 1; i++) {
      final part = parts[i];
      final next = cursor[part];
      if (next is Map<String, dynamic>) {
        cursor = next;
      } else if (next is Map) {
        final copy = Map<String, dynamic>.from(next);
        cursor[part] = copy;
        cursor = copy;
      } else {
        final created = <String, dynamic>{};
        cursor[part] = created;
        cursor = created;
      }
    }
    cursor[parts.last] = value;
  }

  static Map<String, dynamic> _asMap(Object? value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    return const <String, dynamic>{};
  }
}

import 'package:flutter/foundation.dart';

/// Connection configuration for an AI Kit Studio MCP v2 endpoint.
@immutable
class McpConnectionConfig {
  const McpConnectionConfig({
    required this.endpointUrl,
    this.bearerToken = '',
    this.clientName = 'aikit-studio-flutter',
    this.clientVersion = '0.1.0',
  });

  final String endpointUrl;
  final String bearerToken;
  final String clientName;
  final String clientVersion;

  bool get hasToken => bearerToken.trim().isNotEmpty;

  McpConnectionConfig copyWith({
    String? endpointUrl,
    String? bearerToken,
  }) {
    return McpConnectionConfig(
      endpointUrl: endpointUrl ?? this.endpointUrl,
      bearerToken: bearerToken ?? this.bearerToken,
      clientName: clientName,
      clientVersion: clientVersion,
    );
  }
}

/// Describes one Studio operation discovered via `studio_search` or `tools/list`.
@immutable
class McpToolDescriptor {
  const McpToolDescriptor({
    required this.name,
    required this.description,
    this.area = 'other',
    this.method = '',
    this.path = '',
    this.access = 'read',
    this.inputSchema = const <String, dynamic>{},
    this.requiredArgs = const <String>[],
  });

  final String name;
  final String description;
  final String area;
  final String method;
  final String path;
  final String access;
  final Map<String, dynamic> inputSchema;
  final List<String> requiredArgs;

  factory McpToolDescriptor.fromJson(Map<String, dynamic> json) {
    final schemaRaw = json['inputSchema'];
    final reqRaw = json['requiredArgs'];
    return McpToolDescriptor(
      name: (json['name'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      area: (json['area'] ?? 'other').toString(),
      method: (json['method'] ?? '').toString(),
      path: (json['path'] ?? '').toString(),
      access: (json['access'] ?? 'read').toString(),
      inputSchema: schemaRaw is Map<String, dynamic>
          ? schemaRaw
          : schemaRaw is Map
              ? Map<String, dynamic>.from(schemaRaw)
              : const <String, dynamic>{},
      requiredArgs: reqRaw is List
          ? reqRaw.map((e) => e.toString()).toList(growable: false)
          : const <String>[],
    );
  }
}

/// Result returned by an MCP `tools/call` invocation.
@immutable
class McpCallResult {
  const McpCallResult({
    required this.isError,
    required this.rawText,
    this.parsedJson,
  });

  final bool isError;
  final String rawText;
  final Object? parsedJson;
}

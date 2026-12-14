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

/// Embedded resource block returned inside an MCP `tools/call` `content[]` array
/// (for example `application/vnd.aikit.a2ui+jsonl` or `application/vnd.aikit.agul+json`).
@immutable
class McpEmbeddedResource {
  const McpEmbeddedResource({
    required this.uri,
    required this.mimeType,
    required this.text,
  });

  final String uri;
  final String mimeType;
  final String text;

  bool get isA2ui => mimeType == mcpUiA2uiMimeType;
  bool get isAgul => mimeType == mcpUiAgulMimeType;

  factory McpEmbeddedResource.fromJson(Map<String, dynamic> json) {
    return McpEmbeddedResource(
      uri: (json['uri'] ?? '').toString(),
      mimeType: (json['mimeType'] ?? '').toString(),
      text: (json['text'] ?? '').toString(),
    );
  }
}

const String mcpRenderUiToolName = 'studio_render_ui';
const String mcpUiA2uiProtocol = 'a2ui/0.8';
const String mcpUiAgulProtocol = 'agul-app/1';
const String mcpUiA2uiMimeType = 'application/vnd.aikit.a2ui+jsonl';
const String mcpUiAgulMimeType = 'application/vnd.aikit.agul+json';

/// Normalized result returned by MCP `studio_render_ui` (with server & client cache metadata).
@immutable
class McpUiRenderResult {
  const McpUiRenderResult({
    required this.protocol,
    required this.mode,
    required this.mimeType,
    required this.payload,
    required this.fallbackMarkdown,
    required this.cacheKey,
    required this.resourceUri,
    required this.ttlSeconds,
    this.title,
    this.surfaceId,
    this.serverCacheHit = false,
    this.clientCacheHit = false,
  });

  final String protocol;
  final String mode;
  final String mimeType;
  final String payload;
  final String fallbackMarkdown;
  final String cacheKey;
  final String resourceUri;
  final int ttlSeconds;
  final String? title;
  final String? surfaceId;
  final bool serverCacheHit;
  final bool clientCacheHit;

  bool get isA2ui => protocol == mcpUiA2uiProtocol || mimeType == mcpUiA2uiMimeType;
  bool get isAgul => protocol == mcpUiAgulProtocol || mimeType == mcpUiAgulMimeType;

  McpUiRenderResult copyWith({bool? clientCacheHit}) {
    return McpUiRenderResult(
      protocol: protocol,
      mode: mode,
      mimeType: mimeType,
      payload: payload,
      fallbackMarkdown: fallbackMarkdown,
      cacheKey: cacheKey,
      resourceUri: resourceUri,
      ttlSeconds: ttlSeconds,
      title: title,
      surfaceId: surfaceId,
      serverCacheHit: serverCacheHit,
      clientCacheHit: clientCacheHit ?? this.clientCacheHit,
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
    this.resources = const <McpEmbeddedResource>[],
    this.structuredContent,
  });

  final bool isError;
  final String rawText;
  final Object? parsedJson;
  final List<McpEmbeddedResource> resources;
  final Map<String, dynamic>? structuredContent;

  /// Returns the first A2UI or AGUL embedded UI resource if present.
  McpEmbeddedResource? get firstUiResource {
    for (final resource in resources) {
      if (resource.isA2ui || resource.isAgul) return resource;
    }
    return null;
  }
}

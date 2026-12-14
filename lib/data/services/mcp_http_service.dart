import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/models/mcp_models.dart';

/// Stateless/session-aware Streamable HTTP JSON-RPC 2.0 client for
/// AI Kit Studio's `/mcp/v2` endpoint.
class McpHttpService {
  McpHttpService({http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  final http.Client _http;
  int _nextId = 1;
  String? _sessionId;

  String? get sessionId => _sessionId;

  void resetSession() {
    _sessionId = null;
  }

  /// Performs the MCP `initialize` handshake and sends `notifications/initialized`.
  Future<Map<String, dynamic>> initialize(McpConnectionConfig config) async {
    _sessionId = null;
    final res = await _rpcCall(
      config: config,
      method: 'initialize',
      params: <String, dynamic>{
        'protocolVersion': '2025-03-26',
        'capabilities': const <String, dynamic>{},
        'clientInfo': <String, dynamic>{
          'name': config.clientName,
          'version': config.clientVersion,
        },
      },
    );

    // Best-effort initialized notification (MCP Streamable HTTP may answer 202).
    try {
      await _sendNotification(
        config: config,
        method: 'notifications/initialized',
        params: const <String, dynamic>{},
      );
    } catch (_) {
      // Ignore notification transport warnings after successful initialize.
    }
    return res;
  }

  /// Lists top-level MCP tools (on Studio `/mcp/v2`: `studio_get_started`,
  /// `studio_search`, `studio_execute`).
  Future<List<McpToolDescriptor>> listTools(McpConnectionConfig config) async {
    final result = await _rpcCall(
      config: config,
      method: 'tools/list',
      params: const <String, dynamic>{},
    );
    final raw = result['tools'];
    if (raw is! List) return const <McpToolDescriptor>[];
    return raw
        .whereType<Map>()
        .map((e) => McpToolDescriptor.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  /// Invokes an MCP tool via `tools/call`.
  Future<McpCallResult> callTool({
    required McpConnectionConfig config,
    required String name,
    Map<String, dynamic> arguments = const <String, dynamic>{},
  }) async {
    final result = await _rpcCall(
      config: config,
      method: 'tools/call',
      params: <String, dynamic>{
        'name': name,
        'arguments': arguments,
      },
    );

    final isError = result['isError'] == true;
    final content = result['content'];
    final buffer = StringBuffer();
    final resources = <McpEmbeddedResource>[];
    if (content is List) {
      for (final item in content.whereType<Map>()) {
        final type = item['type']?.toString();
        if (type == 'text' && item['text'] != null) {
          if (buffer.isNotEmpty) buffer.writeln();
          buffer.write(item['text'].toString());
        } else if (type == 'resource' && item['resource'] is Map) {
          resources.add(
            McpEmbeddedResource.fromJson(
              Map<String, dynamic>.from(item['resource'] as Map),
            ),
          );
        }
      }
    }
    final rawText =
        buffer.isNotEmpty ? buffer.toString() : jsonEncode(result);
    Object? parsed;
    try {
      parsed = jsonDecode(rawText);
    } catch (_) {
      parsed = null;
    }
    final rawStructured = result['structuredContent'];
    final structuredContent = rawStructured is Map
        ? Map<String, dynamic>.from(rawStructured)
        : null;

    return McpCallResult(
      isError: isError,
      rawText: rawText,
      parsedJson: parsed,
      resources: List<McpEmbeddedResource>.unmodifiable(resources),
      structuredContent: structuredContent,
    );
  }

  /// Reads an MCP resource via `resources/read` (for example `studio://ui/cache/{key}`).
  Future<List<McpEmbeddedResource>> readResource({
    required McpConnectionConfig config,
    required String uri,
  }) async {
    final result = await _rpcCall(
      config: config,
      method: 'resources/read',
      params: <String, dynamic>{'uri': uri},
    );
    final raw = result['contents'];
    if (raw is! List) return const <McpEmbeddedResource>[];
    return raw
        .whereType<Map>()
        .map((e) => McpEmbeddedResource.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> _rpcCall({
    required McpConnectionConfig config,
    required String method,
    required Map<String, dynamic> params,
  }) async {
    final id = _nextId++;
    final payload = jsonEncode(<String, dynamic>{
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      'params': params,
    });

    final response = await _http.post(
      Uri.parse(config.endpointUrl),
      headers: _buildHeaders(config),
      body: payload,
    );

    final returnedSession =
        response.headers['mcp-session-id'] ?? response.headers['Mcp-Session-Id'];
    if (returnedSession != null && returnedSession.isNotEmpty) {
      _sessionId = returnedSession;
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw McpHttpException(
        'HTTP ${response.statusCode}: ${_truncate(response.body, 300)}',
        statusCode: response.statusCode,
      );
    }

    final envelope = _parseJsonOrSseEnvelope(response.body, id);
    if (envelope['error'] is Map) {
      final err = Map<String, dynamic>.from(envelope['error'] as Map);
      throw McpHttpException(
        'MCP error ${err['code'] ?? ''}: ${err['message'] ?? 'Unknown error'}',
      );
    }

    final result = envelope['result'];
    if (result is Map<String, dynamic>) return result;
    if (result is Map) return Map<String, dynamic>.from(result);
    return <String, dynamic>{'value': result};
  }

  Future<void> _sendNotification({
    required McpConnectionConfig config,
    required String method,
    required Map<String, dynamic> params,
  }) async {
    final payload = jsonEncode(<String, dynamic>{
      'jsonrpc': '2.0',
      'method': method,
      'params': params,
    });
    await _http.post(
      Uri.parse(config.endpointUrl),
      headers: _buildHeaders(config),
      body: payload,
    );
  }

  Map<String, String> _buildHeaders(McpConnectionConfig config) {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json, text/event-stream',
    };
    if (config.hasToken) {
      headers['Authorization'] = 'Bearer ${config.bearerToken.trim()}';
    }
    if (_sessionId != null && _sessionId!.isNotEmpty) {
      headers['Mcp-Session-Id'] = _sessionId!;
    }
    return headers;
  }

  /// Parses either a direct JSON-RPC response or a Streamable HTTP SSE stream
  /// (`data: {...}\n\n`).
  static Map<String, dynamic> _parseJsonOrSseEnvelope(String body, int id) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return const <String, dynamic>{};
    if (trimmed.startsWith('{')) {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    }

    Map<String, dynamic>? lastEnvelope;
    for (final line in const LineSplitter().convert(trimmed)) {
      if (!line.startsWith('data:')) continue;
      final data = line.substring(5).trim();
      if (data.isEmpty || data == '[DONE]') continue;
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map) {
          final map = Map<String, dynamic>.from(decoded);
          lastEnvelope = map;
          if (map['id'] == id) return map;
        }
      } catch (_) {
        // Ignore non-JSON SSE heartbeat frames.
      }
    }
    if (lastEnvelope != null) return lastEnvelope;
    throw McpHttpException(
      'Unable to parse MCP response: ${_truncate(trimmed, 240)}',
    );
  }

  static String _truncate(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}...';

  void dispose() {
    _http.close();
  }
}

class McpHttpException implements Exception {
  McpHttpException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

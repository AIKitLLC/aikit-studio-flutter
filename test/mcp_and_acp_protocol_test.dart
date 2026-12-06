import 'dart:convert';

import 'package:aikit_studio_flutter/data/services/mcp_http_service.dart';
import 'package:aikit_studio_flutter/domain/models/acp_models.dart';
import 'package:aikit_studio_flutter/domain/models/mcp_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('McpHttpService (MCP v2 Streamable HTTP)', () {
    test('handles JSON initialize + Mcp-Session-Id propagation + SSE tools/call', () async {
      final seenHeaders = <Map<String, String>>[];
      final client = MockClient((request) async {
        seenHeaders.add(Map<String, String>.from(request.headers));
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final method = body['method'];
        final id = body['id'];

        if (method == 'initialize') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'jsonrpc': '2.0',
              'id': id,
              'result': <String, dynamic>{
                'protocolVersion': '2025-03-26',
                'serverInfo': <String, dynamic>{'name': 'aikit-studio'},
              },
            }),
            200,
            headers: <String, String>{
              'content-type': 'application/json',
              'mcp-session-id': 'sess-abc-123',
            },
          );
        }

        if (method == 'notifications/initialized') {
          return http.Response('', 202);
        }

        if (method == 'tools/call') {
          final sse =
              'event: message\ndata: ${jsonEncode(<String, dynamic>{
                'jsonrpc': '2.0',
                'id': id,
                'result': <String, dynamic>{
                  'isError': false,
                  'content': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'type': 'text',
                      'text': jsonEncode(<String, dynamic>{'totalCatalogTools': 220}),
                    },
                  ],
                },
              })}\n\n';
          return http.Response(
            sse,
            200,
            headers: <String, String>{'content-type': 'text/event-stream'},
          );
        }

        return http.Response('Not found', 404);
      });

      final service = McpHttpService(httpClient: client);
      const cfg = McpConnectionConfig(
        endpointUrl: 'https://studio-api.ai-kit.net/mcp/v2',
        bearerToken: 'tok-test',
      );

      final init = await service.initialize(cfg);
      expect(init['protocolVersion'], '2025-03-26');
      expect(service.sessionId, 'sess-abc-123');

      final res = await service.callTool(
        config: cfg,
        name: 'studio_search',
        arguments: const <String, dynamic>{'area': 'schedules'},
      );
      expect(res.isError, isFalse);
      expect((res.parsedJson as Map)['totalCatalogTools'], 220);
      expect(seenHeaders.last['Authorization'], 'Bearer tok-test');
      expect(seenHeaders.last['Mcp-Session-Id'], 'sess-abc-123');
    });
  });

  group('ACP wire model parsing (agy acp)', () {
    test('parses initialize capabilities, session models, and streaming updates', () {
      final agent = AcpAgentInfo.fromInitializeResult(<String, dynamic>{
        'protocolVersion': 1,
        'agentInfo': <String, dynamic>{
          'name': 'Antigravity ACP Server',
          'version': '1.5.15',
        },
        'agentCapabilities': <String, dynamic>{'loadSession': true},
        'authMethods': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'oauth-personal',
            'name': 'Log in with Google',
          },
        ],
      });
      expect(agent.name, 'Antigravity ACP Server');
      expect(agent.supportsLoadSession, isTrue);
      expect(agent.authMethods.single.id, 'oauth-personal');

      final session = AcpSessionInfo.fromNewSessionResult(<String, dynamic>{
        'sessionId': 'sess-1',
        'models': <String, dynamic>{
          'availableModels': <Map<String, dynamic>>[
            <String, dynamic>{'modelId': 'gemini-4-neon-high', 'name': 'Gemini 4 Neon'},
          ],
        },
      });
      expect(session.sessionId, 'sess-1');
      expect(session.currentModelId, 'gemini-4-neon-high');

      final chunk = AcpSessionUpdate.fromNotificationParams(<String, dynamic>{
        'sessionId': 'sess-1',
        'update': <String, dynamic>{
          'sessionUpdate': 'agent_message_chunk',
          'content': <String, dynamic>{'type': 'text', 'text': 'Hello ACP'},
        },
      });
      expect(chunk.kind, AcpUpdateKind.messageChunk);
      expect(chunk.text, 'Hello ACP');
    });
  });
}

import 'dart:convert';

import 'package:aikit_studio_flutter/data/repositories/studio_mcp_repository.dart';
import 'package:aikit_studio_flutter/data/services/mcp_http_service.dart';
import 'package:aikit_studio_flutter/domain/models/a2ui_models.dart';
import 'package:aikit_studio_flutter/domain/models/agul_models.dart';
import 'package:aikit_studio_flutter/domain/models/mcp_models.dart';
import 'package:aikit_studio_flutter/ui/core/a2ui/a2ui_surface_renderer.dart';
import 'package:aikit_studio_flutter/ui/core/agul/agul_renderer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const config = McpConnectionConfig(
    endpointUrl: 'https://studio-api.ai-kit.net/mcp/v2',
    bearerToken: 'test-token',
  );

  group('MCP studio_render_ui client parsing, caching & native rendering', () {
    test(
      'caches A2UI v0.8 tool results client-side (0 extra HTTP calls) and renders natively',
      () async {
        var rpcCalls = 0;
        const a2uiJsonl =
            '{"surfaceUpdate":{"surfaceId":"mcp-cfg-1","components":['
            '{"id":"root","component":{"Column":{"children":{"explicitList":["t1"]}}}},'
            '{"id":"t1","component":{"Text":{"text":{"literalString":"Cached Native MCP Surface"}}}}'
            ']}}\n'
            '{"beginRendering":{"surfaceId":"mcp-cfg-1","root":"root"}}';

        final mockHttp = MockClient((request) async {
          rpcCalls += 1;
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final id = body['id'];
          return http.Response(
            jsonEncode(<String, dynamic>{
              'jsonrpc': '2.0',
              'id': id,
              'result': <String, dynamic>{
                'isError': false,
                'content': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'type': 'text',
                    'text': '**MCP Surface**\nFallback text.',
                  },
                  <String, dynamic>{
                    'type': 'resource',
                    'resource': <String, dynamic>{
                      'uri':
                          'studio://ui/cache/abcdef0123456789abcdef0123456789',
                      'mimeType': mcpUiA2uiMimeType,
                      'text': a2uiJsonl,
                    },
                  },
                ],
                'structuredContent': <String, dynamic>{
                  'protocol': mcpUiA2uiProtocol,
                  'mode': 'surface',
                  'title': 'MCP Surface',
                  'surfaceId': 'mcp-cfg-1',
                  'mimeType': mcpUiA2uiMimeType,
                  'payload': a2uiJsonl,
                  'fallbackMarkdown': '**MCP Surface**\nFallback text.',
                  'cache': <String, dynamic>{
                    'hit': rpcCalls > 1,
                    'key': 'abcdef0123456789abcdef0123456789',
                    'uri': 'studio://ui/cache/abcdef0123456789abcdef0123456789',
                    'ttlSeconds': 3600,
                  },
                },
              },
            }),
            200,
          );
        });

        final repo = StudioMcpRepository(
          service: McpHttpService(httpClient: mockHttp),
        );
        final spec = <Map<String, dynamic>>[
          <String, dynamic>{
            'surfaceUpdate': <String, dynamic>{
              'surfaceId': 'mcp-cfg-1',
              'components': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'root',
                  'component': <String, dynamic>{
                    'Text': <String, dynamic>{
                      'text': <String, dynamic>{
                        'literalString': 'Cached Native MCP Surface',
                      },
                    },
                  },
                },
              ],
            },
          },
        ];

        // 1st call hits MCP server and populates client RAM cache.
        final first = await repo.renderUi(
          config: config,
          protocol: mcpUiA2uiProtocol,
          spec: spec,
          title: 'MCP Surface',
        );
        expect(rpcCalls, 1);
        expect(first.isA2ui, isTrue);
        expect(first.clientCacheHit, isFalse);
        expect(first.cacheKey, 'abcdef0123456789abcdef0123456789');
        expect(repo.cachedUiSurfaceCount, 1);

        // 2nd identical call hits client RAM cache with ZERO extra HTTP requests.
        final second = await repo.renderUi(
          config: config,
          protocol: mcpUiA2uiProtocol,
          spec: spec,
          title: 'MCP Surface',
        );
        expect(rpcCalls, 1);
        expect(second.clientCacheHit, isTrue);
        expect(second.payload, first.payload);

        // Replay by cacheKey also hits local RAM cache (0 HTTP requests).
        final replayed = await repo.replayCachedUi(
          config: config,
          cacheKey: first.cacheKey,
        );
        expect(rpcCalls, 1);
        expect(replayed.clientCacheHit, isTrue);

        // bypassCache forces fresh server call.
        final refreshed = await repo.renderUi(
          config: config,
          protocol: mcpUiA2uiProtocol,
          spec: spec,
          title: 'MCP Surface',
          bypassCache: true,
        );
        expect(rpcCalls, 2);
        expect(refreshed.clientCacheHit, isFalse);
        expect(refreshed.serverCacheHit, isTrue);
      },
    );

    testWidgets(
      'renders MCP studio_render_ui A2UI & AGUL payloads directly in native widgets',
      (tester) async {
        const a2uiJsonl =
            '{"surfaceUpdate":{"surfaceId":"live-mcp-1","components":['
            '{"id":"col","component":{"Column":{"children":{"explicitList":["txt"]}}}},'
            '{"id":"txt","component":{"Text":{"text":{"literalString":"Built from MCP studio_render_ui"}}}}'
            ']}}\n'
            '{"beginRendering":{"surfaceId":"live-mcp-1","root":"col"}}';

        final store = A2uiSurfaceStore();
        for (final line in a2uiJsonl.split('\n')) {
          store.applyMessage(jsonDecode(line) as Map<String, dynamic>);
        }
        final surface = store.surfaces['live-mcp-1']!;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: <Widget>[
                  A2uiSurfaceRenderer(surface: surface, onUserAction: (_) {}),
                  const AgulResultView(
                    nodes: <AgulViewNode>[
                      AgulViewNode(
                        widget: 'metric',
                        bind: '/hitRate',
                        label: 'Cache Hit Rate',
                      ),
                    ],
                    data: <String, dynamic>{'hitRate': '100%'},
                  ),
                ],
              ),
            ),
          ),
        );

        expect(find.text('Built from MCP studio_render_ui'), findsOneWidget);
        expect(find.text('Cache Hit Rate'), findsOneWidget);
        expect(find.text('100%'), findsOneWidget);
      },
    );

    test(
      'isolates client cache by caller token & origin, normalizes map key order, rejects non-JSON spec, and clamps TTL',
      () async {
        var rpcCalls = 0;
        final mockHttp = MockClient((request) async {
          rpcCalls += 1;
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'jsonrpc': '2.0',
              'id': body['id'],
              'result': <String, dynamic>{
                'isError': false,
                'content': <Map<String, dynamic>>[
                  <String, dynamic>{'type': 'text', 'text': 'Summary'},
                  <String, dynamic>{
                    'type': 'resource',
                    'resource': <String, dynamic>{
                      'uri':
                          'studio://ui/cache/11112222333344445555666677778888',
                      'mimeType': mcpUiAgulMimeType,
                      'text':
                          '{"protocol":"agul-app/1","view":[{"widget":"metric"}]}',
                    },
                  },
                ],
                'structuredContent': <String, dynamic>{
                  'protocol': mcpUiAgulProtocol,
                  'mode': 'surface',
                  'mimeType': mcpUiAgulMimeType,
                  'payload':
                      '{"protocol":"agul-app/1","view":[{"widget":"metric"}]}',
                  'fallbackMarkdown': 'Summary',
                  'cache': <String, dynamic>{
                    'hit': false,
                    'key': '11112222333344445555666677778888',
                    'uri':
                        'studio://ui/cache/11112222333344445555666677778888',
                    'ttlSeconds': 999999999,
                  },
                },
              },
            }),
            200,
          );
        });

        final repo = StudioMcpRepository(
          service: McpHttpService(httpClient: mockHttp),
        );
        const alice = McpConnectionConfig(
          endpointUrl: 'https://studio-api.ai-kit.net/mcp/v2',
          bearerToken: 'alice-token',
        );
        const bob = McpConnectionConfig(
          endpointUrl: 'https://studio-api.ai-kit.net/mcp/v2',
          bearerToken: 'bob-token',
        );

        final first = await repo.renderUi(
          config: alice,
          protocol: mcpUiAgulProtocol,
          title: 'Card',
          spec: <String, dynamic>{'a': 1, 'b': 2},
        );
        expect(rpcCalls, 1);
        expect(first.ttlSeconds, 86400);

        final reorderedHit = await repo.renderUi(
          config: alice,
          protocol: mcpUiAgulProtocol,
          title: ' Card ',
          spec: <String, dynamic>{'b': 2, 'a': 1},
        );
        expect(rpcCalls, 1);
        expect(reorderedHit.clientCacheHit, isTrue);

        final bobReplay = await repo.replayCachedUi(
          config: bob,
          cacheKey: first.cacheKey,
        );
        expect(rpcCalls, 2);
        expect(bobReplay.clientCacheHit, isFalse);

        await expectLater(
          repo.renderUi(
            config: alice,
            protocol: mcpUiAgulProtocol,
            spec: <int, dynamic>{1: 'bad'},
          ),
          throwsA(isA<McpHttpException>()),
        );
      },
    );
  });
}

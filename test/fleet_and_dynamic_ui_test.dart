import 'dart:convert';
import 'dart:io';

import 'package:aikit_studio_flutter/data/repositories/local_acp_repository.dart';
import 'package:aikit_studio_flutter/data/services/fleet_node_service.dart';
import 'package:aikit_studio_flutter/domain/models/a2ui_models.dart';
import 'package:aikit_studio_flutter/domain/models/fleet_models.dart';
import 'package:aikit_studio_flutter/domain/models/mcp_models.dart';
import 'package:aikit_studio_flutter/ui/core/a2ui/a2ui_block_extractor.dart';
import 'package:aikit_studio_flutter/ui/core/a2ui/a2ui_surface_renderer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('extractDynamicUiBlocks', () {
    test('extracts both fenced a2ui JSONL and agul JSON inline from prose', () {
      const reply = '''
Here is the live plan for this Work Item:

```a2ui
{"surfaceUpdate":{"surfaceId":"inline-1","components":[{"id":"root","component":{"Column":{"children":{"explicitList":["t","b"]}}}},{"id":"t","component":{"Text":{"text":{"path":"/title"},"usageHint":"h3"}}},{"id":"b","component":{"Button":{"primary":true,"label":"Ship Now","action":{"name":"ship_now"}}}}]}}
{"dataModelUpdate":{"surfaceId":"inline-1","contents":[{"key":"title","valueString":"Deploy Ready"}]}}
{"beginRendering":{"surfaceId":"inline-1","root":"root"}}
```

And the telemetry summary:

```agul
{"spec":{"specVersion":"agul-app/1","app":{"slug":"health","title":"Health"},"input":{"schema":{"type":"object","properties":{}}},"result":{"view":[{"widget":"headline","bind":"/msg"}]}},"data":{"msg":"All green"}}
```

Let me know if you want to proceed.
''';

      final extracted = extractDynamicUiBlocks(reply);
      expect(extracted.hasDynamicUi, isTrue);
      expect(extracted.prose, contains('Here is the live plan'));
      expect(extracted.prose, contains('Let me know if you want to proceed.'));
      expect(extracted.prose, isNot(contains('surfaceUpdate')));
      expect(extracted.prose, isNot(contains('agul-app/1')));

      expect(extracted.a2uiSurfaces, hasLength(1));
      expect(extracted.a2uiSurfaces.first.surfaceId, 'inline-1');
      expect(extracted.a2uiSurfaces.first.dataModel['title'], 'Deploy Ready');

      expect(extracted.agulApps, hasLength(1));
      expect(extracted.agulApps.first.spec.slug, 'health');
      expect(extracted.agulApps.first.data['msg'], 'All green');
    });
  });

  group('StudioDynamicUiBuilder & extended A2UI widgets', () {
    test('buildMissionControlAgul reflects live readiness & queue counts', () {
      final res = StudioDynamicUiBuilder.buildMissionControlAgul(
        workItems: const <StudioWorkItemSummary>[
          StudioWorkItemSummary(
            id: 'wi-1',
            title: 'Fix OAuth',
            state: 'working',
            severity: 'S1',
            summary: 'Working',
          ),
          StudioWorkItemSummary(
            id: 'wi-2',
            title: 'Add Fleet',
            state: 'stopped',
            severity: 'S2',
            summary: 'Queued',
          ),
        ],
        fleetOnline: true,
        acpConnected: true,
        continuousDriveOn: true,
        fleetTasksCompleted: 4,
      );

      expect(res.spec.specVersion, 'agul-app/1');
      expect(res.data['readiness'], 100);
      expect(
        res.data['slots'],
        '0 / 3 local ACP · 1 Studio working · 1 queued',
      );
      expect(res.data['fleetCompleted'], '4 completed');
    });

    testWidgets(
      'buildWorkItemDriveSurface renders ProgressBar & emits drive actions',
      (tester) async {
        const item = StudioWorkItemSummary(
          id: 'wi-42',
          title: 'Upgrade A2UI Renderer',
          state: 'stopped',
          severity: 'S1',
          summary: 'Add Slider, CodeBlock, and ProgressBar.',
        );
        final surface = StudioDynamicUiBuilder.buildWorkItemDriveSurface(
          item,
          canDrive: true,
          isDriving: true,
        );

        final captured = <A2uiUserAction>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: A2uiSurfaceRenderer(
                  surface: surface,
                  onUserAction: captured.add,
                ),
              ),
            ),
          ),
        );

        expect(find.text('Upgrade A2UI Renderer'), findsOneWidget);
        expect(find.text('Driving locally via AGY ACP...'), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);

        await tester.tap(find.text('Driving...'));
        await tester.pumpAndSettle();
        expect(captured, hasLength(1));
        expect(captured.first.name, 'drive_work_item_acp');
        expect(captured.first.context['workItemId'], 'wi-42');

        await tester.tap(find.text('Dispatch via Studio Fleet'));
        await tester.pumpAndSettle();
        expect(captured, hasLength(2));
        expect(captured.last.name, 'dispatch_fleet_task');
        expect(captured.last.context['workItemId'], 'wi-42');
      },
    );

    testWidgets('A2uiSurfaceRenderer renders CodeBlock and interactive Slider',
        (tester) async {
      final store = A2uiSurfaceStore()
        ..applyMessage(<String, dynamic>{
          'surfaceUpdate': <String, dynamic>{
            'surfaceId': 'widgets-1',
            'components': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'root',
                'component': <String, dynamic>{
                  'Column': <String, dynamic>{
                    'children': <String, dynamic>{
                      'explicitList': <String>['code', 'slider'],
                    },
                  },
                },
              },
              <String, dynamic>{
                'id': 'code',
                'component': <String, dynamic>{
                  'CodeBlock': <String, dynamic>{
                    'code': <String, dynamic>{'literalString': 'flutter test'},
                  },
                },
              },
              <String, dynamic>{
                'id': 'slider',
                'component': <String, dynamic>{
                  'Slider': <String, dynamic>{
                    'label': <String, dynamic>{'literalString': 'Concurrency'},
                    'value': <String, dynamic>{'path': '/concurrency'},
                    'min': 1,
                    'max': 5,
                  },
                },
              },
            ],
          },
        })
        ..applyMessage(<String, dynamic>{
          'dataModelUpdate': <String, dynamic>{
            'surfaceId': 'widgets-1',
            'contents': <Map<String, dynamic>>[
              <String, dynamic>{'key': 'concurrency', 'valueNumber': 2},
            ],
          },
        })
        ..applyMessage(<String, dynamic>{
          'beginRendering': <String, dynamic>{
            'surfaceId': 'widgets-1',
            'root': 'root',
          },
        });

      Object? updatedValue;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: A2uiSurfaceRenderer(
              surface: store.renderingSurfaces.single,
              onUserAction: (_) {},
              onDataChanged: (surfaceId, path, value) {
                updatedValue = value;
              },
            ),
          ),
        ),
      );

      expect(find.text('flutter test'), findsOneWidget);
      expect(find.text('Concurrency: 2'), findsOneWidget);

      await tester.drag(find.byType(Slider), const Offset(150, 0));
      await tester.pumpAndSettle();
      expect(updatedValue, isA<double>());
    });
  });

  group('LocalAcpRepository.buildStudioMcpServer', () {
    test('builds ACP HTTP MCP server descriptor with Bearer header', () {
      const cfg = McpConnectionConfig(
        endpointUrl: 'https://studio-api.ai-kit.net/mcp/v2',
        bearerToken: 'tok_123',
      );
      final server = LocalAcpRepository.buildStudioMcpServer(cfg);
      expect(server['type'], 'http');
      expect(server['name'], 'aikit-studio');
      expect(server['url'], 'https://studio-api.ai-kit.net/mcp/v2');
      expect(server['headers'], <Map<String, String>>[
        <String, String>{'name': 'Authorization', 'value': 'Bearer tok_123'},
      ]);
    });
  });

  group('FleetNodeService', () {
    test('StudioOrganizationSummary parses numeric organization IDs', () {
      final org = StudioOrganizationSummary.fromJson(const <String, dynamic>{
        'id': 58,
        'publicId': 'e9084b83-3b53-421a-adc2-f871fd7e7987',
        'name': 'BU AI Kit Studio',
        'slug': 'bu-ai-kit-studio',
      });
      expect(org.id, '58');
      expect(org.name, 'BU AI Kit Studio');
      expect(org.slug, 'bu-ai-kit-studio');
    });

    test('canonical hashManifest is deterministic regardless of key order', () {
      final svc = FleetNodeService();
      final h1 = svc.hashManifest(<String, dynamic>{'b': 2, 'a': 1});
      final h2 = svc.hashManifest(<String, dynamic>{'a': 1, 'b': 2});
      expect(h1, h2);
      expect(h1, startsWith('sha256:'));
      expect(h1.length, 71);

      final manifest = svc.buildManifest(computerName: 'MacBook-Pro');
      final computer = manifest['computer'] as Map<String, dynamic>;
      expect(computer['name'], 'MacBook-Pro');
      expect(computer['kind'], 'desktop');
      expect(manifest['bots'], isA<List<dynamic>>());
    });

    test('enroll, heartbeat, claimTasks, reportTask work end-to-end', () async {
      final tmpDir = await Directory.systemTemp.createTemp('fleet_test_');
      addTearDown(() async {
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      });
      final storeFile = '${tmpDir.path}/fleet.json';

      final requests = <String>[];
      final mockClient = MockClient((req) async {
        requests.add(req.url.path);
        if (req.url.path == '/api/fleet/enroll') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'credential': 'akf_test_secret',
              'computer': <String, dynamic>{'publicId': 'comp_01'},
            }),
            200,
          );
        }
        if (req.url.path == '/api/fleet/computers/heartbeat') {
          return http.Response(
            jsonEncode(<String, dynamic>{'manifestStale': true}),
            200,
          );
        }
        if (req.url.path == '/api/fleet/computers/claim') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'tasks': <Map<String, dynamic>>[
                <String, dynamic>{
                  'taskId': 'task_99',
                  'botKey': 'antigravity-acp',
                  'call': <String, dynamic>{
                    'name': 'computer.use',
                    'arguments': <String, dynamic>{'prompt': 'Run flutter test'},
                  },
                },
              ],
            }),
            200,
          );
        }
        if (req.url.path == '/api/fleet/computers/tasks/task_99/report') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          expect(body['status'], 'completed');
          return http.Response(jsonEncode(<String, dynamic>{'ok': true}), 200);
        }
        return http.Response('Not found', 404);
      });

      final svc = FleetNodeService(
        httpClient: mockClient,
        storageFilePath: storeFile,
      );

      final cred = await svc.enroll(
        studioUrl: 'https://studio-api.ai-kit.net',
        code: 'ENROLL-123',
        computerName: 'DevMac',
        organizationId: 'org-1',
      );
      expect(cred.computerId, 'comp_01');
      expect(cred.credential, 'akf_test_secret');

      final reloaded =
          await svc.loadSavedCredential('https://studio-api.ai-kit.net');
      expect(reloaded?.computerId, 'comp_01');

      final stale = await svc.heartbeat(
        cred: cred,
        manifestHash: 'abc',
        activeTaskCount: 0,
        botStatus: 'online',
      );
      expect(stale, isTrue);

      final claimed = await svc.claimTasks(cred: cred, maxTasks: 1, waitMs: 100);
      expect(claimed, hasLength(1));
      expect(claimed.first.taskId, 'task_99');
      expect(claimed.first.promptText, 'Run flutter test');

      await svc.reportTask(
        cred: cred,
        taskId: 'task_99',
        success: true,
        outputText: 'All tests passed',
      );

      expect(requests, <String>[
        '/api/fleet/enroll',
        '/api/fleet/computers/heartbeat',
        '/api/fleet/computers/claim',
        '/api/fleet/computers/tasks/task_99/report',
      ]);
    });
  });
}

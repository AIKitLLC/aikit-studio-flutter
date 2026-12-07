import 'dart:convert';

import '../../../domain/models/a2ui_models.dart';
import '../../../domain/models/agul_models.dart';
import '../../../domain/models/fleet_models.dart';

/// Parsed result of scanning an agent's markdown response for embedded
/// ```a2ui``` (JSONL) or ```agul``` (`agul-app/1` JSON) dynamic UI payloads.
class ExtractedDynamicUi {
  const ExtractedDynamicUi({
    required this.prose,
    this.a2uiSurfaces = const <A2uiSurfaceState>[],
    this.agulApps = const <({AgulAppSpec spec, Map<String, dynamic> data})>[],
  });

  final String prose;
  final List<A2uiSurfaceState> a2uiSurfaces;
  final List<({AgulAppSpec spec, Map<String, dynamic> data})> agulApps;

  bool get hasDynamicUi => a2uiSurfaces.isNotEmpty || agulApps.isNotEmpty;
}

final RegExp _fencedBlockRegex = RegExp(
  r'```(a2ui|agul)\s*\n([\s\S]*?)```',
  multiLine: true,
);

/// Extracts fenced ```a2ui``` JSONL surfaces and ```agul``` specs from any
/// ACP or Studio agent message so Flutter renders live native widgets inline.
ExtractedDynamicUi extractDynamicUiBlocks(String text) {
  if (!text.contains('```a2ui') && !text.contains('```agul')) {
    return ExtractedDynamicUi(prose: text);
  }

  final store = A2uiSurfaceStore();
  final agulApps = <({AgulAppSpec spec, Map<String, dynamic> data})>[];
  final cleaned = StringBuffer();
  var cursor = 0;

  for (final match in _fencedBlockRegex.allMatches(text)) {
    cleaned.write(text.substring(cursor, match.start));
    cursor = match.end;
    final kind = match.group(1);
    final payload = (match.group(2) ?? '').trim();

    if (kind == 'a2ui') {
      for (final line in const LineSplitter().convert(payload)) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        try {
          final decoded = jsonDecode(trimmed);
          if (decoded is Map) {
            store.applyMessage(Map<String, dynamic>.from(decoded));
          }
        } catch (_) {
          // Ignore incomplete lines while streaming.
        }
      }
    } else if (kind == 'agul') {
      try {
        final decoded = jsonDecode(payload);
        if (decoded is Map) {
          final map = Map<String, dynamic>.from(decoded);
          final specJson = map['spec'] is Map
              ? Map<String, dynamic>.from(map['spec'] as Map)
              : map;
          final dataJson = map['data'] is Map
              ? Map<String, dynamic>.from(map['data'] as Map)
              : const <String, dynamic>{};
          agulApps.add((
            spec: AgulAppSpec.fromJson(specJson),
            data: dataJson,
          ));
        }
      } catch (_) {
        // Ignore partial JSON while streaming.
      }
    }
  }
  cleaned.write(text.substring(cursor));

  return ExtractedDynamicUi(
    prose: cleaned.toString().trim(),
    a2uiSurfaces: store.renderingSurfaces,
    agulApps: agulApps,
  );
}

/// Compiles live Studio MCP & Fleet state dynamically into A2UI v0.8 surfaces
/// and `agul-app/1` specs so the UI itself is driven by open UI protocols.
class StudioDynamicUiBuilder {
  /// Builds an `agul-app/1` Mission Control telemetry spec + data payload
  /// directly from live Studio work items and Fleet status.
  static ({AgulAppSpec spec, Map<String, dynamic> data}) buildMissionControlAgul({
    required List<StudioWorkItemSummary> workItems,
    required bool fleetOnline,
    required bool acpConnected,
    required bool continuousDriveOn,
    required int fleetTasksCompleted,
    int localActiveSlots = 0,
    int maxConcurrency = 3,
    int autoRunsLastHour = 0,
    int maxAutoRunsPerHour = 6,
    int localAcpTurns = 0,
    int serverWorkflowCalls = 0,
    String autoDriveMode = 'server_first',
  }) {
    final working = workItems.where((w) => w.state == 'working').length;
    final needsInput = workItems.where((w) => w.state == 'needs_input').length;
    final stopped = workItems.where((w) => w.state == 'stopped').length;
    final ready = workItems.where((w) => w.state == 'ready_to_review').length;

    final readiness = (acpConnected ? 45 : 10) +
        (fleetOnline ? 35 : 5) +
        (continuousDriveOn ? 20 : 10);

    final spec = AgulAppSpec.fromJson(<String, dynamic>{
      'specVersion': 'agul-app/1',
      'app': <String, dynamic>{
        'slug': 'studio-drive-control',
        'title': 'Studio ↔ Local ACP Mission Control',
        'kind': 'kit',
      },
      'input': <String, dynamic>{
        'schema': <String, dynamic>{
          'type': 'object',
          'properties': const <String, dynamic>{},
        },
        'example': const <String, dynamic>{},
        'primaryFields': const <String>[],
      },
      'result': <String, dynamic>{
        'view': <Map<String, dynamic>>[
          {'widget': 'headline', 'bind': '/headline'},
          {
            'widget': 'score-meter',
            'bind': '/readiness',
            'label': '2-Way Autonomy Readiness',
          },
          {
            'widget': 'metric',
            'bind': '/slots',
            'label': 'Studio Working Slots',
            'primary': true,
          },
          {
            'widget': 'metric',
            'bind': '/fleetCompleted',
            'label': 'Fleet Tasks Driven via AGY ACP',
          },
          {
            'widget': 'metric',
            'bind': '/usageGuard',
            'label': 'Usage Guard (Server-First Workflow)',
          },
          {
            'widget': 'chart',
            'bind': '/queueChart',
            'label': 'Live Work Item Queue Distribution',
          },
        ],
      },
    });

    final data = <String, dynamic>{
      'headline': continuousDriveOn
          ? 'Continuous Drive ACTIVE · Studio ↔ AGY ACP'
          : fleetOnline
              ? 'Fleet Node Online · Ready for Studio Tasks'
              : 'Connect MCP + ACP + Fleet for 2-Way Drive',
      'readiness': readiness.clamp(0, 100),
      'slots':
          '$localActiveSlots / $maxConcurrency local ACP · $working Studio working · $stopped queued',
      'fleetCompleted': '$fleetTasksCompleted completed',
      'usageGuard':
          'Auto $autoRunsLastHour/$maxAutoRunsPerHour hr ($autoDriveMode) · $serverWorkflowCalls server ops · $localAcpTurns local turns',
      'queueChart': <Map<String, dynamic>>[
        {'label': 'Working', 'value': working},
        {'label': 'Input', 'value': needsInput},
        {'label': 'Review', 'value': ready},
        {'label': 'Queued', 'value': stopped},
      ],
    };

    return (spec: spec, data: data);
  }

  /// Dynamically constructs an A2UI v0.8 interactive action card for one
  /// Studio Work Item that reuses the **native Studio server workflow** first
  /// (`start` / `answer` / `resolve` / `inspect` at 0 local tokens), with
  /// optional local `agy acp` execution and Fleet dispatch.
  static A2uiSurfaceState buildWorkItemDriveSurface(
    StudioWorkItemSummary item, {
    required bool canDrive,
    required bool isDriving,
    bool mcpConnected = false,
    bool onCooldown = false,
  }) {
    final store = A2uiSurfaceStore();
    final surfaceId = 'work-item-${item.id}';
    final tone = item.state == 'working'
        ? 'warning'
        : item.state == 'ready_to_review'
            ? 'success'
            : item.state == 'needs_input'
                ? 'danger'
                : 'info';

    final isNeedsInput = item.state == 'needs_input';
    final isReadyToReview = item.state == 'ready_to_review';
    final isStopped = item.state == 'stopped';

    final serverActionName = isNeedsInput
        ? 'answer_work_item_server'
        : isReadyToReview
            ? 'resolve_work_item_server'
            : isStopped
                ? 'start_work_item_server'
                : 'inspect_work_item_thread';
    final serverActionLabel = isNeedsInput
        ? 'Answer on Server'
        : isReadyToReview
            ? 'Resolve on Server'
            : isStopped
                ? (onCooldown ? 'Start on Server (Cooldown)' : 'Start on Server')
                : 'Inspect Thread';

    store.applyMessage(<String, dynamic>{
      'surfaceUpdate': <String, dynamic>{
        'surfaceId': surfaceId,
        'components': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'root',
            'component': <String, dynamic>{
              'Card': <String, dynamic>{'child': 'col'},
            },
          },
          <String, dynamic>{
            'id': 'col',
            'component': <String, dynamic>{
              'Column': <String, dynamic>{
                'alignment': 'stretch',
                'children': <String, dynamic>{
                  'explicitList': <String>[
                    'head',
                    'summary',
                    if (isNeedsInput) 'answer-input',
                    if (isDriving) 'prog',
                    'actions',
                  ],
                },
              },
            },
          },
          <String, dynamic>{
            'id': 'head',
            'component': <String, dynamic>{
              'Row': <String, dynamic>{
                'children': <String, dynamic>{
                  'explicitList': <String>['title', 'sev', 'st'],
                },
              },
            },
          },
          <String, dynamic>{
            'id': 'title',
            'weight': 5,
            'component': <String, dynamic>{
              'Text': <String, dynamic>{
                'text': <String, dynamic>{'path': '/title'},
                'usageHint': 'h3',
              },
            },
          },
          <String, dynamic>{
            'id': 'sev',
            'weight': 1,
            'component': <String, dynamic>{
              'Badge': <String, dynamic>{
                'text': <String, dynamic>{'path': '/severity'},
                'tone': item.severity == 'S1' ? 'danger' : 'info',
              },
            },
          },
          <String, dynamic>{
            'id': 'st',
            'weight': 2,
            'component': <String, dynamic>{
              'Badge': <String, dynamic>{
                'text': <String, dynamic>{'path': '/state'},
                'tone': tone,
              },
            },
          },
          <String, dynamic>{
            'id': 'summary',
            'component': <String, dynamic>{
              'Text': <String, dynamic>{
                'text': <String, dynamic>{'path': '/summary'},
                'usageHint': 'caption',
              },
            },
          },
          if (isNeedsInput)
            <String, dynamic>{
              'id': 'answer-input',
              'component': <String, dynamic>{
                'TextField': <String, dynamic>{
                  'label': <String, dynamic>{
                    'literalString': 'Reply to Server Work Item',
                  },
                  'text': <String, dynamic>{'path': '/answer'},
                },
              },
            },
          if (isDriving)
            <String, dynamic>{
              'id': 'prog',
              'component': <String, dynamic>{
                'ProgressBar': <String, dynamic>{
                  'label': <String, dynamic>{
                    'literalString': 'Driving locally via AGY ACP...',
                  },
                  'value': <String, dynamic>{'literalNumber': 0.65},
                },
              },
            },
          <String, dynamic>{
            'id': 'actions',
            'component': <String, dynamic>{
              'Row': <String, dynamic>{
                'children': <String, dynamic>{
                  'explicitList': <String>[
                    'server-btn',
                    'drive-btn',
                    'fleet-btn',
                  ],
                },
              },
            },
          },
          <String, dynamic>{
            'id': 'server-btn',
            'component': <String, dynamic>{
              'Button': <String, dynamic>{
                'primary': mcpConnected || !canDrive,
                'label': serverActionLabel,
                'action': <String, dynamic>{
                  'name': serverActionName,
                  'context': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'key': 'workItemId',
                      'value': <String, dynamic>{'path': '/id'},
                    },
                    if (isNeedsInput)
                      <String, dynamic>{
                        'key': 'answer',
                        'value': <String, dynamic>{'path': '/answer'},
                      },
                  ],
                },
              },
            },
          },
          <String, dynamic>{
            'id': 'drive-btn',
            'component': <String, dynamic>{
              'Button': <String, dynamic>{
                'primary': !mcpConnected && canDrive,
                'label': isDriving
                    ? 'Driving...'
                    : 'Drive with AGY ACP (Local)',
                'action': <String, dynamic>{
                  'name': 'drive_work_item_acp',
                  'context': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'key': 'workItemId',
                      'value': <String, dynamic>{'path': '/id'},
                    },
                  ],
                },
              },
            },
          },
          <String, dynamic>{
            'id': 'fleet-btn',
            'component': <String, dynamic>{
              'Button': <String, dynamic>{
                'primary': false,
                'label': 'Dispatch via Studio Fleet',
                'action': <String, dynamic>{
                  'name': 'dispatch_fleet_task',
                  'context': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'key': 'workItemId',
                      'value': <String, dynamic>{'path': '/id'},
                    },
                  ],
                },
              },
            },
          },
        ],
      },
    });

    store.applyMessage(<String, dynamic>{
      'dataModelUpdate': <String, dynamic>{
        'surfaceId': surfaceId,
        'contents': <Map<String, dynamic>>[
          <String, dynamic>{'key': 'id', 'valueString': item.id},
          <String, dynamic>{'key': 'title', 'valueString': item.title},
          <String, dynamic>{'key': 'severity', 'valueString': item.severity},
          <String, dynamic>{'key': 'state', 'valueString': item.state},
          <String, dynamic>{'key': 'answer', 'valueString': ''},
          <String, dynamic>{
            'key': 'summary',
            'valueString': item.summary.isNotEmpty
                ? item.summary
                : (item.githubUrl ?? 'No brief attached.'),
          },
        ],
      },
    });

    store.applyMessage(<String, dynamic>{
      'beginRendering': <String, dynamic>{
        'surfaceId': surfaceId,
        'root': 'root',
      },
    });

    return store.renderingSurfaces.single;
  }
}

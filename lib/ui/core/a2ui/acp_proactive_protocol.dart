import 'dart:convert';

import '../theme/studio_theme.dart';

enum ProactiveProposalKind {
  config,
  ops,
  ui,
  full,
}

/// System protocol & prompt builders empowering `agy acp` to act as a proactive
/// Config / OPS / UI Copilot that emits live interactive A2UI v0.8 & AGUL blocks
/// directly inside the Flutter chat stream.
class AcpProactiveProtocol {
  /// Builds a concise, machine-precise primer prepended once per ACP session
  /// (invisible in the user's bubble) so `agy acp` knows:
  /// 1) All Studio MCP v2 tool calls are enabled & auto-approved by default.
  /// 2) Exact A2UI v0.8 JSONL & `agul-app/1` schemas rendered natively inline.
  /// 3) Executable Flutter Host actions (`apply_app_config`, `apply_ui_theme`,
  ///    `execute_mcp_operation`, `drive_work_item_acp`, `dispatch_fleet_task`).
  static String buildSessionPrimer({
    required bool mcpConnected,
    required bool mcpReadOnly,
    required bool autoApproveMcp,
    required bool fleetOnline,
    required bool continuousDrive,
    required StudioUiPreferences uiPrefs,
  }) {
    final snapshot = jsonEncode(<String, dynamic>{
      'mcpConnected': mcpConnected,
      'mcpSurface': mcpReadOnly ? '/mcp/v2/read' : '/mcp/v2 (full read-write)',
      'autoApproveMcpPermissions': autoApproveMcp,
      'fleetOnline': fleetOnline,
      'continuousDrive': continuousDrive,
      'ui': <String, dynamic>{
        'accentName': uiPrefs.accentName,
        'density': uiPrefs.density,
        'chatMaxWidth': uiPrefs.chatMaxWidth.round(),
        'showInlineTelemetry': uiPrefs.showInlineTelemetry,
        'darkMode': uiPrefs.darkMode,
      },
    });

    return '''
[AI_KIT_STUDIO_FLUTTER_HOST_PROTOCOL]
You are connected to the native Flutter AI Kit Studio client (`aikit-studio-flutter`).
Live host state: $snapshot

Capabilities & Rules:
1. Full Studio MCP v2 access is enabled by default (`studio_get_started`, `studio_search`, `studio_execute`) and MCP tool permissions are auto-approved. Call Studio MCP tools freely to inspect or optimize Work Items, Schedules, Fleet, Memories, and Ops.
2. DYNAMIC A2UI ON CHAT: Whenever you propose an improvement to App Configuration (Cấu hình), OPS/Schedules/Fleet, or Software UI/UX (Giao diện), OR whenever you want the user to confirm/tune parameters, proactively emit a fenced ```a2ui``` JSONL block (with `surfaceUpdate`, `dataModelUpdate`, `beginRendering`) and optionally a fenced ```agul``` block (`agul-app/1` spec + data) directly in your reply.
3. Supported native A2UI components: `Card`, `Column`, `Row`, `Text` (usageHint: h1|h2|h3|body|caption), `Badge` (tone: info|success|warning|danger), `Button` (primary, label, action:{name, context}), `TextField` (label, text:{path}), `CheckBox` (label, value:{path}), `Slider` (label, value:{path}, min, max), `ProgressBar` (label, value), `CodeBlock` (code), `Divider`, `Icon`.
4. Instant Host-Executed A2UI `action.name` handlers (clicking executes immediately in Flutter AND reports result back to you):
   - `apply_app_config`: context keys `autoApproveMcp` (bool), `mcpReadOnly` (bool), `attachStudioMcp` (bool), `continuousDrive` (bool), `proactiveA2ui` (bool), `fleetComputerName` (string), `fleetOrgId` (string).
   - `apply_ui_theme`: context keys `accentName` (`indigo`|`emerald`|`cyan`|`amber`|`rose`|`#RRGGBB`), `density` (`compact`|`comfortable`|`spacious`), `chatMaxWidth` (number 640..1160), `showInlineTelemetry` (bool), `darkMode` (bool).
   - `execute_mcp_operation`: context keys `toolName` (string), `arguments` (object or JSON string) — executes a Studio MCP v2 operation live.
   - `drive_work_item_acp` / `dispatch_fleet_task`: context key `workItemId` (string).
   - Any other `action.name`: forwarded back to you as a `userAction` JSON envelope so you continue driving autonomously.
[/AI_KIT_STUDIO_FLUTTER_HOST_PROTOCOL]
''';
  }

  /// Builds a focused proactive audit prompt for Config, OPS, UI, or Full Sweep.
  static String buildImprovementPrompt(
    ProactiveProposalKind kind, {
    required bool mcpConnected,
    required StudioUiPreferences uiPrefs,
  }) {
    switch (kind) {
      case ProactiveProposalKind.config:
        return '''
Audit the current Flutter client + Studio MCP/ACP/Fleet configuration and proactively propose concrete improvements.
- Inspect MCP v2 status (`mcpConnected=$mcpConnected`) and if connected, inspect our current Studio setup via MCP tools.
- Emit an interactive ```a2ui``` proposal card in chat using `CheckBox`, `TextField`, and a primary `Button` with `action.name = "apply_app_config"` so I can apply your recommended settings in 1 click.
''';
      case ProactiveProposalKind.ops:
        return '''
Run a proactive OPS audit on AI Kit Studio via your attached MCP v2 tools (`get_schedules`, `get_work_items`, Fleet status).
- Summarize bottlenecks, stuck items, or schedule/prompt improvements with an inline ```agul``` telemetry view (`score-meter`, `metric`, `tips`).
- Emit 1-2 interactive ```a2ui``` action cards (`action.name = "execute_mcp_operation"` or `"drive_work_item_acp"`) so I can approve and execute the top OPS improvements directly from chat.
''';
      case ProactiveProposalKind.ui:
        return '''
Proactively propose UI & UX upgrades for this AI Kit Studio Flutter client (current accent: `${uiPrefs.accentName}`, density: `${uiPrefs.density}`, chatMaxWidth: `${uiPrefs.chatMaxWidth.round()}`, darkMode: `${uiPrefs.darkMode}`).
- Emit an interactive ```a2ui``` live UI configurator card right in chat containing a `Slider` for `/chatMaxWidth` (680..1120), `CheckBox` for `/showInlineTelemetry`, and quick theme buttons (`action.name = "apply_ui_theme"` with `accentName`, `density`, `chatMaxWidth`, `showInlineTelemetry`) so I can preview and apply the UI upgrade immediately on top of this chat.
''';
      case ProactiveProposalKind.full:
        return '''
Run a holistic proactive review across all 3 pillars — **Configuration (Cấu hình)**, **OPS (Schedules / Work Items / Fleet)**, and **Software UI (Giao diện Flutter)** — using your attached Studio MCP v2 tools.
- Emit an inline ```agul``` health summary + interactive ```a2ui``` proposal cards (`apply_app_config`, `execute_mcp_operation`, and `apply_ui_theme`) directly inside this chat so I can review and apply each upgrade in 1 click.
''';
    }
  }

  /// Builds a live welcome message with an embedded A2UI v0.8 card demonstrating
  /// immediate Config + UI self-tuning right inside the chat canvas.
  static String buildWelcomeDynamicA2uiMessage({
    required bool autoApproveMcp,
    required StudioUiPreferences uiPrefs,
  }) {
    final surfaceUpdate = jsonEncode(<String, dynamic>{
      'surfaceUpdate': <String, dynamic>{
        'surfaceId': 'welcome-proactive-copilot',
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
                    'desc',
                    'chk-mcp',
                    'chk-tel',
                    'width-slider',
                    'theme-row',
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
                  'explicitList': <String>['title', 'badge'],
                },
              },
            },
          },
          <String, dynamic>{
            'id': 'title',
            'weight': 4,
            'component': <String, dynamic>{
              'Text': <String, dynamic>{
                'text': <String, dynamic>{
                  'literalString':
                      'Proactive ACP Dynamic A2UI Studio (Config · OPS · UI)',
                },
                'usageHint': 'h3',
              },
            },
          },
          <String, dynamic>{
            'id': 'badge',
            'weight': 2,
            'component': <String, dynamic>{
              'Badge': <String, dynamic>{
                'text': <String, dynamic>{'literalString': 'MCP FULL AUTO'},
                'tone': 'success',
              },
            },
          },
          <String, dynamic>{
            'id': 'desc',
            'component': <String, dynamic>{
              'Text': <String, dynamic>{
                'text': <String, dynamic>{
                  'literalString':
                      'Full Studio MCP v2 call permissions are enabled by default. Chat freely or trigger Config / OPS / UI audits — AGY ACP will proactively emit live A2UI cards right in this stream.',
                },
                'usageHint': 'caption',
              },
            },
          },
          <String, dynamic>{
            'id': 'chk-mcp',
            'component': <String, dynamic>{
              'CheckBox': <String, dynamic>{
                'label': <String, dynamic>{
                  'literalString':
                      'Auto-approve all MCP tool calls by default',
                },
                'value': <String, dynamic>{'path': '/autoApproveMcp'},
              },
            },
          },
          <String, dynamic>{
            'id': 'chk-tel',
            'component': <String, dynamic>{
              'CheckBox': <String, dynamic>{
                'label': <String, dynamic>{
                  'literalString': 'Show inline tool & AGUL telemetry badges',
                },
                'value': <String, dynamic>{'path': '/showInlineTelemetry'},
              },
            },
          },
          <String, dynamic>{
            'id': 'width-slider',
            'component': <String, dynamic>{
              'Slider': <String, dynamic>{
                'label': <String, dynamic>{'literalString': 'Chat A2UI Width'},
                'value': <String, dynamic>{'path': '/chatMaxWidth'},
                'min': 680,
                'max': 1120,
              },
            },
          },
          <String, dynamic>{
            'id': 'theme-row',
            'component': <String, dynamic>{
              'Row': <String, dynamic>{
                'children': <String, dynamic>{
                  'explicitList': <String>[
                    'btn-emerald',
                    'btn-cyan',
                    'btn-indigo',
                  ],
                },
              },
            },
          },
          <String, dynamic>{
            'id': 'btn-emerald',
            'component': <String, dynamic>{
              'Button': <String, dynamic>{
                'primary': true,
                'label': 'Apply Emerald OPS UI',
                'action': <String, dynamic>{
                  'name': 'apply_ui_theme',
                  'context': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'key': 'accentName',
                      'value': <String, dynamic>{'literalString': 'emerald'},
                    },
                    <String, dynamic>{
                      'key': 'density',
                      'value': <String, dynamic>{'literalString': 'compact'},
                    },
                    <String, dynamic>{
                      'key': 'chatMaxWidth',
                      'value': <String, dynamic>{'path': '/chatMaxWidth'},
                    },
                    <String, dynamic>{
                      'key': 'showInlineTelemetry',
                      'value': <String, dynamic>{
                        'path': '/showInlineTelemetry',
                      },
                    },
                    <String, dynamic>{
                      'key': 'autoApproveMcp',
                      'value': <String, dynamic>{'path': '/autoApproveMcp'},
                    },
                  ],
                },
              },
            },
          },
          <String, dynamic>{
            'id': 'btn-cyan',
            'component': <String, dynamic>{
              'Button': <String, dynamic>{
                'primary': false,
                'label': 'Apply Cyan Focus',
                'action': <String, dynamic>{
                  'name': 'apply_ui_theme',
                  'context': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'key': 'accentName',
                      'value': <String, dynamic>{'literalString': 'cyan'},
                    },
                    <String, dynamic>{
                      'key': 'density',
                      'value': <String, dynamic>{
                        'literalString': 'comfortable',
                      },
                    },
                    <String, dynamic>{
                      'key': 'chatMaxWidth',
                      'value': <String, dynamic>{'path': '/chatMaxWidth'},
                    },
                    <String, dynamic>{
                      'key': 'showInlineTelemetry',
                      'value': <String, dynamic>{
                        'path': '/showInlineTelemetry',
                      },
                    },
                    <String, dynamic>{
                      'key': 'autoApproveMcp',
                      'value': <String, dynamic>{'path': '/autoApproveMcp'},
                    },
                  ],
                },
              },
            },
          },
          <String, dynamic>{
            'id': 'btn-indigo',
            'component': <String, dynamic>{
              'Button': <String, dynamic>{
                'primary': false,
                'label': 'Save Config',
                'action': <String, dynamic>{
                  'name': 'apply_app_config',
                  'context': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'key': 'autoApproveMcp',
                      'value': <String, dynamic>{'path': '/autoApproveMcp'},
                    },
                    <String, dynamic>{
                      'key': 'showInlineTelemetry',
                      'value': <String, dynamic>{
                        'path': '/showInlineTelemetry',
                      },
                    },
                    <String, dynamic>{
                      'key': 'chatMaxWidth',
                      'value': <String, dynamic>{'path': '/chatMaxWidth'},
                    },
                  ],
                },
              },
            },
          },
        ],
      },
    });

    final dataModelUpdate = jsonEncode(<String, dynamic>{
      'dataModelUpdate': <String, dynamic>{
        'surfaceId': 'welcome-proactive-copilot',
        'contents': <Map<String, dynamic>>[
          <String, dynamic>{
            'key': 'autoApproveMcp',
            'valueBoolean': autoApproveMcp,
          },
          <String, dynamic>{
            'key': 'showInlineTelemetry',
            'valueBoolean': uiPrefs.showInlineTelemetry,
          },
          <String, dynamic>{
            'key': 'chatMaxWidth',
            'valueNumber': uiPrefs.chatMaxWidth,
          },
        ],
      },
    });

    final beginRendering = jsonEncode(<String, dynamic>{
      'beginRendering': <String, dynamic>{
        'surfaceId': 'welcome-proactive-copilot',
        'root': 'root',
      },
    });

    return '''
Welcome to **AI Kit Studio Dynamic Chat**. All MCP v2 call permissions are enabled by default — adjust the live A2UI controls below or connect `agy acp` to chat and receive proactive Config, OPS, and UI upgrade cards.

```a2ui
$surfaceUpdate
$dataModelUpdate
$beginRendering
```
''';
  }
}

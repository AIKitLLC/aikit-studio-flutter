import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../../data/repositories/local_acp_repository.dart';
import '../../../../data/repositories/studio_mcp_repository.dart';
import '../../../../domain/models/a2ui_models.dart';
import '../../../../domain/models/acp_models.dart';
import '../../../../domain/models/agul_models.dart';
import '../../../../domain/models/mcp_models.dart';

/// Unified MVVM ViewModel for AI Kit Studio Flutter.
/// Coordinates:
/// 1) Studio MCP v2 (`/mcp/v2`),
/// 2) Local ACP (`agy acp --stdio` BYO-Subscription),
/// 3) AGUL (`agul-app/1` schema-driven UI),
/// 4) A2UI v0.8 (`surfaceUpdate` / `dataModelUpdate` / `userAction`).
class StudioShellViewModel extends ChangeNotifier {
  StudioShellViewModel({
    required StudioMcpRepository mcpRepository,
    required LocalAcpRepository acpRepository,
  })  : _mcp = mcpRepository,
        _acp = acpRepository {
    _seedInitialDemoState();
    _listenToAcp();
  }

  final StudioMcpRepository _mcp;
  final LocalAcpRepository _acp;

  StreamSubscription<AcpSessionUpdate>? _acpUpdateSub;
  StreamSubscription<AcpPermissionRequest>? _acpPermSub;

  int _selectedTab = 0;
  int get selectedTab => _selectedTab;

  void selectTab(int index) {
    if (_selectedTab == index) return;
    _selectedTab = index;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // 1. Studio MCP v2 state
  // ---------------------------------------------------------------------------
  McpConnectionConfig _mcpConfig = const McpConnectionConfig(
    endpointUrl: 'https://studio-api.ai-kit.net/mcp/v2',
  );
  McpConnectionConfig get mcpConfig => _mcpConfig;

  bool get mcpConnected => _mcp.isConnected;
  bool get mcpSupportsBrowserLogin => _mcp.supportsBrowserLogin;
  String? get mcpSessionId => _mcp.sessionId;
  bool _mcpBusy = false;
  bool get mcpBusy => _mcpBusy;
  bool _mcpSigningIn = false;
  bool get mcpSigningIn => _mcpSigningIn;
  bool get mcpReadOnlySurface => _mcpConfig.endpointUrl.endsWith('/mcp/v2/read');
  String? _mcpError;
  String? get mcpError => _mcpError;

  List<McpToolDescriptor> _mcpTools = StudioMcpRepository.sampleOperations();
  List<McpToolDescriptor> get mcpTools => _mcpTools;

  McpToolDescriptor? _selectedTool;
  McpToolDescriptor? get selectedTool =>
      _selectedTool ?? (_mcpTools.isNotEmpty ? _mcpTools.first : null);

  String _lastMcpOutput =
      'Offline sample catalog loaded. Click "Sign in with AI Kit Studio" to authenticate via browser OAuth 2.1 PKCE and load all 220+ live Studio operations.';
  String get lastMcpOutput => _lastMcpOutput;

  void updateMcpConfig({String? endpointUrl, String? bearerToken}) {
    _mcpConfig = _mcpConfig.copyWith(
      endpointUrl: endpointUrl,
      bearerToken: bearerToken,
    );
    notifyListeners();
  }

  /// Switches between `/mcp/v2` (read-write) and `/mcp/v2/read` (read-only).
  void setMcpReadOnlySurface(bool readOnly) {
    final uri = Uri.tryParse(_mcpConfig.endpointUrl);
    final origin = uri != null && uri.hasScheme
        ? '${uri.scheme}://${uri.authority}'
        : 'https://studio-api.ai-kit.net';
    final nextUrl = readOnly ? '$origin/mcp/v2/read' : '$origin/mcp/v2';
    _mcpConfig = _mcpConfig.copyWith(endpointUrl: nextUrl);
    notifyListeners();
  }

  /// Opens the system browser for 1-click OAuth 2.1 + PKCE sign-in and
  /// immediately connects to Studio MCP v2.
  Future<void> signInMcpWithBrowser() async {
    _mcpSigningIn = true;
    _mcpBusy = true;
    _mcpError = null;
    notifyListeners();
    try {
      final result = await _mcp.signInWithBrowser(_mcpConfig);
      _mcpConfig = result.config;
      _lastMcpOutput =
          const JsonEncoder.withIndent('  ').convert(result.serverInfo);
      await searchMcpTools(query: '');
    } catch (e) {
      _mcpError = e.toString();
    } finally {
      _mcpSigningIn = false;
      _mcpBusy = false;
      notifyListeners();
    }
  }

  Future<void> cancelMcpBrowserSignIn() async {
    await _mcp.cancelBrowserSignIn();
    _mcpSigningIn = false;
    _mcpBusy = false;
    notifyListeners();
  }

  /// Silently restores saved OAuth credentials (and refreshes if needed) on launch.
  Future<void> restoreSavedMcpSession() async {
    try {
      final restored = await _mcp.restoreSavedSession(_mcpConfig);
      if (restored == null) return;
      _mcpConfig = restored.config;
      _lastMcpOutput =
          const JsonEncoder.withIndent('  ').convert(restored.serverInfo);
      await searchMcpTools(query: '');
    } catch (_) {
      // Leave offline preview ready without alarming the user on stale cache.
    }
  }

  Future<void> connectMcp() async {
    _mcpBusy = true;
    _mcpError = null;
    notifyListeners();
    try {
      final info = await _mcp.connect(_mcpConfig);
      _lastMcpOutput = const JsonEncoder.withIndent('  ').convert(info);
      await searchMcpTools(query: '');
    } catch (e) {
      _mcpError = e.toString();
    } finally {
      _mcpBusy = false;
      notifyListeners();
    }
  }

  Future<void> signOutMcp() async {
    await _mcp.signOut();
    _mcpConfig = _mcpConfig.copyWith(bearerToken: '');
    _mcpError = null;
    _mcpTools = StudioMcpRepository.sampleOperations();
    _selectedTool = _mcpTools.first;
    _lastMcpOutput = 'Signed out and cleared saved OAuth credentials.';
    notifyListeners();
  }

  void disconnectMcp() {
    _mcp.disconnect();
    _mcpError = null;
    _mcpTools = StudioMcpRepository.sampleOperations();
    _selectedTool = _mcpTools.first;
    _lastMcpOutput = 'Disconnected. Switched back to offline sample catalog.';
    notifyListeners();
  }

  Future<void> searchMcpTools({String query = '', String area = 'all'}) async {
    if (!_mcp.isConnected) {
      final q = query.trim().toLowerCase();
      final samples = StudioMcpRepository.sampleOperations();
      _mcpTools = samples.where((t) {
        final matchArea = area == 'all' || t.area == area;
        final matchQuery = q.isEmpty ||
            t.name.toLowerCase().contains(q) ||
            t.description.toLowerCase().contains(q);
        return matchArea && matchQuery;
      }).toList(growable: false);
      _selectedTool = _mcpTools.isNotEmpty ? _mcpTools.first : null;
      notifyListeners();
      return;
    }

    _mcpBusy = true;
    _mcpError = null;
    notifyListeners();
    try {
      final tools = await _mcp.searchOperations(
        config: _mcpConfig,
        query: query,
        area: area,
        includeSchema: true,
        limit: 25,
      );
      _mcpTools = tools;
      _selectedTool = tools.isNotEmpty ? tools.first : null;
    } catch (e) {
      _mcpError = e.toString();
    } finally {
      _mcpBusy = false;
      notifyListeners();
    }
  }

  void selectMcpTool(McpToolDescriptor tool) {
    _selectedTool = tool;
    notifyListeners();
  }

  Future<void> executeSelectedMcpTool(Map<String, dynamic> args) async {
    final tool = selectedTool;
    if (tool == null) return;
    if (!_mcp.isConnected) {
      _lastMcpOutput = const JsonEncoder.withIndent('  ').convert(
        <String, dynamic>{
          'mode': 'offline_preview',
          'tool': tool.name,
          'arguments': args,
          'note': 'Connect to Studio MCP v2 with a Bearer token to execute live.',
        },
      );
      notifyListeners();
      return;
    }

    _mcpBusy = true;
    _mcpError = null;
    notifyListeners();
    try {
      final result = await _mcp.executeOperation(
        config: _mcpConfig,
        toolName: tool.name,
        arguments: args,
      );
      if (result.parsedJson != null) {
        _lastMcpOutput =
            const JsonEncoder.withIndent('  ').convert(result.parsedJson);
      } else {
        _lastMcpOutput = result.rawText;
      }
      if (result.isError) {
        _mcpError = 'Tool returned an error (see output panel).';
      }
    } catch (e) {
      _mcpError = e.toString();
    } finally {
      _mcpBusy = false;
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------------------
  // 2. Local ACP (`agy acp --stdio`) state
  // ---------------------------------------------------------------------------
  bool get acpSupported => _acp.isSupported;
  bool get acpConnected => _acp.isRunning && _acp.session != null;
  AcpAgentInfo? get acpAgentInfo => _acp.agentInfo;
  AcpSessionInfo? get acpSession => _acp.session;

  String _acpExecutable = 'agy';
  String get acpExecutable => _acpExecutable;
  String _acpWorkspace = '.';
  String get acpWorkspace => _acpWorkspace;

  bool _acpBusy = false;
  bool get acpBusy => _acpBusy;
  String? _acpError;
  String? get acpError => _acpError;
  int? _acpTokensUsed;
  int? get acpTokensUsed => _acpTokensUsed;
  int? _acpTokenWindow;
  int? get acpTokenWindow => _acpTokenWindow;

  final List<AcpChatMessage> _chatMessages = <AcpChatMessage>[];
  List<AcpChatMessage> get chatMessages =>
      List<AcpChatMessage>.unmodifiable(_chatMessages);

  AcpPermissionRequest? _pendingPermission;
  AcpPermissionRequest? get pendingPermission => _pendingPermission;

  void updateAcpSettings({String? executable, String? workspace}) {
    if (executable != null) _acpExecutable = executable;
    if (workspace != null) _acpWorkspace = workspace;
    notifyListeners();
  }

  Future<void> connectAcp() async {
    _acpBusy = true;
    _acpError = null;
    notifyListeners();
    try {
      final result = await _acp.connect(
        executable: _acpExecutable,
        workspacePath: _acpWorkspace,
      );
      _chatMessages.add(
        AcpChatMessage(
          id: 'sys-${DateTime.now().microsecondsSinceEpoch}',
          role: 'system',
          text:
              'Connected to ${result.agent.name} v${result.agent.version} (ACP v${result.agent.protocolVersion}) • Session ${result.session.sessionId.substring(0, result.session.sessionId.length.clamp(0, 8))} • ${result.session.availableModels.length} models available.',
        ),
      );
    } catch (e) {
      _acpError = e.toString();
    } finally {
      _acpBusy = false;
      notifyListeners();
    }
  }

  Future<void> disconnectAcp() async {
    await _acp.disconnect();
    _pendingPermission = null;
    _acpError = null;
    notifyListeners();
  }

  Future<void> selectAcpModel(String modelId) async {
    try {
      await _acp.selectModel(modelId);
      notifyListeners();
    } catch (e) {
      _acpError = e.toString();
      notifyListeners();
    }
  }

  Future<void> sendAcpPrompt(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _acpBusy) return;

    _chatMessages.add(
      AcpChatMessage(
        id: 'usr-${DateTime.now().microsecondsSinceEpoch}',
        role: 'user',
        text: trimmed,
      ),
    );
    _chatMessages.add(
      AcpChatMessage(
        id: 'ast-${DateTime.now().microsecondsSinceEpoch}',
        role: 'assistant',
        text: '',
        isStreaming: true,
      ),
    );
    _acpBusy = true;
    _acpError = null;
    notifyListeners();

    try {
      await _acp.prompt(trimmed);
    } catch (e) {
      _acpError = e.toString();
      _appendToLatestAssistant('\n[Error: $e]');
    } finally {
      _finalizeLatestAssistant();
      _acpBusy = false;
      notifyListeners();
    }
  }

  Future<void> answerAcpPermission(String optionId) async {
    final req = _pendingPermission;
    if (req == null) return;
    _pendingPermission = null;
    notifyListeners();
    await _acp.respondPermission(rpcId: req.rpcId, optionId: optionId);
  }

  void _listenToAcp() {
    _acpUpdateSub = _acp.updates.listen((update) {
      switch (update.kind) {
        case AcpUpdateKind.messageChunk:
          _appendToLatestAssistant(update.text);
          break;
        case AcpUpdateKind.thoughtChunk:
          _appendThoughtToLatestAssistant(update.text);
          break;
        case AcpUpdateKind.toolCall:
        case AcpUpdateKind.toolCallUpdate:
          _appendToolEventToLatestAssistant(
            '${update.toolTitle} (${update.toolStatus})',
          );
          break;
        case AcpUpdateKind.usageUpdate:
          _acpTokensUsed = update.tokensUsed;
          _acpTokenWindow = update.tokenWindow;
          break;
        case AcpUpdateKind.availableCommands:
        case AcpUpdateKind.unknown:
          break;
      }
      notifyListeners();
    });

    _acpPermSub = _acp.permissionRequests.listen((request) {
      _pendingPermission = request;
      notifyListeners();
    });
  }

  void _appendToLatestAssistant(String chunk) {
    if (_chatMessages.isEmpty || _chatMessages.last.role != 'assistant') return;
    final last = _chatMessages.last;
    _chatMessages[_chatMessages.length - 1] =
        last.copyWith(text: last.text + chunk);
  }

  void _appendThoughtToLatestAssistant(String chunk) {
    if (_chatMessages.isEmpty || _chatMessages.last.role != 'assistant') return;
    final last = _chatMessages.last;
    _chatMessages[_chatMessages.length - 1] =
        last.copyWith(thought: last.thought + chunk);
  }

  void _appendToolEventToLatestAssistant(String event) {
    if (_chatMessages.isEmpty || _chatMessages.last.role != 'assistant') return;
    final last = _chatMessages.last;
    _chatMessages[_chatMessages.length - 1] =
        last.copyWith(toolEvents: <String>[...last.toolEvents, event]);
  }

  void _finalizeLatestAssistant() {
    if (_chatMessages.isEmpty || _chatMessages.last.role != 'assistant') return;
    _chatMessages[_chatMessages.length - 1] =
        _chatMessages.last.copyWith(isStreaming: false);
  }

  // ---------------------------------------------------------------------------
  // 3. AGUL (`agul-app/1`) Sandbox state
  // ---------------------------------------------------------------------------
  late AgulAppSpec _agulSpec;
  AgulAppSpec get agulSpec => _agulSpec;

  Map<String, dynamic> _agulResultData = const <String, dynamic>{};
  Map<String, dynamic> get agulResultData => _agulResultData;

  void runAgulApp(Map<String, dynamic> input) {
    final prsOpen = (input['openPrs'] as num?)?.toDouble() ?? 10;
    final zombies = (input['zombieThreads'] as num?)?.toDouble() ?? 0;
    final passRate = (input['schedulePassRate'] as num?)?.toDouble() ?? 100;
    final mode = (input['cadenceMode'] ?? 'staggered').toString();

    final penalty = (zombies * 20) + (prsOpen > 12 ? (prsOpen - 12) * 2 : 0);
    final bonus = mode == 'staggered' ? 5 : 0;
    final score = (passRate - penalty + bonus).clamp(0, 100);

    _agulResultData = <String, dynamic>{
      'headline': score >= 80
          ? 'Studio Dogfood Loop is Healthy ($mode)'
          : 'Attention Needed: Queue / Zombie Pressure Detected',
      'score': score,
      'metrics': <String, dynamic>{
        'freeSlots': '${(3 - zombies).clamp(0, 3).toInt()} / 3',
        'openPrs': prsOpen.toInt(),
      },
      'benchmark': <String, dynamic>{
        'current': '${score.toStringAsFixed(0)}%',
        'target': '≥ 85%',
      },
      'trend': <Map<String, dynamic>>[
        {'label': 'D-3', 'value': 55},
        {'label': 'D-2', 'value': 68},
        {'label': 'D-1', 'value': 82},
        {'label': 'Now', 'value': score.round()},
      ],
      'actions': <String>[
        if (zombies > 0)
          'Unstick ${zombies.toInt()} zombie thread(s) via Maintenance #7 before Review #6 fires',
        if (prsOpen > 8)
          'Sweep oldest non-draft PRs with anti-preamble review brief',
        'Keep staggered :00 / :10 / :20 schedule cadence to maintain 0× HTTP 429',
      ],
      'tips': <String>[
        'Never pass autoStart:true from scheduled sweeps; omit it so full slots queue as stopped.',
        'Attach A2UI approval cards for Tier B writes and WHY suggestion selection.',
      ],
    };
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // 4. A2UI v0.8 Interactive Surfaces state
  // ---------------------------------------------------------------------------
  final A2uiSurfaceStore _a2uiStore = A2uiSurfaceStore();
  List<A2uiSurfaceState> get a2uiSurfaces => _a2uiStore.renderingSurfaces;

  final List<String> _a2uiActionLog = <String>[];
  List<String> get a2uiActionLog => List<String>.unmodifiable(_a2uiActionLog);

  void handleA2uiDataChange(String surfaceId, String path, Object? value) {
    _a2uiStore.updateLocalValue(surfaceId, path, value);
    notifyListeners();
  }

  void handleA2uiUserAction(A2uiUserAction action) {
    final pretty = const JsonEncoder.withIndent('  ')
        .convert(action.toEnvelopeJson());
    _a2uiActionLog.insert(0, pretty);
    if (_a2uiActionLog.length > 20) {
      _a2uiActionLog.removeLast();
    }
    notifyListeners();
  }

  String? injectA2uiJsonl(String rawJsonl) {
    try {
      for (final line in const LineSplitter().convert(rawJsonl)) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        final decoded = jsonDecode(trimmed);
        if (decoded is Map) {
          _a2uiStore.applyMessage(Map<String, dynamic>.from(decoded));
        }
      }
      notifyListeners();
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  void _seedInitialDemoState() {
    _agulSpec = AgulAppSpec.fromJson(<String, dynamic>{
      'specVersion': 'agul-app/1',
      'app': <String, dynamic>{
        'slug': 'dogfood-health-score',
        'title': 'AI Kit Studio · Dogfood Loop Health (agul-app/1)',
        'pain':
            'Score schedule reliability, 3-slot queue saturation, and PR throughput natively from JSON Schema.',
        'kind': 'tool',
      },
      'input': <String, dynamic>{
        'schema': <String, dynamic>{
          'type': 'object',
          'required': <String>['openPrs', 'schedulePassRate'],
          'properties': <String, dynamic>{
            'cadenceMode': <String, dynamic>{
              'type': 'string',
              'title': 'Schedule Cadence',
              'x-agul-widget': 'choice-cards',
              'x-agul-choices': <Map<String, String>>[
                {'value': 'staggered', 'label': 'Staggered (:00/:10/:20)'},
                {'value': 'parallel', 'label': 'Parallel Burst'},
              ],
              'default': 'staggered',
            },
            'schedulePassRate': <String, dynamic>{
              'type': 'number',
              'title': 'Schedule Pass Rate',
              'x-agul-unit': '%',
              'default': 100,
            },
            'openPrs': <String, dynamic>{
              'type': 'integer',
              'title': 'Open Non-Draft PRs',
              'x-agul-unit': 'PRs',
              'default': 8,
            },
            'zombieThreads': <String, dynamic>{
              'type': 'integer',
              'title': 'Zombie Working Threads (>90m)',
              'default': 0,
            },
          },
        },
        'example': <String, dynamic>{
          'cadenceMode': 'staggered',
          'schedulePassRate': 100,
          'openPrs': 8,
          'zombieThreads': 0,
        },
        'primaryFields': <String>['cadenceMode', 'schedulePassRate'],
      },
      'result': <String, dynamic>{
        'view': <Map<String, dynamic>>[
          {'widget': 'headline', 'bind': '/headline'},
          {'widget': 'score-meter', 'bind': '/score', 'label': 'Loop Health Score'},
          {
            'widget': 'metric',
            'bind': '/metrics/freeSlots',
            'label': 'Available Working Thread Slots',
            'primary': true,
          },
          {
            'widget': 'benchmark',
            'bind': '/benchmark',
            'label': 'Dogfood Target Benchmark',
          },
          {'widget': 'chart', 'bind': '/trend', 'label': '4-Day Reliability Trend'},
          {'widget': 'actions', 'bind': '/actions', 'label': 'Recommended Actions'},
          {'widget': 'tips', 'bind': '/tips', 'label': 'Playbook Notes'},
        ],
      },
    });
    runAgulApp(_agulSpec.inputExample);

    // Seed 2 real AI Kit Studio A2UI v0.8 interactive surfaces
    const initialA2uiMessages = <Map<String, dynamic>>[
      // Surface 1: WHY Suggestion Picker (PR #7808)
      <String, dynamic>{
        'surfaceUpdate': <String, dynamic>{
          'surfaceId': 'why-approval-7808',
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
                      'header-row',
                      'desc',
                      'choices',
                      'custom-note',
                      'divider',
                      'actions-row',
                    ],
                  },
                },
              },
            },
            <String, dynamic>{
              'id': 'header-row',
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
              'weight': 3,
              'component': <String, dynamic>{
                'Text': <String, dynamic>{
                  'text': <String, dynamic>{'path': '/title'},
                  'usageHint': 'h3',
                },
              },
            },
            <String, dynamic>{
              'id': 'badge',
              'weight': 1,
              'component': <String, dynamic>{
                'Badge': <String, dynamic>{
                  'text': <String, dynamic>{'literalString': 'WHY v4 · #7808'},
                  'tone': 'success',
                },
              },
            },
            <String, dynamic>{
              'id': 'desc',
              'component': <String, dynamic>{
                'Text': <String, dynamic>{
                  'text': <String, dynamic>{'path': '/question'},
                  'usageHint': 'caption',
                },
              },
            },
            <String, dynamic>{
              'id': 'choices',
              'component': <String, dynamic>{
                'MultipleChoice': <String, dynamic>{
                  'selections': <String, dynamic>{'path': '/selectedOption'},
                  'options': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'value': '1',
                      'label': <String, dynamic>{
                        'literalString':
                            '1. Use official ACP stdio (`agy acp`) — zero OAuth spoofing',
                      },
                    },
                    <String, dynamic>{
                      'value': '2',
                      'label': <String, dynamic>{
                        'literalString':
                            '2. Use org BYOK GEMINI_API_KEY via Google Cloud Credits',
                      },
                    },
                    <String, dynamic>{
                      'value': '3',
                      'label': <String, dynamic>{
                        'literalString':
                            '3. Support both ACP local & BYOK API Key (user-selectable)',
                      },
                    },
                  ],
                },
              },
            },
            <String, dynamic>{
              'id': 'custom-note',
              'component': <String, dynamic>{
                'TextField': <String, dynamic>{
                  'label': <String, dynamic>{
                    'literalString': 'Or write your own WHY wording',
                  },
                  'text': <String, dynamic>{'path': '/customWhy'},
                },
              },
            },
            <String, dynamic>{
              'id': 'divider',
              'component': <String, dynamic>{'Divider': <String, dynamic>{}},
            },
            <String, dynamic>{
              'id': 'actions-row',
              'component': <String, dynamic>{
                'Row': <String, dynamic>{
                  'children': <String, dynamic>{
                    'explicitList': <String>['approve-btn', 'reject-btn'],
                  },
                },
              },
            },
            <String, dynamic>{
              'id': 'approve-btn',
              'component': <String, dynamic>{
                'Button': <String, dynamic>{
                  'primary': true,
                  'label': 'Confirm WHY & Drive',
                  'action': <String, dynamic>{
                    'name': 'confirm_why_decision',
                    'context': <Map<String, dynamic>>[
                      <String, dynamic>{
                        'key': 'selectedOption',
                        'value': <String, dynamic>{'path': '/selectedOption'},
                      },
                      <String, dynamic>{
                        'key': 'customWhy',
                        'value': <String, dynamic>{'path': '/customWhy'},
                      },
                    ],
                  },
                },
              },
            },
            <String, dynamic>{
              'id': 'reject-btn',
              'component': <String, dynamic>{
                'Button': <String, dynamic>{
                  'primary': false,
                  'label': 'Reject Suggestions',
                  'action': <String, dynamic>{
                    'name': 'reject_why_decision',
                    'context': <Map<String, dynamic>>[],
                  },
                },
              },
            },
          ],
        },
      },
      <String, dynamic>{
        'dataModelUpdate': <String, dynamic>{
          'surfaceId': 'why-approval-7808',
          'contents': <Map<String, dynamic>>[
            <String, dynamic>{
              'key': 'title',
              'valueString': 'Confirm Project WHY for Desktop AI Provider',
            },
            <String, dynamic>{
              'key': 'question',
              'valueString':
                  'Once approved, the project coordinator remembers this WHY and autonomously drives future tasks (Tier B writes still require human approval).',
            },
            <String, dynamic>{'key': 'selectedOption', 'valueString': '3'},
            <String, dynamic>{'key': 'customWhy', 'valueString': ''},
          ],
        },
      },
      <String, dynamic>{
        'beginRendering': <String, dynamic>{
          'surfaceId': 'why-approval-7808',
          'root': 'root',
        },
      },
      // Surface 2: Tier B Security Approval Card (SEC-40)
      <String, dynamic>{
        'surfaceUpdate': <String, dynamic>{
          'surfaceId': 'tier-b-approval',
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
                      'top',
                      'detail',
                      'confirm-check',
                      'btn-row',
                    ],
                  },
                },
              },
            },
            <String, dynamic>{
              'id': 'top',
              'component': <String, dynamic>{
                'Row': <String, dynamic>{
                  'children': <String, dynamic>{
                    'explicitList': <String>['t', 'b'],
                  },
                },
              },
            },
            <String, dynamic>{
              'id': 't',
              'weight': 3,
              'component': <String, dynamic>{
                'Text': <String, dynamic>{
                  'text': <String, dynamic>{
                    'literalString': 'Tier B Tool Approval Required (SEC-40)',
                  },
                  'usageHint': 'h3',
                },
              },
            },
            <String, dynamic>{
              'id': 'b',
              'weight': 1,
              'component': <String, dynamic>{
                'Badge': <String, dynamic>{
                  'text': <String, dynamic>{'literalString': 'Needs Approval'},
                  'tone': 'warning',
                },
              },
            },
            <String, dynamic>{
              'id': 'detail',
              'component': <String, dynamic>{
                'Text': <String, dynamic>{
                  'text': <String, dynamic>{'path': '/summary'},
                  'usageHint': 'caption',
                },
              },
            },
            <String, dynamic>{
              'id': 'confirm-check',
              'component': <String, dynamic>{
                'CheckBox': <String, dynamic>{
                  'label': <String, dynamic>{
                    'literalString': 'I verified target organization and scope',
                  },
                  'value': <String, dynamic>{'path': '/verified'},
                },
              },
            },
            <String, dynamic>{
              'id': 'btn-row',
              'component': <String, dynamic>{
                'Row': <String, dynamic>{
                  'children': <String, dynamic>{
                    'explicitList': <String>['allow', 'deny'],
                  },
                },
              },
            },
            <String, dynamic>{
              'id': 'allow',
              'component': <String, dynamic>{
                'Button': <String, dynamic>{
                  'primary': true,
                  'label': 'Approve Once',
                  'action': <String, dynamic>{
                    'name': 'approve_tool_call',
                    'context': <Map<String, dynamic>>[
                      <String, dynamic>{
                        'key': 'tool',
                        'value': <String, dynamic>{'path': '/tool'},
                      },
                      <String, dynamic>{
                        'key': 'verified',
                        'value': <String, dynamic>{'path': '/verified'},
                      },
                    ],
                  },
                },
              },
            },
            <String, dynamic>{
              'id': 'deny',
              'component': <String, dynamic>{
                'Button': <String, dynamic>{
                  'primary': false,
                  'label': 'Deny',
                  'action': <String, dynamic>{
                    'name': 'deny_tool_call',
                    'context': <Map<String, dynamic>>[
                      <String, dynamic>{
                        'key': 'tool',
                        'value': <String, dynamic>{'path': '/tool'},
                      },
                    ],
                  },
                },
              },
            },
          ],
        },
      },
      <String, dynamic>{
        'dataModelUpdate': <String, dynamic>{
          'surfaceId': 'tier-b-approval',
          'contents': <Map<String, dynamic>>[
            <String, dynamic>{
              'key': 'tool',
              'valueString': 'post_schedules_id_test',
            },
            <String, dynamic>{
              'key': 'summary',
              'valueString':
                  'Agent requested to execute `post_schedules_id_test` on Schedule #7 (Self-Healing Maintenance) in org 58.',
            },
            <String, dynamic>{'key': 'verified', 'valueBoolean': true},
          ],
        },
      },
      <String, dynamic>{
        'beginRendering': <String, dynamic>{
          'surfaceId': 'tier-b-approval',
          'root': 'root',
        },
      },
    ];

    for (final msg in initialA2uiMessages) {
      _a2uiStore.applyMessage(msg);
    }
  }

  @override
  void dispose() {
    _acpUpdateSub?.cancel();
    _acpPermSub?.cancel();
    _acp.disconnect();
    super.dispose();
  }
}

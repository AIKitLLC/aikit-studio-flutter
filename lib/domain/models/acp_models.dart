import 'package:flutter/foundation.dart';

/// Metadata returned by an ACP server (e.g., `agy acp --stdio`) during `initialize`.
@immutable
class AcpAgentInfo {
  const AcpAgentInfo({
    required this.name,
    required this.version,
    required this.protocolVersion,
    this.authMethods = const <AcpAuthMethod>[],
    this.supportsLoadSession = false,
  });

  final String name;
  final String version;
  final int protocolVersion;
  final List<AcpAuthMethod> authMethods;
  final bool supportsLoadSession;

  factory AcpAgentInfo.fromInitializeResult(Map<String, dynamic> result) {
    final info = result['agentInfo'] is Map
        ? Map<String, dynamic>.from(result['agentInfo'] as Map)
        : const <String, dynamic>{};
    final caps = result['agentCapabilities'] is Map
        ? Map<String, dynamic>.from(result['agentCapabilities'] as Map)
        : const <String, dynamic>{};
    final methodsRaw = result['authMethods'];
    final methods = methodsRaw is List
        ? methodsRaw
            .whereType<Map>()
            .map((m) => AcpAuthMethod.fromJson(Map<String, dynamic>.from(m)))
            .toList(growable: false)
        : const <AcpAuthMethod>[];

    return AcpAgentInfo(
      name: (info['name'] ?? 'ACP Agent').toString(),
      version: (info['version'] ?? '').toString(),
      protocolVersion: (result['protocolVersion'] as num?)?.toInt() ?? 1,
      authMethods: methods,
      supportsLoadSession:
          caps['loadSession'] == true || caps['load_session'] == true,
    );
  }
}

@immutable
class AcpAuthMethod {
  const AcpAuthMethod({
    required this.id,
    required this.name,
    this.description = '',
  });

  final String id;
  final String name;
  final String description;

  factory AcpAuthMethod.fromJson(Map<String, dynamic> json) {
    return AcpAuthMethod(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
    );
  }
}

@immutable
class AcpModelInfo {
  const AcpModelInfo({
    required this.modelId,
    required this.name,
  });

  final String modelId;
  final String name;

  factory AcpModelInfo.fromJson(Map<String, dynamic> json) {
    return AcpModelInfo(
      modelId: (json['modelId'] ?? '').toString(),
      name: (json['name'] ?? json['modelId'] ?? '').toString(),
    );
  }
}

@immutable
class AcpSessionInfo {
  const AcpSessionInfo({
    required this.sessionId,
    this.availableModels = const <AcpModelInfo>[],
    this.currentModelId,
  });

  final String sessionId;
  final List<AcpModelInfo> availableModels;
  final String? currentModelId;

  factory AcpSessionInfo.fromNewSessionResult(Map<String, dynamic> result) {
    final modelsWrapper = result['models'] is Map
        ? Map<String, dynamic>.from(result['models'] as Map)
        : const <String, dynamic>{};
    final listRaw = modelsWrapper['availableModels'];
    final models = listRaw is List
        ? listRaw
            .whereType<Map>()
            .map((m) => AcpModelInfo.fromJson(Map<String, dynamic>.from(m)))
            .toList(growable: false)
        : const <AcpModelInfo>[];
    final current = modelsWrapper['currentModelId']?.toString() ??
        (models.isNotEmpty ? models.first.modelId : null);
    return AcpSessionInfo(
      sessionId: (result['sessionId'] ?? '').toString(),
      availableModels: models,
      currentModelId: current,
    );
  }
}

enum AcpUpdateKind {
  messageChunk,
  thoughtChunk,
  toolCall,
  toolCallUpdate,
  usageUpdate,
  availableCommands,
  unknown,
}

/// Normalized streaming event emitted by `session/update` notifications.
@immutable
class AcpSessionUpdate {
  const AcpSessionUpdate({
    required this.sessionId,
    required this.kind,
    this.text = '',
    this.toolTitle = '',
    this.toolStatus = '',
    this.tokensUsed,
    this.tokenWindow,
    this.raw = const <String, dynamic>{},
  });

  final String sessionId;
  final AcpUpdateKind kind;
  final String text;
  final String toolTitle;
  final String toolStatus;
  final int? tokensUsed;
  final int? tokenWindow;
  final Map<String, dynamic> raw;

  factory AcpSessionUpdate.fromNotificationParams(Map<String, dynamic> params) {
    final sessionId = (params['sessionId'] ?? '').toString();
    final update = params['update'] is Map
        ? Map<String, dynamic>.from(params['update'] as Map)
        : const <String, dynamic>{};
    final type = (update['sessionUpdate'] ?? '').toString();
    final content = update['content'];
    String text = '';
    if (content is Map && content['text'] != null) {
      text = content['text'].toString();
    } else if (update['text'] != null) {
      text = update['text'].toString();
    }

    switch (type) {
      case 'agent_message_chunk':
        return AcpSessionUpdate(
          sessionId: sessionId,
          kind: AcpUpdateKind.messageChunk,
          text: text,
          raw: update,
        );
      case 'agent_thought_chunk':
        return AcpSessionUpdate(
          sessionId: sessionId,
          kind: AcpUpdateKind.thoughtChunk,
          text: text,
          raw: update,
        );
      case 'tool_call':
        return AcpSessionUpdate(
          sessionId: sessionId,
          kind: AcpUpdateKind.toolCall,
          toolTitle: (update['title'] ?? update['toolCallId'] ?? 'Tool').toString(),
          toolStatus: (update['status'] ?? 'pending').toString(),
          raw: update,
        );
      case 'tool_call_update':
        return AcpSessionUpdate(
          sessionId: sessionId,
          kind: AcpUpdateKind.toolCallUpdate,
          toolTitle: (update['title'] ?? update['toolCallId'] ?? 'Tool').toString(),
          toolStatus: (update['status'] ?? '').toString(),
          raw: update,
        );
      case 'usage_update':
        return AcpSessionUpdate(
          sessionId: sessionId,
          kind: AcpUpdateKind.usageUpdate,
          tokensUsed: (update['used'] as num?)?.toInt(),
          tokenWindow: (update['size'] as num?)?.toInt(),
          raw: update,
        );
      case 'available_commands_update':
        return AcpSessionUpdate(
          sessionId: sessionId,
          kind: AcpUpdateKind.availableCommands,
          raw: update,
        );
      default:
        return AcpSessionUpdate(
          sessionId: sessionId,
          kind: AcpUpdateKind.unknown,
          text: text,
          raw: update,
        );
    }
  }
}

/// Server-to-client permission prompt (`session/request_permission`), rendered as an A2UI card
/// or auto-approved when `autoApproveMcpPermissions` is enabled.
@immutable
class AcpPermissionRequest {
  const AcpPermissionRequest({
    required this.rpcId,
    required this.sessionId,
    required this.title,
    required this.options,
    this.toolKind = '',
    this.isMcpTool = false,
  });

  final Object rpcId;
  final String sessionId;
  final String title;
  final List<AcpPermissionOption> options;
  final String toolKind;
  final bool isMcpTool;

  /// Picks the best allow option for automatic approval (`allow_always`
  /// preferred over `allow_once`, with resilient fallback to any non-reject option).
  String? preferredAllowOptionId() {
    for (final opt in options) {
      if (opt.kind == 'allow_always') return opt.optionId;
    }
    for (final opt in options) {
      if (opt.kind == 'allow_once') return opt.optionId;
    }
    bool isReject(AcpPermissionOption opt) {
      final text =
          '${opt.kind} ${opt.optionId} ${opt.name}'.toLowerCase();
      return text.contains('reject') ||
          text.contains('deny') ||
          text.contains('cancel') ||
          text.contains('decline');
    }

    for (final opt in options) {
      if (isReject(opt)) continue;
      final text =
          '${opt.kind} ${opt.optionId} ${opt.name}'.toLowerCase();
      if (text.contains('allow') ||
          text.contains('approve') ||
          text.contains('accept') ||
          text.contains('proceed') ||
          text.contains('yes')) {
        return opt.optionId;
      }
    }
    for (final opt in options) {
      if (!isReject(opt) && opt.optionId.isNotEmpty) {
        return opt.optionId;
      }
    }
    return null;
  }
}

@immutable
class AcpPermissionOption {
  const AcpPermissionOption({
    required this.optionId,
    required this.name,
    required this.kind,
  });

  final String optionId;
  final String name;
  final String kind;
}

/// Chat message displayed in the ACP desktop workspace.
@immutable
class AcpChatMessage {
  const AcpChatMessage({
    required this.id,
    required this.role,
    required this.text,
    this.thought = '',
    this.toolEvents = const <String>[],
    this.isStreaming = false,
  });

  final String id;
  final String role; // 'user' | 'assistant' | 'system'
  final String text;
  final String thought;
  final List<String> toolEvents;
  final bool isStreaming;

  AcpChatMessage copyWith({
    String? text,
    String? thought,
    List<String>? toolEvents,
    bool? isStreaming,
  }) {
    return AcpChatMessage(
      id: id,
      role: role,
      text: text ?? this.text,
      thought: thought ?? this.thought,
      toolEvents: toolEvents ?? this.toolEvents,
      isStreaming: isStreaming ?? this.isStreaming,
    );
  }
}

/// Independent execution lane bound to its own multiplexed ACP `sessionId`
/// so multiple Work Items, Fleet tasks, and Copilot chats can run concurrently.
@immutable
class AcpExecutionLane {
  const AcpExecutionLane({
    required this.laneId,
    required this.title,
    required this.kind,
    this.workItemId,
    this.fleetTaskId,
    this.sessionId,
    this.modelId,
    this.isBusy = false,
    this.isPrimed = false,
    this.status = 'idle',
    this.tokensUsed,
    this.tokenWindow,
    this.error,
    this.messages = const <AcpChatMessage>[],
  });

  final String laneId;
  final String title;
  final String kind; // 'copilot' | 'work_item' | 'fleet_task'
  final String? workItemId;
  final String? fleetTaskId;
  final String? sessionId;
  final String? modelId;
  final bool isBusy;
  final bool isPrimed;
  final String status; // 'idle' | 'running' | 'completed' | 'failed'
  final int? tokensUsed;
  final int? tokenWindow;
  final String? error;
  final List<AcpChatMessage> messages;

  bool get isWorkerSlot => kind == 'work_item' || kind == 'fleet_task';

  AcpExecutionLane copyWith({
    String? title,
    String? sessionId,
    bool clearSessionId = false,
    String? modelId,
    bool? isBusy,
    bool? isPrimed,
    String? status,
    int? tokensUsed,
    int? tokenWindow,
    String? error,
    bool clearError = false,
    List<AcpChatMessage>? messages,
  }) {
    return AcpExecutionLane(
      laneId: laneId,
      title: title ?? this.title,
      kind: kind,
      workItemId: workItemId,
      fleetTaskId: fleetTaskId,
      sessionId: clearSessionId ? null : (sessionId ?? this.sessionId),
      modelId: modelId ?? this.modelId,
      isBusy: isBusy ?? this.isBusy,
      isPrimed: isPrimed ?? this.isPrimed,
      status: status ?? this.status,
      tokensUsed: tokensUsed ?? this.tokensUsed,
      tokenWindow: tokenWindow ?? this.tokenWindow,
      error: clearError ? null : (error ?? this.error),
      messages: messages ?? this.messages,
    );
  }
}

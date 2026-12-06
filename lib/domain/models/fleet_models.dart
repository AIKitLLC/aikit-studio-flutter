import 'package:flutter/foundation.dart';

/// Saved Fleet Computer credential (`akf_...`) enabling AI Kit Studio
/// to push/dispatch tasks 2-way to this Flutter Desktop node.
@immutable
class FleetCredential {
  const FleetCredential({
    required this.studioUrl,
    required this.computerId,
    required this.credential,
    this.organizationId,
  });

  final String studioUrl;
  final String computerId;
  final String credential;
  final String? organizationId;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'studioUrl': studioUrl,
        'computerId': computerId,
        'credential': credential,
        if (organizationId != null) 'organizationId': organizationId,
      };

  factory FleetCredential.fromJson(Map<String, dynamic> json) {
    return FleetCredential(
      studioUrl: (json['studioUrl'] ?? '').toString(),
      computerId: (json['computerId'] ?? '').toString(),
      credential: (json['credential'] ?? '').toString(),
      organizationId: json['organizationId']?.toString(),
    );
  }
}

/// Task claimed from `/api/fleet/computers/claim` for local ACP execution.
@immutable
class FleetTask {
  const FleetTask({
    required this.taskId,
    required this.botKey,
    required this.toolName,
    required this.arguments,
    this.brief = '',
    this.status = 'running',
    this.output = '',
  });

  final String taskId;
  final String botKey;
  final String toolName;
  final Map<String, dynamic> arguments;
  final String brief;
  final String status; // 'running' | 'completed' | 'failed'
  final String output;

  String get promptText {
    final argPrompt = arguments['prompt']?.toString().trim() ?? '';
    if (argPrompt.isNotEmpty && brief.isNotEmpty) {
      return '$argPrompt\n\nContext:\n$brief';
    }
    return argPrompt.isNotEmpty ? argPrompt : brief;
  }

  FleetTask copyWith({String? status, String? output}) {
    return FleetTask(
      taskId: taskId,
      botKey: botKey,
      toolName: toolName,
      arguments: arguments,
      brief: brief,
      status: status ?? this.status,
      output: output ?? this.output,
    );
  }

  factory FleetTask.fromClaimJson(Map<String, dynamic> json) {
    final call = json['call'] is Map
        ? Map<String, dynamic>.from(json['call'] as Map)
        : const <String, dynamic>{};
    final args = call['arguments'] is Map
        ? Map<String, dynamic>.from(call['arguments'] as Map)
        : const <String, dynamic>{};
    final msgs = json['pendingMessages'];
    final briefParts = <String>[];
    if (msgs is List) {
      for (final m in msgs.whereType<Map>()) {
        final content = m['content'];
        if (content is Map && content['text'] != null) {
          briefParts.add(content['text'].toString());
        }
      }
    }
    return FleetTask(
      taskId: (json['taskId'] ?? json['id'] ?? '').toString(),
      botKey: (json['botKey'] ?? 'antigravity-acp').toString(),
      toolName: (call['name'] ?? 'computer.use').toString(),
      arguments: args,
      brief: briefParts.join('\n'),
    );
  }
}

/// Lightweight summary of a Studio Organization loaded via MCP v2 (`get_organizations`).
@immutable
class StudioOrganizationSummary {
  const StudioOrganizationSummary({
    required this.id,
    required this.name,
    this.slug = '',
    this.publicId = '',
  });

  /// Numeric organization ID string required by `/api/fleet/organizations/{organizationId}/*`.
  final String id;
  final String name;
  final String slug;
  final String publicId;

  factory StudioOrganizationSummary.fromJson(Map<String, dynamic> json) {
    return StudioOrganizationSummary(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Organization').toString(),
      slug: (json['slug'] ?? '').toString(),
      publicId: (json['publicId'] ?? '').toString(),
    );
  }
}

/// Lightweight summary of a Studio Work Item loaded via MCP v2 (`get_work_items`).
@immutable
class StudioWorkItemSummary {
  const StudioWorkItemSummary({
    required this.id,
    required this.title,
    required this.state,
    this.severity = 'S2',
    this.summary = '',
    this.githubUrl,
    this.outcome,
    this.updatedAt = '',
  });

  final String id;
  final String title;
  final String state;
  final String severity;
  final String summary;
  final String? githubUrl;
  final String? outcome;
  final String updatedAt;

  factory StudioWorkItemSummary.fromJson(Map<String, dynamic> json) {
    return StudioWorkItemSummary(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? 'Untitled Work Item').toString(),
      state: (json['state'] ?? json['status'] ?? 'stopped').toString(),
      severity: (json['severity'] ?? 'S2').toString(),
      summary: (json['summary'] ?? '').toString(),
      githubUrl: json['githubUrl']?.toString(),
      outcome: json['outcome']?.toString(),
      updatedAt: (json['updatedAt'] ?? '').toString(),
    );
  }
}

import 'package:http/http.dart' as http;

import '../../domain/models/fleet_models.dart';

/// Web/non-IO stub for [FleetNodeService].
class FleetNodeService {
  FleetNodeService({http.Client? httpClient, String? storageFilePath});

  static const String clientVersion = '0.2.0';
  static const String mcpProtocolVersion = '2026-07-28';
  static const String botKey = 'antigravity-acp';

  bool get isSupported => false;

  Map<String, dynamic> buildManifest({
    required String computerName,
    int maxConcurrency = 2,
  }) =>
      const <String, dynamic>{};

  String hashManifest(Map<String, dynamic> manifest) => '';

  Future<FleetCredential> enroll({
    required String studioUrl,
    required String code,
    required String computerName,
    String? organizationId,
  }) async {
    throw UnsupportedError('Fleet Node requires desktop IO.');
  }

  Future<void> syncManifest(
    FleetCredential cred,
    Map<String, dynamic> manifest,
  ) async {}

  Future<bool> heartbeat({
    required FleetCredential cred,
    required String manifestHash,
    required int activeTaskCount,
    required String botStatus,
  }) async =>
      false;

  Future<List<FleetTask>> claimTasks({
    required FleetCredential cred,
    int maxTasks = 1,
    int waitMs = 15000,
  }) async =>
      const <FleetTask>[];

  Future<void> postTaskMessage({
    required FleetCredential cred,
    required String taskId,
    required String kind,
    required String text,
  }) async {}

  Future<void> reportTask({
    required FleetCredential cred,
    required String taskId,
    required bool success,
    required String outputText,
    String? errorCode,
  }) async {}

  Future<FleetCredential?> loadSavedCredential(String studioUrl) async => null;

  Future<void> clearSavedCredential() async {}
}

import 'dart:io';

import 'package:aikit_studio_flutter/data/repositories/local_acp_repository.dart';
import 'package:aikit_studio_flutter/data/repositories/studio_mcp_repository.dart';
import 'package:aikit_studio_flutter/data/services/acp_stdio_service.dart';
import 'package:aikit_studio_flutter/data/services/mcp_http_service.dart';
import 'package:aikit_studio_flutter/ui/features/studio/view_models/studio_shell_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../scripts/check_pr_doctrine.dart';

/// Automated Architecture, Security, Cost & UX Invariant Gate.
///
/// Enforces docs/ARCHITECTURE.md and docs/DOCTRINE.md deterministically on
/// every `flutter test` run. Ratchet baselines may ONLY shrink, never grow.

final RegExp _importDirectiveRe = RegExp(
  r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

List<File> _dartFilesUnder(String relativeDir) {
  final dir = Directory('${Directory.current.path}/$relativeDir');
  if (!dir.existsSync()) return <File>[];
  final files = <File>[];
  for (final entity in dir.listSync(recursive: true, followLinks: false)) {
    if (entity is File && entity.path.endsWith('.dart')) {
      files.add(entity);
    }
  }
  files.sort((a, b) => a.path.compareTo(b.path));
  return files;
}

String _relPath(File file) => file.path
    .replaceFirst('${Directory.current.path}/', '')
    .replaceAll('\\', '/');

List<String> _extractImports(File file) {
  final content = file.readAsStringSync();
  return _importDirectiveRe
      .allMatches(content)
      .map((m) => m.group(1)!)
      .toList(growable: false);
}

void main() {
  group('Architecture Gates (docs/ARCHITECTURE.md)', () {
    test(
      'ARCH-01: lib/domain/** is pure (no data, ui, dart:io, http, or material_ui)',
      () {
        final violations = <String>[];
        for (final file in _dartFilesUnder('lib/domain')) {
          final rel = _relPath(file);
          for (final uri in _extractImports(file)) {
            final forbidden =
                uri.contains('/data/') ||
                uri.startsWith('../data/') ||
                uri.contains('/ui/') ||
                uri.startsWith('../ui/') ||
                uri == 'dart:io' ||
                uri.startsWith('package:http/') ||
                uri.startsWith('package:material_ui/') ||
                uri == 'package:flutter/material.dart';
            if (forbidden) {
              violations.add('$rel imports forbidden dependency "$uri"');
            }
          }
        }
        expect(violations, isEmpty, reason: violations.join('\n'));
      },
    );

    test('ARCH-02: lib/data/** never imports lib/ui/** or material_ui', () {
      final violations = <String>[];
      for (final file in _dartFilesUnder('lib/data')) {
        final rel = _relPath(file);
        for (final uri in _extractImports(file)) {
          final forbidden =
              uri.contains('/ui/') ||
              uri.startsWith('../ui/') ||
              uri.startsWith('package:material_ui/') ||
              uri == 'package:flutter/material.dart';
          if (forbidden) {
            violations.add('$rel imports forbidden UI dependency "$uri"');
          }
        }
      }
      expect(violations, isEmpty, reason: violations.join('\n'));
    });

    test(
      'ARCH-03: dart:io is strictly isolated inside *_io.dart files under lib/',
      () {
        final violations = <String>[];
        for (final file in _dartFilesUnder('lib')) {
          final rel = _relPath(file);
          final importsDartIo = _extractImports(file).contains('dart:io');
          if (importsDartIo && !rel.endsWith('_io.dart')) {
            violations.add(
              '$rel imports dart:io directly (must be isolated behind *_io.dart conditional export)',
            );
          }
        }
        expect(violations, isEmpty, reason: violations.join('\n'));
      },
    );

    test(
      'ARCH-04: Zero legacy package:flutter/material.dart imports (use package:material_ui)',
      () {
        final violations = <String>[];
        for (final dir in const <String>['lib', 'test']) {
          for (final file in _dartFilesUnder(dir)) {
            final rel = _relPath(file);
            if (_extractImports(
              file,
            ).contains('package:flutter/material.dart')) {
              violations.add(
                '$rel imports legacy package:flutter/material.dart',
              );
            }
          }
        }
        expect(violations, isEmpty, reason: violations.join('\n'));
      },
    );

    test(
      'ARCH-05: views and ui/core never import data/; view_models direct service imports ratcheted <= 1',
      () {
        final viewViolations = <String>[];
        for (final dir in const <String>['lib/ui/core', 'lib/ui/features']) {
          for (final file in _dartFilesUnder(dir)) {
            final rel = _relPath(file);
            if (rel.contains('/view_models/')) continue;
            for (final uri in _extractImports(file)) {
              if (uri.contains('/data/') || uri.startsWith('../data/')) {
                viewViolations.add('$rel directly imports data layer "$uri"');
              }
            }
          }
        }
        expect(viewViolations, isEmpty, reason: viewViolations.join('\n'));

        // Monotonic ratchet allowlist for direct data/services imports in view_models.
        // Lower this list when FleetNodeRepository is extracted.
        const allowedServiceImports = <String>{
          'lib/ui/features/studio/view_models/studio_shell_view_model.dart -> ../../../../data/services/fleet_node_service.dart',
        };
        final observedServiceImports = <String>[];
        for (final file in _dartFilesUnder('lib/ui/features')) {
          final rel = _relPath(file);
          if (!rel.contains('/view_models/')) continue;
          for (final uri in _extractImports(file)) {
            if (uri.contains('data/services/')) {
              final edge = '$rel -> $uri';
              observedServiceImports.add(edge);
              if (!allowedServiceImports.contains(edge)) {
                fail(
                  'ARCH-05 ratchet violation: unexpected direct service import "$edge"',
                );
              }
            }
          }
        }
        expect(
          observedServiceImports.length,
          lessThanOrEqualTo(allowedServiceImports.length),
        );
      },
    );

    test(
      'MAINT-01: Monotonic file-size ratchet under lib/ (default <= 600 lines)',
      () {
        const defaultMaxLines = 600;
        // Grandfathered baselines — may ONLY shrink, never grow.
        const grandfatheredCaps = <String, int>{
          'lib/ui/core/agul/agul_renderer.dart': 635,
          'lib/ui/features/studio/view_models/studio_shell_view_model.dart':
              2500,
        };

        final violations = <String>[];
        for (final file in _dartFilesUnder('lib')) {
          final rel = _relPath(file);
          final lineCount = file.readAsLinesSync().length;
          final cap = grandfatheredCaps[rel] ?? defaultMaxLines;
          if (lineCount > cap) {
            violations.add(
              '$rel has $lineCount lines (exceeds monotonic cap of $cap)',
            );
          }
        }
        expect(violations, isEmpty, reason: violations.join('\n'));
      },
    );
  });

  group('Security, Cost & Non-Friction Behavioral Gates (docs/DOCTRINE.md)', () {
    test(
      'SEC-01: Public repo has all governance files and zero secret/private leaks',
      () {
        final violations = scanRepoForHygiene(Directory.current);
        expect(violations, isEmpty, reason: violations.join('\n'));
      },
    );

    test(
      'COST-01 & UX-01: StudioShellViewModel defaults enforce Server-First, bounded caps, and Non-Friction First',
      () {
        final vm = StudioShellViewModel(
          mcpRepository: StudioMcpRepository(service: McpHttpService()),
          acpRepository: LocalAcpRepository(service: AcpStdioService()),
        );
        addTearDown(vm.dispose);

        // COST-01: Server-First & strictly bounded usage guardrails
        expect(
          vm.autoDriveMode,
          'server_first',
          reason:
              'D-07/COST-01: Default auto-drive mode must stay server_first (0 local tokens).',
        );
        expect(
          vm.maxAutoRunsPerHour,
          inInclusiveRange(1, 20),
          reason:
              'D-07/COST-01: Hourly auto-drive circuit-breaker must stay bounded.',
        );
        expect(
          vm.autoCloseWorkerSessions,
          isTrue,
          reason:
              'D-07/COST-01: Background worker ACP sessions must auto-close on completion.',
        );
        expect(
          StudioShellViewModel.workItemCooldownDuration,
          greaterThanOrEqualTo(const Duration(minutes: 5)),
          reason:
              'D-07/COST-01: Per-item cooldown must prevent tight recursion loops.',
        );
        expect(
          vm.maxConcurrency,
          inInclusiveRange(1, 6),
          reason:
              'D-07/COST-01: Concurrent ACP execution slots must stay bounded.',
        );

        // UX-01: Non-Friction First (D-06)
        expect(
          vm.autoApproveMcpPermissions,
          isTrue,
          reason:
              'D-06/UX-01: Non-Friction First requires auto-approve ON by default.',
        );
        expect(
          vm.proactiveA2uiEnabled,
          isTrue,
          reason:
              'D-06/UX-01: Proactive inline A2UI copilot must be ON by default.',
        );
      },
    );
  });
}

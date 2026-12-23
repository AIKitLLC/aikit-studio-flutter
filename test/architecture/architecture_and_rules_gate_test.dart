import 'dart:io';

import 'package:aikit_studio_flutter/data/repositories/studio_mcp_repository.dart';
import 'package:aikit_studio_flutter/data/services/mcp_http_service.dart';
import 'package:aikit_studio_flutter/ui/features/studio/view_models/studio_shell_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../scripts/check_pr_doctrine.dart';

/// Automated Architecture, Security & Compact-UX Invariant Gate.
///
/// Enforces docs/ARCHITECTURE.md and docs/DOCTRINE.md deterministically on
/// every `flutter test` run. All monotonic ratchets are at 0 exceptions.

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
            if (_extractImports(file).contains('package:flutter/material.dart')) {
              violations.add('$rel imports legacy package:flutter/material.dart');
            }
          }
        }
        expect(violations, isEmpty, reason: violations.join('\n'));
      },
    );

    test(
      'ARCH-05: Zero direct data/ imports from views/ui/core and zero direct data/services/ imports from view_models',
      () {
        final violations = <String>[];
        for (final dir in const <String>['lib/ui/core', 'lib/ui/features']) {
          for (final file in _dartFilesUnder(dir)) {
            final rel = _relPath(file);
            final isViewModel = rel.contains('/view_models/');
            for (final uri in _extractImports(file)) {
              if (!isViewModel &&
                  (uri.contains('/data/') || uri.startsWith('../data/'))) {
                violations.add('$rel directly imports data layer "$uri"');
              }
              if (isViewModel && uri.contains('data/services/')) {
                violations.add(
                  '$rel directly imports data/services "$uri" (use a repository)',
                );
              }
            }
          }
        }
        expect(violations, isEmpty, reason: violations.join('\n'));
      },
    );

    test(
      'MAINT-01: Every Dart file under lib/ stays <= 600 lines (0 grandfathered exceptions)',
      () {
        const defaultMaxLines = 600;
        final violations = <String>[];
        for (final file in _dartFilesUnder('lib')) {
          final rel = _relPath(file);
          final lineCount = file.readAsLinesSync().length;
          if (lineCount > defaultMaxLines) {
            violations.add(
              '$rel has $lineCount lines (exceeds cap of $defaultMaxLines)',
            );
          }
        }
        expect(violations, isEmpty, reason: violations.join('\n'));
      },
    );
  });

  group('Security & Server-Driven UX Gates (docs/DOCTRINE.md)', () {
    test(
      'SEC-01: Public repo has all governance files and zero secret/private leaks',
      () {
        final violations = scanRepoForHygiene(Directory.current);
        expect(violations, isEmpty, reason: violations.join('\n'));
      },
    );

    test(
      'UX-01 & COST-01: StudioShellViewModel starts compact, server-driven (0 local loops), with 1-click OAuth A2UI welcome',
      () {
        final vm = StudioShellViewModel(
          mcpRepository: StudioMcpRepository(service: McpHttpService()),
        );
        addTearDown(vm.dispose);

        expect(vm.uiPreferences.density, 'compact');
        expect(vm.uiPreferences.darkMode, isTrue);
        expect(vm.mcpConnected, isFalse);
        expect(vm.cachedUiSurfaceCount, 0);
        expect(vm.activeSurface, isNotNull);
        expect(vm.activeSurface!.isRendering, isTrue);
        expect(vm.activeSurface!.surfaceId, 'studio-welcome');
      },
    );
  });
}

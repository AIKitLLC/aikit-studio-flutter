import 'dart:io';

/// Deterministic PR Doctrine & Public-Repo Hygiene Gate for aikit-studio-flutter.
///
/// Usage:
///   dart run scripts/check_pr_doctrine.dart --scan-repo
///   dart run scripts/check_pr_doctrine.dart --pr-body-file path/to/body.md
///   dart run scripts/check_pr_doctrine.dart --pr-body-env PR_BODY
///
/// Enforces docs/DOCTRINE.md rules D-01, D-03, D-04, D-08, D-09 without
/// external Node/Python dependencies.

const List<String> requiredGovernanceFiles = <String>[
  'CLAUDE.md',
  'AGENTS.md',
  'docs/DOCTRINE.md',
  'docs/ARCHITECTURE.md',
  '.github/pull_request_template.md',
  '.github/ISSUE_TEMPLATE/task.yml',
  'test/architecture/architecture_and_rules_gate_test.dart',
];

final List<({String id, RegExp pattern, String reason})> _secretPatterns =
    <({String id, RegExp pattern, String reason})>[
      (
        id: 'SEC-KEY-OPENAI',
        pattern: RegExp(r'\bsk-(?:proj-)?[A-Za-z0-9_-]{24,}\b'),
        reason: 'Possible API secret key committed in repository',
      ),
      (
        id: 'SEC-KEY-GITHUB',
        pattern: RegExp(r'\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}\b'),
        reason: 'Possible GitHub token committed in repository',
      ),
      (
        id: 'SEC-KEY-AWS',
        pattern: RegExp(r'\bAKIA[0-9A-Z]{16}\b'),
        reason: 'Possible AWS access key committed in repository',
      ),
      (
        id: 'SEC-KEY-PEM',
        pattern: RegExp(r'-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----'),
        reason: 'Private key block committed in repository',
      ),
      (
        id: 'SEC-PRIVATE-REPO-LEAK',
        pattern: RegExp(
          r'AIKitLLC/lumilink-'
          'be',
          caseSensitive: false,
        ),
        reason: 'Private backend repository reference in public Flutter repo',
      ),
    ];

final List<({String name, RegExp heading, int minChars})> _requiredPrSections =
    <({String name, RegExp heading, int minChars})>[
      (
        name: 'Why (D-01)',
        heading: RegExp(
          r'^#{2,3}\s+Why\b',
          multiLine: true,
          caseSensitive: false,
        ),
        minChars: 15,
      ),
      (
        name: 'First Principle (D-03)',
        heading: RegExp(
          r'^#{2,3}\s+First\s+Principle\b',
          multiLine: true,
          caseSensitive: false,
        ),
        minChars: 15,
      ),
      (
        name: 'Options Considered (D-04)',
        heading: RegExp(
          r'^#{2,3}\s+Options(?:\s+Considered)?\b',
          multiLine: true,
          caseSensitive: false,
        ),
        minChars: 10,
      ),
      (
        name: 'Instruction Delta (D-09)',
        heading: RegExp(
          r'^#{2,3}\s+Instruction\s+Delta\b',
          multiLine: true,
          caseSensitive: false,
        ),
        minChars: 4,
      ),
    ];

final RegExp _htmlCommentRe = RegExp(r'<!--[\s\S]*?-->');
final RegExp _placeholderOnlyRe = RegExp(
  r'^(?:tbd|todo|n/?a|\.\.\.|-+|fill\s+me)$',
  caseSensitive: false,
);

/// Strips HTML comments and extracts the body content under a matched heading
/// until the next markdown heading of level 2 or 3.
String _extractSectionBody(String markdown, RegExp heading) {
  final match = heading.firstMatch(markdown);
  if (match == null) return '';

  final afterHeadingLineEnd = markdown.indexOf('\n', match.end);
  if (afterHeadingLineEnd == -1) return '';

  final remainder = markdown.substring(afterHeadingLineEnd + 1);
  final nextHeading = RegExp(
    r'^#{2,3}\s+',
    multiLine: true,
  ).firstMatch(remainder);
  final rawSection = nextHeading == null
      ? remainder
      : remainder.substring(0, nextHeading.start);

  return rawSection.replaceAll(_htmlCommentRe, '').trim();
}

/// Validates a PR body against docs/DOCTRINE.md (D-01, D-03, D-04, D-08, D-09).
/// Returns an empty list when valid, or human-readable violation strings.
List<String> validatePrBody(String prBody) {
  final violations = <String>[];
  final normalized = prBody.replaceAll('\r\n', '\n').trim();

  if (normalized.isEmpty) {
    return <String>[
      'PR description is empty. Follow .github/pull_request_template.md (docs/DOCTRINE.md).',
    ];
  }

  for (final section in _requiredPrSections) {
    final match = section.heading.firstMatch(normalized);
    if (match == null) {
      violations.add('Missing required section heading: ## ${section.name}');
      continue;
    }

    final content = _extractSectionBody(normalized, section.heading);
    if (content.length < section.minChars ||
        _placeholderOnlyRe.hasMatch(content)) {
      violations.add(
        'Section "${section.name}" must contain substantive content '
        '(at least ${section.minChars} characters, no placeholder text).',
      );
    }
  }

  // Enforce D-01 ordering: Why must appear before What Changed (if present).
  final whyMatch = _requiredPrSections.first.heading.firstMatch(normalized);
  final whatMatch = RegExp(
    r'^#{2,3}\s+What(?:\s+Changed)?\b',
    multiLine: true,
    caseSensitive: false,
  ).firstMatch(normalized);
  if (whyMatch != null &&
      whatMatch != null &&
      whyMatch.start > whatMatch.start) {
    violations.add(
      'D-01 violation: "## Why" must appear before "## What Changed".',
    );
  }

  // Scan PR body itself for secrets or private-repo leaks (D-08).
  for (final rule in _secretPatterns) {
    if (rule.pattern.hasMatch(normalized)) {
      violations.add('${rule.id}: ${rule.reason} (found in PR body)');
    }
  }

  return violations;
}

/// Scans repository governance files and source/doc directories for D-08 hygiene.
List<String> scanRepoForHygiene(Directory root) {
  final violations = <String>[];

  for (final relPath in requiredGovernanceFiles) {
    final file = File('${root.path}/$relPath');
    if (!file.existsSync()) {
      violations.add(
        'GOVERNANCE-MISSING: Required file "$relPath" does not exist.',
      );
    }
  }

  const scanDirs = <String>['lib', 'test', 'docs', '.github', 'scripts'];
  const rootFiles = <String>[
    'README.md',
    'CLAUDE.md',
    'AGENTS.md',
    'pubspec.yaml',
  ];

  final filesToScan = <File>[];
  for (final name in rootFiles) {
    final file = File('${root.path}/$name');
    if (file.existsSync()) filesToScan.add(file);
  }
  for (final dirName in scanDirs) {
    final dir = Directory('${root.path}/$dirName');
    if (!dir.existsSync()) continue;
    for (final entity in dir.listSync(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final path = entity.path;
      if (path.endsWith('.dart') ||
          path.endsWith('.md') ||
          path.endsWith('.yml') ||
          path.endsWith('.yaml') ||
          path.endsWith('.json')) {
        filesToScan.add(entity);
      }
    }
  }

  for (final file in filesToScan) {
    final relPath = file.path.replaceFirst('${root.path}/', '');
    final content = file.readAsStringSync();
    for (final rule in _secretPatterns) {
      if (rule.pattern.hasMatch(content)) {
        violations.add('${rule.id} in $relPath: ${rule.reason}');
      }
    }
  }

  return violations;
}

void main(List<String> args) {
  var scanRepo = false;
  String? prBody;

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--scan-repo') {
      scanRepo = true;
    } else if (arg == '--pr-body-file' && i + 1 < args.length) {
      final file = File(args[++i]);
      if (!file.existsSync()) {
        stderr.writeln('ERROR: PR body file not found: ${file.path}');
        exitCode = 2;
        return;
      }
      prBody = file.readAsStringSync();
    } else if (arg == '--pr-body-env' && i + 1 < args.length) {
      final envKey = args[++i];
      prBody = Platform.environment[envKey] ?? '';
    }
  }

  if (!scanRepo && prBody == null) {
    stderr.writeln(
      'Usage:\n'
      '  dart run scripts/check_pr_doctrine.dart --scan-repo\n'
      '  dart run scripts/check_pr_doctrine.dart --pr-body-file <file>\n'
      '  dart run scripts/check_pr_doctrine.dart --pr-body-env <ENV_VAR>',
    );
    exitCode = 2;
    return;
  }

  final violations = <String>[];

  if (scanRepo) {
    violations.addAll(scanRepoForHygiene(Directory.current));
  }

  if (prBody != null) {
    violations.addAll(validatePrBody(prBody));
  }

  if (violations.isEmpty) {
    stdout.writeln(
      'PASS: Doctrine & hygiene gate succeeded with 0 violations.',
    );
    return;
  }

  stderr.writeln(
    'FAIL: Doctrine & hygiene gate found ${violations.length} violation(s):',
  );
  for (final v in violations) {
    stderr.writeln('  - $v');
  }
  exitCode = 1;
}

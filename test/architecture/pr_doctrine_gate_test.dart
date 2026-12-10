import 'package:flutter_test/flutter_test.dart';

import '../../scripts/check_pr_doctrine.dart';

void main() {
  group('PR Doctrine Gate (scripts/check_pr_doctrine.dart)', () {
    test(
      'accepts a complete PR body following .github/pull_request_template.md',
      () {
        const validBody = '''
## Why
Prevent silent client-side OAuth regressions and keep layer boundaries enforced automatically.

## Score
Score: I5 × C5 ÷ E2 = 12.5

## First Principle
1. Ground truth: CI only checks lint and unit tests, not layer coupling or PR reasoning.
2. Dropped assumption: Writing guidelines in a README alone keeps future PRs compliant.
3. Consequence: Encode WHY, rules, and automated ratchet gates directly in CI.

## Options Considered
- Option A (chosen): Pure Dart doctrine + architecture gate running inside flutter test and CI.
- Option B: External Node.js checker script (rejected: adds extra runtime dependency).

## What Changed
Added doctrine docs, architecture gate tests, and PR doctrine CI workflow.

## Instruction Delta
Added CLAUDE.md, AGENTS.md, docs/DOCTRINE.md, docs/ARCHITECTURE.md, and PR doctrine CI gate.
''';
        expect(validatePrBody(validBody), isEmpty);
      },
    );

    test(
      'rejects empty PR body or missing required WHY/First Principle/Options/Instruction Delta sections',
      () {
        expect(validatePrBody(''), isNotEmpty);

        const missingWhy = '''
## What Changed
Refactored a button color.
''';
        final violations = validatePrBody(missingWhy);
        expect(violations.any((v) => v.contains('Why (D-01)')), isTrue);
        expect(
          violations.any((v) => v.contains('First Principle (D-03)')),
          isTrue,
        );
        expect(
          violations.any((v) => v.contains('Options Considered (D-04)')),
          isTrue,
        );
        expect(
          violations.any((v) => v.contains('Instruction Delta (D-09)')),
          isTrue,
        );
      },
    );

    test(
      'rejects placeholder-only or HTML-comment-only sections and reversed Why/What order',
      () {
        const badOrderAndPlaceholder = '''
## What Changed
Did some edits.

## Why
<!-- Required -->
TBD

## First Principle
1. Ground truth: real code check verified.

## Options Considered
- Option A vs Option B reversible default.

## Instruction Delta
none
''';
        final violations = validatePrBody(badOrderAndPlaceholder);
        expect(
          violations.any((v) => v.contains('substantive content')),
          isTrue,
        );
        expect(violations.any((v) => v.contains('D-01 violation')), isTrue);
      },
    );

    test('rejects leaked secret patterns in PR description', () {
      final token = 'ghp_${'a' * 24}';
      final bodyWithSecret =
          '''
## Why
Testing secret scanner catches credentials before merge.

## First Principle
1. Ground truth: public PR bodies are visible to everyone.

## Options Considered
- Option A (chosen): block tokens in PR body automatically.

## Instruction Delta
none

Debug leak: $token
''';
      final violations = validatePrBody(bodyWithSecret);
      expect(violations.any((v) => v.contains('SEC-KEY-GITHUB')), isTrue);
    });
  });
}

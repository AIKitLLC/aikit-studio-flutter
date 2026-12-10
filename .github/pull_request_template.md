## Why
<!-- Required (D-01): State the problem/goal and the consequence of not making this change. -->

## Score
<!-- Issue priority from D-02, e.g. Score: I4 × C4 ÷ E2 = 8.0 (or "Security — priority #1") -->

## First Principle
<!-- Required (D-03):
1. Ground truth:
2. Dropped assumption:
3. Consequence:
-->

## Options Considered
<!-- Required (D-04): List at least 2 options, mark the chosen reversible default, and note how to change it. -->

## What Changed
<!-- Concise summary of implementation changes -->

## Architecture & Gate Checklist
- [ ] Respects layer boundaries (`ARCH-01`..`ARCH-05`) and `dart:io` conditional exports (`docs/ARCHITECTURE.md`)
- [ ] Uses `package:material_ui/material_ui.dart` only (`ARCH-04`)
- [ ] Does not raise any monotonic ratchet baseline (`MAINT-01`)
- [ ] Preserves Server-First / bounded usage (`COST-01`) and Non-Friction defaults (`UX-01`)
- [ ] Zero secrets, private-repo references, or fake sample data (`SEC-01`, `D-08`)

## Verification
<!-- Exact commands run locally and their observed results (SSOT — D-05):
- `flutter analyze --fatal-infos`
- `flutter test`
- `dart run scripts/check_pr_doctrine.dart --scan-repo`
-->

## Instruction Delta
<!-- Required (D-09): What rule, gate, or doc changed due to this PR? Write "none" if unchanged. -->

Closes #

# CLAUDE.md

Hard invariants and entry pointers for every human and AI agent working in `aikit-studio-flutter`.
The reasoning lives in `docs/DOCTRINE.md`; the architecture laws and monotonic ratchet baselines live in `docs/ARCHITECTURE.md`. Do not duplicate rules or measurements into this file.

`AGENTS.md` points here. This file is the single agent entry point for this repository.

## Read First

- **Doctrine (`docs/DOCTRINE.md`):** Read before opening any issue, PR, commit, or doc.
  - **D-01 WHY First:** Every issue, PR, commit, and architectural change starts with *Why* (problem + consequence of inaction) before *What*.
  - **D-02 Scoring:** Rank work with `Score = Impact × Confidence ÷ Effort` (1–5 each). Security always jumps the queue regardless of score.
  - **D-03 First Principle:** State ground truth, dropped assumption, and consequence before implementing non-trivial changes.
  - **D-04 Multi-Options & Async-First:** List options, choose one reversible default, document how to change it. Stop only for irreversible actions (secrets, production releases, destructive data changes, external sends).
  - **D-05 SSOT First (`SSOT-VIOLATION` = BLOCK):** Always verify live code, tests, CI, and protocol responses directly. Never assert stale secondary notes or chat memory as live fact.
  - **D-06 Non-Friction First:** Root WHY is zero friction for end users — 1-click OAuth/approval, 0 manual copy-paste tokens, no interrupting permission modals by default.
  - **D-07 Server-First & Bounded Usage:** Prefer server-native Studio workflows (`server_first`, 0 local tokens), hard hourly auto-drive caps, per-item cooldowns, and auto-closing background worker sessions.
  - **D-08 Public Repo Hygiene:** This repository is **PUBLIC**. Never commit secrets, tokens, internal private-repo links, or fake/stub sample payloads in production paths.
- **Architecture & Ratchet (`docs/ARCHITECTURE.md`):** Layer boundaries, `dart:io` conditional-export isolation, `package:material_ui` rule, and file-size / coupling ratchets.
- **Templates:** Every issue follows `.github/ISSUE_TEMPLATE/task.yml`; every PR follows `.github/pull_request_template.md` (enforced automatically by `.github/workflows/pr-doctrine-gate.yml`).

## Hard Architectural Invariants (Enforced by Automated Gates)

Locked by `test/architecture/architecture_and_rules_gate_test.dart` and `scripts/check_pr_doctrine.dart`:

1. **`ARCH-01` Pure Domain:** `lib/domain/**` may import only Dart core libraries and `package:flutter/foundation.dart` — never `data/`, `ui/`, `dart:io`, `package:http`, or `package:material_ui`.
2. **`ARCH-02` One-Way Data:** `lib/data/**` may import only `domain/` and `data/` — never `ui/`.
3. **`ARCH-03` Cross-Platform `dart:io` Isolation:** `dart:io` is permitted **only** inside `*_io.dart` files behind conditional exports (`if (dart.library.io)`). Web, mobile, and desktop builds must remain clean.
4. **`ARCH-04` Flutter 3.50+ Material UI:** Use `package:material_ui/material_ui.dart` everywhere. Zero `package:flutter/material.dart` imports in `lib/` or `test/`.
5. **`ARCH-05` View Isolation:** `lib/ui/core/**` and `lib/ui/features/**/views/**` never import `lib/data/**`. ViewModel direct imports of `data/services/**` are ratcheted and may only shrink.
6. **`MAINT-01` Monotonic File-Size Ratchet:** New files under `lib/` stay `<= 600` lines. Grandfathered baselines in `docs/ARCHITECTURE.md` may only shrink.
7. **`COST-01` & `UX-01` Safe Defaults:** `StudioShellViewModel` defaults must keep `autoDriveMode == 'server_first'`, bounded `maxAutoRunsPerHour`, `workItemCooldownDuration >= 5m`, `autoCloseWorkerSessions == true`, `autoApproveMcpPermissions == true`, and `proactiveA2uiEnabled == true`.
8. **`SEC-01` Zero Secret / Private Leaks:** No hardcoded tokens, private keys, or internal private-repository references anywhere in tracked files.

## Local Validation Gate (Required Before Push / PR)

```bash
flutter analyze --fatal-infos
flutter test
dart run scripts/check_pr_doctrine.dart --scan-repo
```

All three commands must exit `0` locally before pushing. Never silence a gate with `continue-on-error: true` or by raising a ratchet baseline.

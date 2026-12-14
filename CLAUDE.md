# CLAUDE.md

Hard invariants and entry pointers for every human and AI agent working in `aikit-studio-flutter` — the compact Antigravity-style Flutter client uniting **MCP v2** and **Server-Driven A2UI v0.8**.
The reasoning lives in `docs/DOCTRINE.md`; the architecture laws live in `docs/ARCHITECTURE.md`. Do not duplicate rules or measurements into this file.

`AGENTS.md` points here. This file is the single agent entry point for this repository.

## Read First

- **Doctrine (`docs/DOCTRINE.md`):** WHY First (`D-01`), `I × C ÷ E` Scoring (`D-02`), First Principle (`D-03`), Multi-Options & Async-First (`D-04`), SSOT First (`D-05`), Non-Friction First (`D-06`), Server-First & Zero Local Loops (`D-07`), Public Repo Hygiene (`D-08`), Closed-Loop Learning (`D-09`).
- **Architecture (`docs/ARCHITECTURE.md`):** Strict layer boundaries (`domain` → `data` → `ui`), `dart:io` conditional-export isolation, `package:material_ui`, and zero-exception ratchets.
- **Templates:** Issues use `.github/ISSUE_TEMPLATE/task.yml`; PRs use `.github/pull_request_template.md` (enforced by `.github/workflows/pr-doctrine-gate.yml`).

## Hard Architectural Invariants (Enforced by Automated Gates)

Locked by `test/architecture/architecture_and_rules_gate_test.dart` and `scripts/check_pr_doctrine.dart`:

1. **`ARCH-01` Pure Domain:** `lib/domain/**` imports only Dart core and `package:flutter/foundation.dart`.
2. **`ARCH-02` One-Way Data:** `lib/data/**` imports only `domain/`, `data/`, `package:http`, `package:crypto` — never `ui/`.
3. **`ARCH-03` Cross-Platform `dart:io` Isolation:** `dart:io` is allowed **only** inside `*_io.dart` behind conditional exports (`if (dart.library.io)`).
4. **`ARCH-04` Flutter 3.50+ Material UI:** Use `package:material_ui/material_ui.dart` everywhere. Zero `package:flutter/material.dart` imports.
5. **`ARCH-05` Clean MVVM Boundaries (0 exceptions):** Views and `ui/core` never import `data/`; `view_models` never import `data/services/` directly (repositories only).
6. **`MAINT-01` Compact File Cap (0 exceptions):** Every Dart file under `lib/` stays `<= 600` lines.
7. **`UX-01` & `COST-01` Compact Server-Driven Defaults:** Starts compact (`density == 'compact'`), 0 local LLM/ACP loops, 1-click browser OAuth PKCE, server-driven A2UI v0.8 via cached `studio_render_ui`.
8. **`SEC-01` Zero Secret / Private Leaks:** Public repository — zero secrets, tokens, or private-repository references.

## Local Validation Gate (Required Before Push / PR)

```bash
flutter analyze --fatal-infos
flutter test
dart run scripts/check_pr_doctrine.dart --scan-repo
```

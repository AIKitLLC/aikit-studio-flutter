# Architecture & Monotonic Ratchet Laws

This document defines the enforceable structural rules for `aikit-studio-flutter`. Every rule below is locked by `test/architecture/architecture_and_rules_gate_test.dart` and runs automatically in `flutter test` and CI.

## Layer Model

```text
lib/
├── domain/models/            # Pure immutable protocol & domain value models
├── data/
│   ├── services/             # Transport I/O (HTTP, OAuth PKCE, ACP stdio, Fleet)
│   └── repositories/         # Protocol orchestration & state-free domain adapters
└── ui/
    ├── core/                 # Reusable renderers (A2UI v0.8, AGUL agul-app/1, theme)
    └── features/studio/
        ├── view_models/      # MVVM ChangeNotifier state & command orchestration
        └── views/            # Declarative Flutter views (material_ui)
```

## Dependency Matrix (Enforced)

| Layer | Allowed Imports | Forbidden Imports | Gate ID |
| --- | --- | --- | --- |
| `lib/domain/**` | `dart:*` (except `dart:io`), `package:flutter/foundation.dart`, `domain/**` | `data/`, `ui/`, `dart:io`, `package:http`, `package:material_ui` | `ARCH-01` |
| `lib/data/**` | `dart:*` (`dart:io` only in `*_io.dart`), `domain/**`, `data/**`, `package:http`, `package:crypto` | `ui/`, `package:material_ui` | `ARCH-02` |
| Platform I/O (`dart:io`) | Conditional export files ending in `*_io.dart` | Any non-`*_io.dart` file under `lib/` | `ARCH-03` |
| UI Framework | `package:material_ui/material_ui.dart` | Legacy `package:flutter/material.dart` in `lib/` or `test/` | `ARCH-04` |
| `lib/ui/core/**` & `lib/ui/features/**/views/**` | `domain/**`, `ui/**`, `package:material_ui/material_ui.dart`, `package:flutter/*` | Any direct import of `lib/data/**` | `ARCH-05` |
| `lib/ui/features/**/view_models/**` | `domain/**`, `data/repositories/**`, `ui/core/**` | Direct `data/services/**` imports (ratcheted allowlist below) | `ARCH-05` |

## Cross-Platform Conditional Export Pattern (`ARCH-03`)

Every service that uses `dart:io` (local OAuth loopback server, `agy acp --stdio` process spawning, desktop Fleet node) MUST follow the 3-file conditional export triad:

- `<service>.dart` — conditional export (`if (dart.library.io) '<service>_io.dart'`)
- `<service>_io.dart` — Desktop/Mobile implementation (may import `dart:io`)
- `<service>_stub.dart` — Web/Wasm safe fallback (never imports `dart:io`)

## Protocol Contracts

1. **MCP v2 (`/mcp/v2`):** JSON-RPC 2.0 over Streamable HTTP with OAuth 2.0 PKCE + Dynamic Client Registration (`StudioMcpRepository`, `McpHttpService`, `McpOAuthService`).
2. **ACP (`agy acp --stdio`):** Official JSON-RPC 2.0 Agent Client Protocol with multiplexed sessions and default-on non-friction tool permission approval (`LocalAcpRepository`, `AcpStdioService`).
3. **2-Way Studio Fleet Node:** Heartbeat, long-poll claim, execution, and result reporting bounded by `maxConcurrency` (`FleetNodeService`).
4. **A2UI v0.8 & AGUL (`agul-app/1`):** Schema-driven interactive UI blocks extracted and rendered inline inside chat and dedicated panes (`A2uiBlockExtractor`, `A2uiSurfaceRenderer`, `AgulRenderer`).

## Monotonic Ratchet Baselines (`MAINT-01` & `ARCH-05`)

Baselines **may only shrink, never grow**. When a PR decomposes a grandfathered file or removes an allowlisted import, lower the baseline in `test/architecture/architecture_and_rules_gate_test.dart` in the same PR.

| Metric | Rule / Target | Current Ratchet Baseline | Planned Direction |
| --- | --- | --- | --- |
| Default max lines per `lib/**/*.dart` | `<= 600` lines | Enforced for all new & existing files | Keep modular, 1 responsibility per file |
| `lib/ui/core/agul/agul_renderer.dart` | `<= 600` lines | `<= 635` lines | Extract widget sub-builders |
| `lib/ui/features/studio/view_models/studio_shell_view_model.dart` | `<= 600` lines | `<= 2500` lines | Split into focused domain controllers (MCP, ACP, Fleet, Auto-Drive) |
| Direct `data/services/**` imports from `view_models/**` | `0` | `<= 1` (`fleet_node_service.dart`) | Extract `FleetNodeRepository` and drop to `0` |

## Cost & Non-Friction Behavioral Invariants (`COST-01`, `UX-01`)

Verified live against a fresh `StudioShellViewModel` instance on every `flutter test` run:
- `autoDriveMode == 'server_first'` (0 local token burn by default)
- `maxAutoRunsPerHour` in `1..20` (default `6`)
- `workItemCooldownDuration >= Duration(minutes: 5)` (default `15m`)
- `autoCloseWorkerSessions == true`
- `maxConcurrency` in `1..6` (default `3`)
- `autoApproveMcpPermissions == true` and `proactiveA2uiEnabled == true` (Non-Friction First)

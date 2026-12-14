# Architecture & Zero-Exception Ratchet Laws

`aikit-studio-flutter` is a minimal, Antigravity-compact cross-platform Flutter client focused exclusively on **MCP v2** and **Server-Driven A2UI v0.8**. Every rule below is enforced automatically by `test/architecture/architecture_and_rules_gate_test.dart` in `flutter test` and CI.

## Layer Model

```text
lib/
├── main.dart                         # App composition root
├── domain/models/                    # Pure immutable A2UI v0.8, MCP v2 & OAuth models
├── data/
│   ├── services/                     # MCP Streamable HTTP & OAuth 2.1 PKCE (io/stub triad)
│   └── repositories/                 # StudioMcpRepository (MCP v2 + 2-tier SHA-256 UI cache)
└── ui/
    ├── core/
    │   ├── a2ui/                     # Native A2UI v0.8 surface renderer
    │   └── theme/                    # Compact obsidian Antigravity theme
    └── features/studio/
        ├── view_models/              # StudioShellViewModel (MCP v2 -> A2UI v0.8 orchestration)
        └── views/                    # StudioShellView (slim header + A2UI canvas + command bar)
```

## Dependency Matrix (Enforced — 0 Exceptions)

| Layer | Allowed Imports | Forbidden Imports | Gate ID |
| --- | --- | --- | --- |
| `lib/domain/**` | `dart:*` (except `dart:io`), `package:flutter/foundation.dart`, `domain/**` | `data/`, `ui/`, `dart:io`, `package:http`, `package:material_ui` | `ARCH-01` |
| `lib/data/**` | `dart:*` (`dart:io` only in `*_io.dart`), `domain/**`, `data/**`, `package:http`, `package:crypto` | `ui/`, `package:material_ui` | `ARCH-02` |
| Platform I/O (`dart:io`) | Conditional export files ending in `*_io.dart` | Any non-`*_io.dart` file under `lib/` | `ARCH-03` |
| UI Framework | `package:material_ui/material_ui.dart` | Legacy `package:flutter/material.dart` in `lib/` or `test/` | `ARCH-04` |
| `lib/ui/core/**` & `views/**` | `domain/**`, `ui/**`, `package:material_ui/material_ui.dart`, `package:flutter/*` | Any direct import of `lib/data/**` | `ARCH-05` |
| `lib/ui/features/**/view_models/**` | `domain/**`, `data/repositories/**`, `ui/core/**` | Direct `data/services/**` imports (`0` allowed) | `ARCH-05` |

## Server-Driven UI Flow (MCP v2 + A2UI v0.8)

1. **1-Click Auth:** `McpOAuthService` performs OAuth 2.1 PKCE + Dynamic Client Registration via the system browser and silently refreshes tokens on relaunch.
2. **Server-Validated UI Rendering:** `StudioMcpRepository.renderUi()` calls MCP `studio_render_ui` (`protocol: "a2ui/0.8"`), returning typed `application/vnd.aikit.a2ui+jsonl` resources backed by 2-tier caching:
   - **L1 Client RAM Cache:** Bounded 64-entry TTL cache scoped by non-reversible `SHA-256(endpointUrl + bearerToken)` (`0 ms`, `0 HTTP calls`).
   - **L2 Server KV Cache:** Per-caller content-addressed KV cache (`studio://ui/cache/{key}`) replayable via `cacheKey` or `resources/read`.
3. **Interactive Loop:** `A2uiSurfaceRenderer` renders native Flutter widgets and emits `A2uiUserAction` back to `StudioShellViewModel`, which dispatches MCP `studio_execute` / `studio_render_ui` to update the surface dynamically.

## Monotonic Ratchet Baselines (`MAINT-01` & `ARCH-05` — All at 0 Exceptions)

| Metric | Enforced Cap | Current Exceptions |
| --- | --- | --- |
| Max lines per `lib/**/*.dart` (`MAINT-01`) | `<= 600` lines | **0** |
| Direct `data/services/**` imports from `view_models/**` (`ARCH-05`) | `0` | **0** |
| Legacy `package:flutter/material.dart` imports (`ARCH-04`) | `0` | **0** |
| Secrets / private-repo leaks (`SEC-01`) | `0` | **0** |

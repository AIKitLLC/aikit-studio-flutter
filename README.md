# AI Kit Studio Flutter

Native cross-platform Flutter client (macOS, Windows, Linux, iOS, Android, Web) for **AI Kit Studio**, uniting **2-way AI Kit Studio ↔ Local `agy acp` orchestration** with four open protocols:

1. **MCP v2 (`/mcp/v2` Streamable HTTP + OAuth 2.1 PKCE)** — 1-click browser sign-in to discover and invoke all 220+ AI Kit Studio operations (`studio_search`, `studio_execute`), plus automatic injection into local `agy acp` sessions (`session/new` `mcpServers`).
2. **ACP (`stdio` JSON-RPC 2.0)** — policy-compliant **BYO-Subscription** local execution via official signed binaries (such as Google's `agy acp --stdio`, Claude Code, or Codex) without exporting or spoofing OAuth tokens.
3. **Studio Fleet Node (`/api/fleet/*`)** — enrolls this Flutter Desktop app as a **Studio Fleet Computer** (`antigravity-acp` bot with `computer.use`, `code.write`, `code.review`, `a2ui.render`) so AI Kit Studio (Web, Schedules, Coordinator, Telegram) can push tasks down and drive local `agy acp` continuously 2-way.
4. **AGUL (`agul-app/1`) + A2UI (v0.8 JSONL)** — dynamic native Flutter UI engine:
   - **AGUL** deterministically generates native forms (`AgulSchemaForm`) and telemetry dashboards (`headline`, `metric`, `chart`, `benchmark`, `score-meter`, `actions`, `gate`, `cta`, `items`, `tips`).
   - **A2UI** renders agent-driven interactive surfaces (`Card`, `Column`, `Row`, `Text`, `Badge`, `Button`, `TextField`, `CheckBox`, `ProgressBar`, `CodeBlock`, `Slider`, `Divider`, `Icon`) both in the **Drive & Fleet** workspace and **inline inside ACP Chat bubbles** (automatically parsing fenced ```` ```a2ui ```` and ```` ```agul ```` blocks and routing `userAction` clicks straight back to `agy acp`).

## 2-Way Architecture (ADR-016 Compliant)

```text
                ┌─────────────────────────┐
                │     AI Kit Studio       │
                │  (/mcp/v2 + /api/fleet) │
                └───────▲─────────┬───────┘
        MCP v2 + OAuth  │         │ Fleet claim/heartbeat/report
      (Flutter & agy)   │         ▼ (2-way push & continuous drive)
                ┌───────┴─────────┴───────┐
                │   Flutter Desktop Host  │
                │  AGUL + A2UI Native UI  │
                └────────────┬────────────┘
                             │ ACP stdio (JSON-RPC 2.0)
                             ▼
                ┌─────────────────────────┐
                │  agy acp --stdio (local)│
                │  Google AI Pro / Ultra  │
                └─────────────────────────┘
```

```text
lib/
├── domain/models/          # MCP v2, ACP, OAuth 2.1, Fleet, AGUL (agul-app/1), A2UI v0.8
├── data/
│   ├── services/           # McpHttpService, McpOAuthService, AcpStdioService, FleetNodeService
│   └── repositories/       # StudioMcpRepository & LocalAcpRepository (with MCP-in-ACP)
└── ui/
    ├── core/
    │   ├── agul/           # Native Flutter AgulSchemaForm & AgulResultView
    │   ├── a2ui/           # A2uiSurfaceRenderer + inline A2UI/AGUL extractor & dynamic builders
    │   └── theme/          # Studio Material 3 theme
    └── features/studio/    # MVVM ViewModel + 5 live workspaces (Drive, ACP Chat, MCP v2, AGUL, A2UI)
```

## Why ACP + Studio Fleet (Not a Cloud LLM Provider Proxy)?

Per Google's developer policy and AI Kit Studio's ADR-016, third-party apps must not spoof personal OAuth tokens or proxy Google AI Pro/Ultra subscriptions as a cloud HTTP LLM provider in `model-gateway`. Instead, desktop apps are explicitly supported as **ACP clients** launching Google's official signed `agy acp --stdio` binary on-device, connected 2-way to AI Kit Studio via **Studio Fleet** (`/api/fleet/*`).

## Quickstart

```bash
flutter pub get
flutter analyze --fatal-infos
flutter test

# Run on macOS desktop (supports live `agy acp --stdio` + live MCP v2 + live Fleet Node)
flutter run -d macos
```

### Connecting Live Services (5 Workspaces)
- **Chat & A2UI (Tab 0 — Chat-First Dynamic UI Copilot + Parallel Thread Lanes):**
  - **All ACP & Studio MCP v2 permission requests are auto-approved by default** (`Auto-Approve All` + native `session/set_mode: "auto"` + `Attach Studio MCP v2` + `Proactive A2UI` all default ON on full read-write `/mcp/v2`).
  - **Multi-Work-Item Concurrent Execution Pool (3 parallel slots by default, tunable 1–6):** Multiplexes multiple independent `session/new` sessions over one `agy acp --stdio` process with isolated streaming lanes (`Main Copilot`, `WI #1`, `WI #2`, `Fleet · ...`, plus `+ New Thread`), routing chunks and auto-approvals cleanly by `sessionId`.
  - Chat naturally or click **Propose Config**, **Propose OPS**, **Propose UI**, or **Full Audit (Config · OPS · UI)** so `agy acp` audits live Studio state via MCP and proactively emits interactive **A2UI v0.8** & **AGUL** upgrade cards right inside the chat stream.
  - Clicking host-executable A2UI actions (`apply_ui_theme`, `apply_app_config`, `execute_mcp_operation`, `drive_work_item_acp`, `dispatch_fleet_task`) immediately mutates the running Flutter app's theme/density/layout/config/concurrency or runs MCP ops live and feeds the outcome back to `agy acp`.
- **Drive (Tab 1 — 2-Way Fleet Mission Control):** Click **Enable Fleet Node** (auto-signs into MCP v2, auto-discovers numeric Studio Organization IDs via `get_organizations`, and claims up to `maxConcurrency` Fleet tasks concurrently), choose **Parallel Slots (1–6)**, click **Drive Parallel (N/N)** to saturate all slots simultaneously, watch live **AGUL** telemetry, or toggle **Continuous Auto-Drive**.
- **MCP v2 (Tab 2):** Click **Sign in with AI Kit Studio** (1-click browser OAuth 2.1 + PKCE with loopback callback + `0600` local credential cache and silent refresh). Search and execute any of the 220+ Studio operations via auto-generated **AGUL** forms.
- **AGUL UI (Tab 3):** Test deterministic `agul-app/1` specs natively.
- **A2UI (Tab 4):** Interact with live WHY approval & Tier B approval surfaces, or inject raw A2UI v0.8 JSONL streams.

## License

MIT — see [LICENSE](LICENSE).

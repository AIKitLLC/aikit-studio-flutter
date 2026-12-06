# AI Kit Studio Flutter

Native cross-platform Flutter client (macOS, Windows, Linux, iOS, Android, Web) for **AI Kit Studio**, uniting four open protocols into one architecture:

1. **MCP v2 (`/mcp/v2` Streamable HTTP)** — single control & data plane to discover and invoke all 220+ AI Kit Studio operations (`studio_search`, `studio_execute`).
2. **ACP (`stdio` JSON-RPC 2.0)** — policy-compliant **BYO-Subscription** local execution via official signed binaries (such as Google's `agy acp --stdio`, Claude Code, or Codex) without exporting or spoofing OAuth tokens.
3. **AGUL (`agul-app/1` & `x-agul-*`)** — deterministic, schema-driven native Flutter forms and result views (`headline`, `metric`, `chart`, `benchmark`, `score-meter`, `actions`, `gate`, `cta`, `items`, `tips`) generated straight from OpenAPI / MCP `inputSchema`.
4. **A2UI (v0.8 JSONL)** — agent-driven declarative native UI surfaces (`surfaceUpdate`, `dataModelUpdate`, `beginRendering`, `deleteSurface`, `userAction`) for interactive WHY approval cards, Tier B tool approvals, and live agent workflows.

## Architecture

```text
lib/
├── domain/models/          # Pure Dart models: MCP v2, ACP, AGUL (agul-app/1), A2UI v0.8
├── data/
│   ├── services/           # McpHttpService (Streamable HTTP + SSE) & AcpStdioService (dart:io stdio)
│   └── repositories/       # StudioMcpRepository & LocalAcpRepository
└── ui/
    ├── core/
    │   ├── agul/           # Native Flutter AgulSchemaForm & AgulResultView
    │   ├── a2ui/           # Native Flutter A2uiSurfaceRenderer
    │   └── theme/          # Studio Material 3 theme
    └── features/studio/    # MVVM ViewModel + 4 live workspaces (ACP, MCP v2, AGUL, A2UI)
```

## Why ACP for Google AI Pro / Ultra Subscriptions?

Per Google's developer policy, third-party apps must not spoof personal OAuth tokens against internal endpoints. Instead, desktop apps are explicitly supported as **ACP clients** launching Google's official signed `agy acp --stdio` binary on the user's machine (or via BYOK `GEMINI_API_KEY` backed by monthly Google Cloud Credits).

## Quickstart

```bash
flutter pub get
flutter analyze
flutter test

# Run on macOS desktop (supports live `agy acp --stdio` + live MCP v2)
flutter run -d macos
```

### Connecting Live Services
- **Local ACP tab:** Ensure `agy` is installed (e.g., `~/.local/bin/agy`) and authenticated (`agy acp --login`), pick your workspace directory, and click **Start ACP Session**.
- **MCP v2 tab:** Click **Sign in with AI Kit Studio** to authenticate via 1-click browser OAuth 2.1 + PKCE (dynamic client registration + localhost loopback callback + `0600` local credential cache with silent refresh). Toggle between `/mcp/v2` and read-only `/mcp/v2/read`, search any of the 220+ Studio operations, and execute them through auto-generated **AGUL** native forms.
- **AGUL UI tab:** Test deterministic `agul-app/1` specs natively.
- **A2UI tab:** Interact with live WHY approval & Tier B approval surfaces, or inject raw A2UI v0.8 JSONL streams.

## License

MIT — see [LICENSE](LICENSE).

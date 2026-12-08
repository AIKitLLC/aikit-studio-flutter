# Doctrine: Operating System for AI & Human Engineering

This document is the **Single Source of Truth (SSOT)** for how work is proposed, prioritized, built, verified, and learned from in `aikit-studio-flutter`. Every issue, PR, commit, doc, and AI agent session follows these rules.

## Why This File Exists

- **Problem:** When engineering principles live only in chat history, every new session drifts, repeats past bugs (runaway token loops, broken web builds, ad-hoc PRs without context), and cannot be verified mechanically.
- **Goal:** Encode the **WHY**, the **rules**, and the **automated gates** in one versioned place so both humans and AI agents can drive the codebase autonomously with zero regression.
- **Consequence of not having it:** Manual review degrades under speed, architecture erodes, and cost/UX regressions silently sneak back in.

---

## D-01. WHY First

**Why:** Future readers (reviewers, new agents, maintainers two weeks later) can read *what* changed from the git diff, but *why* it changed is lost forever unless captured explicitly.

- Every issue, PR, commit body, and design note starts with **Why** (the user/system problem and the concrete consequence of not fixing it) before describing **What**.
- Closing, superseding, or re-labeling an issue requires a brief reason and proof (PR, commit SHA, or test result).
- Enforced automatically on every PR by `scripts/check_pr_doctrine.dart` (`.github/workflows/pr-doctrine-gate.yml`).

---

## D-02. Scoring: Prioritize With `I × C ÷ E`

**Why:** Subjective "urgency" does not compare across competing tasks. A shared numeric score makes backlog ordering transparent and auditable.

`Score = Impact × Confidence ÷ Effort` (each factor `1–5`, result `0.2–25.0`). Always record all three factors and the product, e.g. `Score: I5 × C4 ÷ E2 = 10.0`.

| Score | Impact | Confidence | Effort |
| --- | --- | --- | --- |
| **1** | Minor polish, single edge case | Hypothesis, no reproduction yet | < 1 hour |
| **3** | Core workflow or component | Repro or clear trace available | ~1 day |
| **5** | Security, data loss, runaway cost, or blocking end-user workflow | Deterministic repro & verified proof | Multi-day / multi-PR |

- **Security always goes first**, regardless of numeric score.

---

## D-03. First Principle

**Why:** Copying habits or surface-level workarounds perpetuates hidden bad assumptions. Reducing a problem to verifiable facts produces simpler, cleaner designs.

Record three short lines in non-trivial issues and PRs:
1. **Ground truth:** Verifiable facts from live code, protocol specs, or runtime telemetry.
2. **Dropped assumption:** The conventional belief that does not hold here, and why.
3. **Consequence:** The design derived directly from (1).

---

## D-04. Multi-Options at First, Pick One, Open to Change, Async-First

**Why:** Move fast without painting the codebase into an irreversible corner.

- List at least 2 concrete options before non-trivial implementation, pick one reversible default, state why, and note how to switch later.
- **Async-First:** When an implementation detail is ambiguous and reversible, pick the safest reversible default, document the choice, and keep shipping. Stop and ask only for irreversible decisions (secrets, production releases, destructive migrations, billing/external actions).

---

## D-05. Single Source of Truth (SSOT) First — `SSOT-VIOLATION` = BLOCK

**Why:** Acting on stale summaries, old comments, or chat memory produces false claims, wasted work, and wrong decisions.

- Always verify live code, live `flutter analyze` / `flutter test` output, live CI runs (`gh run list`), and live protocol schemas before stating status or recommending actions.
- If the live SSOT cannot be reached, **do not state it as fact** — explicitly mark it `[UNVERIFIED SSOT — read only secondary <source>]`.
- Repeating stale secondary information as verified live truth is a hard **`SSOT-VIOLATION` (`BLOCK`)** until re-verified against the live source and corrected.

---

## D-06. Non-Friction First (Root WHY: Zero Friction for End Users)

**Why:** Every manual token copy-paste, redundant modal, or multi-step setup screen causes user drop-off and breaks flow. The client and agents absorb technical complexity so end users perform **at most one clear approval action**.

- Prefer 1-click OAuth / PKCE / browser approval flows over manual token entry.
- Keep `autoApproveMcpPermissions` and `proactiveA2uiEnabled` ON by default so chat and inline A2UI/AGUL workflows execute smoothly without repetitive modal interruptions.
- Lock non-friction defaults in automated tests (`UX-01`).

---

## D-07. Server-First & Bounded Usage

**Why:** Unbounded client-side polling or recursive local LLM loops burn user subscription quotas silently.

- Reuse AI Kit Studio's native server workflows by default (`autoDriveMode == 'server_first'`, 0 local tokens).
- Enforce hard circuit-breakers whenever local ACP execution is explicitly enabled: bounded `maxAutoRunsPerHour`, per-item cooldown (`workItemCooldownDuration >= 5m`), bounded concurrency (`1..6`), and `autoCloseWorkerSessions == true`.
- Lock these invariants in automated tests (`COST-01`).

---

## D-08. Public Repo Hygiene (Show Proof, Hide Secrets)

**Why:** `aikit-studio-flutter` is a **public** repository. Leaking credentials, private infrastructure details, or fake sample payloads undermines user trust and security.

- **Zero secrets** in code, tests, docs, or logs (never print bearer tokens, client secrets, or OAuth codes).
- **Zero private-repository references** (URLs, internal issue numbers, or internal infrastructure paths).
- **Zero fake/stub sample data** returned as live production results.
- Enforced automatically by `SEC-01` in `test/architecture/architecture_and_rules_gate_test.dart` and `scripts/check_pr_doctrine.dart --scan-repo`.

---

## D-09. Closed-Loop Learning (`Instruction Delta`)

**Why:** Lessons that remain in chat or merged PR threads repeat in future sessions.

- Every PR includes an `## Instruction Delta` section declaring what rule, gate, or doc changed as a result of the work (or `none`).
- Only verified, merged behavior becomes a permanent rule or ratchet update.

---

## Automated Gate Map

| Gate | Rule(s) Enforced | Local Command | CI Workflow |
| --- | --- | --- | --- |
| Static Analysis | Zero warnings/infos, type safety | `flutter analyze --fatal-infos` | `.github/workflows/ci.yml` |
| Architecture, Security & Cost Ratchet | `ARCH-01`..`05`, `MAINT-01`, `SEC-01`, `COST-01`, `UX-01` | `flutter test` | `.github/workflows/ci.yml` |
| Repo Hygiene & Governance Check | `D-08` secrets/leaks + governance files | `dart run scripts/check_pr_doctrine.dart --scan-repo` | `.github/workflows/ci.yml` |
| PR Doctrine Gate | `D-01`, `D-03`, `D-04`, `D-09` PR body completeness | `dart run scripts/check_pr_doctrine.dart --pr-body-file <file>` | `.github/workflows/pr-doctrine-gate.yml` |

# iOS 15 Backport — Master Goal & Project State

Project: native OpenCode iOS app (`anomalyco/opencode-mobile@dev` at `4ff42cd`)
back-ported to iOS 15.0+, built via GitHub Actions macOS runners, deployed to a
physical Dopamine/TrollStore iPhone from an Arch Linux host over OpenSSH.

This document supersedes the previous session's preliminary master-goal draft
and reflects the source audits of 2026-12-15 (see
IOS15_COMPATIBILITY_AUDIT.md, TCA_COMPATIBILITY_REPORT.md).

## Strategy: two stages, one codebase

**Stage 1 — iOS 16.1 floor.** The codebase is full of SwiftStdlib 5.7 types
(`Duration`, `Clock`, `Regex`: 284 + 226 references) that require the iOS 16
runtime and cannot be back-deployed. At an iOS 16 floor those compile natively;
TCA 1.26.2's declared floor is exactly iOS 16, so zero dependency changes; the
remaining blockers are the iOS 17/26 UI surfaces (observation, glass,
NavigationStack, detents, renderers). Audit 2026-12-16 raised the floor to
16.1 for ActivityKit (see IOS15_AUDIT_2026-12-16.md) and applied the
17/18-surface shims (`@Entry`, scrollBounceBehavior, contentMargins, zoom
transitions, Animation.smooth, two-parameter onGeometryChange); the
one-parameter onGeometryChange form is back-deployed to iOS 16 and stays
native. Stage 1 has still never compiled — no CI runner acquired through
2026-12-15 — so the first real build remains the gating milestone.

**Stage 2 — iOS 15.0.** Adds the compat shims that Stage 1 doesn't need:
Duration/Clock replacement (`Core/Compat/CompatClock.swift`), the
Synchronization replacement (`CompatConcurrency.swift`), the TCA platform
fork, and the `WithPerceptionTracking` view pass.

Honest cost statement (from the audit's counts): the iOS 15 delta over the iOS
16 floor is dominated by the timing-layer rename (~800 mechanical touch
points), the observation pass (~91 view files, manual), 20 custom `Layout`
structs and 4 `TextRenderer` implementations (manual per-file rewrites, no
backport exists for those protocols).

## Progress table

| Task | Status | Evidence | Next action |
|---|---|---|---|
| Source checkout & inventory | done | local clone @4ff42cd; scans in audit doc | keep pinned to upstream dev |
| Full iOS feature-parity audit | done (source-level) | docs/FEATURE_PARITY.md | runtime-verify after Stage 1 build |
| Deployment-target audit | done | Keel Platform.swift:18-20 single-source `platform` | apply Project patch |
| TCA audit | done | docs/TCA_COMPATIBILITY_REPORT.md | fork TCA for Stage 2 |
| Compat layer (concurrency) | tested (Linux Swift 6.4.3) | Core/Compat/CompatConcurrency.swift; 8-thread stress + atomic ops pass | Apple-path build in CI |
| Compat layer (clock) | tested (Linux Swift 6.4.3, core surface) | Core/Compat/CompatClock.swift; arithmetic+sleep tests pass | close member surface at first compile |
| Compat layer (glass/nav/detents) | implementation prepared | CompatGlass/CompatNavigation/CompatPresentation | compile + snapshot tests |
| Rewrite script | implementation prepared | ios/scripts/ios15-compat-rewrite.py | run stages in order on the fork |
| Project.swift patch | implementation prepared | docs/IOS15_PROJECT_PATCH.md | apply on macOS, regenerate |
| CI workflow | implemented (audit 2026-12-16) | macos-26 + Xcode 26 hard-fail; generic destinations; booted-sim SIM_UDID/SIM_DD for test-tier; all 9 prior runs died at runner acquisition, none compiled | first real run after this push; triage diagnostics |
| Extension Mutex wiring | implemented (source-proven) | CompatConcurrency in Share/Notifications/Widgets sharedSources + Atomics packages | first compile |
| 17/18-surface shims (@Entry etc.) | implemented (source-proven) | CompatModifiers additions + ios15-entry-rewrite.py (45 sites); correct-check green (940 files) vs green dev baseline | first compile |
| Arch deploy scripts | implementation prepared | scripts/ios15-deploy/; device profiled (iPhone 7 Plus, iOS 15.8.3, root@192.168.1.2, legacy ssh-rsa) | publickey auth pending one-time device-side authorization |
| Device tests | blocked | Stage-1 IPA (16.1 floor) cannot install on iOS 15.8; needs Stage 2 | Stage 2 floor + clock stage |
| First successful build | not yet | zero compiler diagnostics exist — no runner ever acquired | Stage 1 build on macOS 26 runner |
| Runtime verification | not yet | — | Layer 2/3 of test matrix |

## Continuation ledger (2026-12-16, OpenCode agent)

Authoritative current state: `TASKS.md` (repo root) — state table, Stage 1–4
checklists, CI run ledger, device record. Method transfer from the proven
OpenBot iOS 15 port: `docs/OPENBOT_PORTING_LEARNINGS.md`. DeepAI-era
execution order in `docs/IOS15_HANDOFF.md` is historical.

Stage-1 floor is **16.1** (ActivityKit). Simulator compile error count per
CI round has collapsed 21 → 10 → 1 → 3 → 1; first green simulator build,
device build, IPA, and unit tests are still outstanding (see TASKS.md
ledger). Nothing has run on the iPhone yet.

## Non-goals preserved from upstream policy

- We knowingly override upstream's "no pre-iOS-26 fallbacks" instruction
  (`ios/AGENTS.md`); that is policy, not a technical constraint.
- Upstream iOS builds via Xcode Cloud remain untouched; our CI is additive
  (`.github/workflows/ios15-ci.yml`).

# iOS 15 Backport — Master Goal & Project State

Project: native OpenCode iOS app (`anomalyco/opencode-mobile@dev` at `4ff42cd`)
back-ported to iOS 15.0+, built via GitHub Actions macOS runners, deployed to a
physical Dopamine/TrollStore iPhone from an Arch Linux host over OpenSSH.

This document supersedes the previous session's preliminary master-goal draft
and reflects the source audits of 2026-12-15 (see
IOS15_COMPATIBILITY_AUDIT.md, TCA_COMPATIBILITY_REPORT.md).

## Strategy: two stages, one codebase

**Stage 1 — iOS 16.0 floor.** The codebase is full of SwiftStdlib 5.7 types
(`Duration`, `Clock`, `Regex`: 284 + 226 references) that require the iOS 16
runtime and cannot be back-deployed. At an iOS 16 floor those compile natively;
TCA 1.26.2's declared floor is exactly iOS 16, so zero dependency changes; the
remaining blockers are the iOS 17/26 UI surfaces (observation, glass,
NavigationStack, detents, renderers).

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
| CI workflow | implementation prepared | .github/workflows/ios15-ci.yml | run on fork, fix runner/Xcode mismatch |
| Arch deploy scripts | implementation prepared | scripts/ios15-deploy/ | device discovery (SSH user/port, TrollStore CLI path, install root) |
| Device tests | blocked | no device access from this session | needs the iPhone reachable from Arch runner |
| First successful build | not yet | — | Stage 1 build on macOS runner |
| Runtime verification | not yet | — | Layer 2/3 of test matrix |

## Non-goals preserved from upstream policy

- We knowingly override upstream's "no pre-iOS-26 fallbacks" instruction
  (`ios/AGENTS.md`); that is policy, not a technical constraint.
- Upstream iOS builds via Xcode Cloud remain untouched; our CI is additive
  (`.github/workflows/ios15-ci.yml`).

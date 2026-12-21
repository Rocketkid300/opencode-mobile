# Handoff — iOS 15 Backport (for the coding agent with filesystem/terminal access)

> **Status 2026-12-21 (OpenCode continuation):** B9 interim
> `compatContinuousClock` key landed (prod + tests migrated). B5 clock rewrite
> done (22 files). CI run is in progress for Stage 1 G0. Floor remains **16.1**
> (ActivityKit) until the B10 flip to 15.0. Next: watch the Stage 1 G0 CI run
> and triage diagnostics; then Stage 2 (15.0 floor + remaining clock/Live
> Activity/NavigationStack gating per audit).
>
> **Status 2026-12-16 (OpenCode continuation):** the DeepAI session's work
> below is done through the glass/perception/manual-gating stages and pushed
> to the fork. A full audit (`docs/IOS15_AUDIT_2026-12-16.md`) found that no
> CI run ever acquired a runner (zero compiles to date), that the old CI
> could not have worked (Xcode 16 images, missing SIM env, dead simulator
> destination), that the three extensions were missing the Mutex shim, and
> that `@Entry` (45 sites), scrollBounceBehavior, contentMargins, zoom
> transitions, `Animation.smooth` and the two-parameter `onGeometryChange`
> were unshimmed. All fixed source-side; `correct-check.py` is green again.
> The floor is now 16.1 (ActivityKit). **Next action: watch the first real
> CI build on macos-26 and triage its diagnostics; Stage 2 (15.0 floor +
> clock rewrite + NavigationStack/Live-Activity gating) follows the
> Stage-1 compile baseline.** The execution order below is historical.

Branch: `ios15-backport` (local, on top of upstream `dev` @ `4ff42cd`).
This session had no macOS/Xcode and no push credentials; everything below is
source-verified and prepared, nothing here has compiled yet.

## What exists on this branch (apply-ready)

| Path | What it is |
|---|---|
| `ios/OpenCode/Core/Compat/CompatConcurrency.swift` | `Mutex`/`Atomic` shims — typechecked AND runtime-tested on Linux (concurrency stress, atomic ops) |
| `ios/OpenCode/Core/Compat/CompatClock.swift` | Duration/Clock shims — typechecked AND runtime-tested on Linux (arithmetic, sleep); remaining member surface closes at first compile |
| `ios/OpenCode/Core/Compat/CompatGlass.swift` | Liquid Glass → Material fallback + iOS 26 forwarding |
| `ios/OpenCode/Core/Compat/CompatNavigation.swift` | NavigationStack/.navigationDestination shims |
| `ios/OpenCode/Core/Compat/CompatPresentation.swift` | presentationDetents/dragIndicator/background shims |
| `ios/scripts/ios15-compat-rewrite.py` | mechanical source rewriter (stages; `--dry-run` first) |
| `docs/IOS15_PROJECT_PATCH.md` | Project.swift patch (Stage 1 = Hunk 1 only) |
| `.github/workflows/ios15-ci.yml` | build + test + IPA packaging on macos-15 |
| `docs/IOS15_{MASTER_GOAL,COMPATIBILITY_AUDIT,FEATURE_PARITY,TCA_COMPATIBILITY_REPORT,TEST_MATRIX}.md` | audits and matrices |
| `scripts/ios15-deploy/` | Arch → iPhone deployment templates |

## Exact execution order

1. **Stage 1 (iOS 16 floor) first — it isolates upstream drift from backport bugs.**
   - Apply Hunk 1 of `docs/IOS15_PROJECT_PATCH.md` (`platform = Platform.iOS("16.0")`).
   - On macOS/runner: `cd ios && scripts/ensure-project.sh`, then the workflow's
     simulator build. Expect compile errors **only** from iOS 17/26 surfaces:
     Observation (20 files), glass (25), NavigationStack (18), detents (10),
     renderers (Layout/TextRenderer), ShareLink/PhotosPicker, symbolEffect etc.
   - Run `python3 scripts/ios15-compat-rewrite.py --stage glass navigation detents --dry-run`
     (from `ios/`), review, then run for real. `concurrency` is NOT needed at
     the iOS 16 floor except `Mutex`/`Atomic` (iOS 18): run
     `--stage concurrency` too (the shim is required at any floor below 18).
2. **Stage 2 (iOS 15).**
   - Add swift-atomics 1.2.0 to Project.swift (see patch doc), switch platform
     to 15.0, pin the TCA fork (`1.26.2-opencode-ios15`) with floor `.iOS(.v15)`.
   - `--stage observation clock` (dry-run, review, apply). Fix the flagged
     manual follow-ups: `@Perceptible` macro on `Observable` conformances,
     `WithPerceptionTracking` wrappers in view bodies, re-register TCA's
     `continuousClock` dependency against the compat clock at bootstrap.
   - Manually port the 20 `Layout` structs and 4 `TextRenderer`s (no backport).
3. **CI**: run `.github/workflows/ios15-ci.yml`; the Xcode version pin
   (`Xcode_26.0.app`) is a guess at the runner image — adjust to what the
   image actually ships.
4. **Device**: follow `scripts/ios15-deploy/README.md` discovery checklist
   before first `deploy-ipa.sh install`. Nothing in those scripts assumes
   device paths yet, by design.

## Known gaps (do not assume these work)

- `CompatClock.swift`'s member surface is the core only (tested parts: arithmetic, ordering, sleep); the first compile will
  list remaining `Duration` members the app uses — extend `CompatDuration`
  there (the rewrite script's census enumerates sites).
- `CompatConcurrency.swift`: `Atomic` needs swift-atomics in Project.swift
  (documented); `Mutex` dynamicMember path is untested.
- `WithPerceptionTracking` placement cannot be automated safely (lazy
  closures — TCA's own docs warn `ForEach` bodies need separate wrapping).
- TrollStore CLI interface on the Dopamine device is unverified.
- No build, no test, and no device run has happened — do not mark anything
  "compiled"/"tested" until CI or a Mac proves it.

## Upstream-sync policy

Keep `ios15-backport` rebased on upstream `dev` regularly; the rewrite script
runs idempotently after each rebase, and `--dry-run` diffs against upstream
show exactly what the backport touches.

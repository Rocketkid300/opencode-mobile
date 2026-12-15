# TCA Compatibility Report — iOS 15 Backport

Status: findings verified against source. Build verification pending (no
macOS/Xcode access in this environment).

## 1. Current pin and its platform floor

- App pin: `ios/Project.swift` — `ComposableArchitecture` `.exact("1.26.2")`
  with trait `ComposableArchitecture2Deprecations`.
- TCA 1.26.2 `Package.swift` (tag `1.26.2`, checked directly):
  `platforms: [.iOS(.v16), .macOS(.v13), .tvOS(.v16), .watchOS(.v9)]`
  → **declared floor iOS 16**.
- TCA 1.20.2 / 1.23.3 declare `platforms: [.iOS(.v13), …]`
  (verified in the local 1.23.3 checkout `/tmp/tca-1.23.3/Package.swift:8-10`).

## 2. The decisive finding: observation machinery, not the platform floor

TCA 1.26.2's observation layer still contains the Perception fallback:

- `ObservationStateRegistrar.swift` (1.26.2) constructs
  `PerceptionRegistrar()` and keeps the `#if canImport(Observation)`
  `@available(iOS 17, …)` fast path.
- `Package.swift` (1.26.2) still depends on
  `swift-perception "1.3.4"..<"3.0.0"` and links the `Perception` product.

Implication: `@ObservableState`, `@Bindable`-on-Store and TCA's
state-observation run **below iOS 17** through the Perception backport. The
only thing that blocks iOS 15 is the *declared* platform floor (`.iOS(.v16)`),
not missing machinery.

Verified references:
- https://github.com/pointfreeco/swift-composable-architecture/blob/1.26.2/Sources/ComposableArchitecture/Observation/ObservationStateRegistrar.swift
- https://github.com/pointfreeco/swift-composable-architecture/blob/1.26.2/Package.swift

## 3. What the app actually uses (from full-source scans of `ios/`)

| TCA API | Usage | Below-iOS-17 behavior |
|---|---|---|
| `@ObservableState` | 5+ features (BrowserFeature, TuningFeature, VoiceFeature, VoiceRoutePreferences, VoiceScreenRequestFeature, …) | generated accessors go through `PerceptionRegistrar` — works on iOS 15 |
| `@Bindable var store` | ~15 views (SessionMediaView:13, TranscriptImageViewer:792, ImageDrawingEditor:160, VoiceSettingsView:751, …) | on iOS<17 TCA documents `@Perception.Bindable` (its own `ObservationBackport.md`) |
| Store access in views | pervasive | views must observe inside `WithPerceptionTracking` on iOS<17 — **largest TCA-related work item** |
| `@Dependency(\.continuousClock)` | SessionFeature and ~10 more | `continuousClock` dependency requires `Clock<Duration>` = iOS 16; on iOS 15 the TCA dependency must be re-registered against the compat clock |
| `AnyClock<Duration>` | SessionFeature:913/944, SessionFeature+Refresh:47/161 | `AnyClock` comes from swift-clocks 1.1.1 (already resolved via TCA); generic over `DurationProtocol`, so it adapts to the compat duration |

## 4. Options assessed

| Option | Verdict |
|---|---|
| Downgrade to TCA 1.20.2 (floor iOS 13) | **Rejected.** 1.20.2 predates `@ObservableState` (introduced 1.7); adopting it means rewriting every feature to pre-1.7 `@ObservableState`-era APIs — a far bigger migration than option 2, and 1.20.2's Perception path is the same runtime machinery anyway. |
| Fork TCA 1.26.2, lower platform floor to `.iOS(.v15)` | **Recommended.** One-line `Package.swift` change in our fork; all app-side TCA call sites compile unchanged; runtime path below iOS 17 is the Perception fallback already shipped in 1.26.2. Risk: perception fast paths regress in future TCA minors — pin the fork exact. |
| Keep 1.26.2, drop only to iOS 16 | **Recommended as Stage 1.** Zero TCA changes; the platform floor matches our Stage-1 target exactly. |

## 5. Remaining runtime risks (all below-iOS-17 paths)

1. **View tracking**: every view body reading `store.state` must be wrapped in
   `WithPerceptionTracking` or observation silently stops updating on iOS 15–16.
   The upstream views were written for iOS 26/17 Observation and do not do
   this. ~91 files touch store-observing views; the rewrite script flags them,
   but this is a manual, per-view pass (TCA emits a runtime warning when a
   Perceptible access is untracked, which the smoke tier can turn into a test
   assertion).
2. **`@Dependency(\.continuousClock)`**: TCA's default `continuousClock`
   dependency is `ContinuousClock()` (iOS 16). On iOS 15 the app must
   re-register it with a compat clock at bootstrap, or every
   `Effect.run`-side `clock.sleep(for:)` call fails at runtime.
3. **swift-clocks `AnyClock<Duration>`**: constraint is `DurationProtocol &
   Hashable`; our `CompatDuration` satisfies `CompatDurationProtocol`. The
   fork of swift-clocks must generalize its constraint (or the app pin a
   compatible revision).
4. **Unverified on hardware**: everything above is source-verified. The proof
   point is the first iOS 15.5 simulator/device run — until then, mark
   TCA-related claims "verified by source, not by build".

## 6. Recommendation

- Stage 1 (iOS 16.0 floor): keep upstream TCA 1.26.2 unchanged. Zero TCA
  migration. All stdlib `Duration`/`Clock`/`Layout` APIs compile natively.
- Stage 2 (iOS 15.0): TCA fork (`1.26.2-opencode-ios15`, platform floor
  `.iOS(.v15)`) + `WithPerceptionTracking` view pass + compat-clock dependency
  registration. Full plan and per-file inventory in
  `docs/IOS15_COMPATIBILITY_AUDIT.md`.

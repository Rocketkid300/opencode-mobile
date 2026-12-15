# iOS 15 Compatibility Audit — opencode-mobile@dev (4ff42cd)

Status: findings verified by full-source scan of `ios/` (OpenCode,
OpenCodeShare, OpenCodeNotifications, OpenCodeWidgets; all .swift files) plus
direct verification of dependency manifests. Counts are files/references from
the scan. Compile status: **not verified** (no Xcode in this environment).

Severity: A = compile blocker on iOS 15, B = runtime incompatibility,
C = degraded feature.

## A. Compile blockers

| API / surface | Min iOS | Files/refs | Replacement | Work |
|---|---|---|---|---|
| `import Synchronization` (`Mutex`, `Atomic`) | 18 | 104 files / 104 imports; Mutex 50/63, Atomic ~10 | module-local shim `Core/Compat/CompatConcurrency.swift` (Mutex via `os_unfair_lock`; Atomic via swift-atomics 1.2.0); script strips the import | Shim written; script stage `concurrency` |
| `Duration` | 16 (SwiftStdlib 5.7) | 80 / 284 | `CompatDuration` shim `Core/Compat/CompatClock.swift` + rename script | Shim core written; script stage `clock`; remaining member surface closes at first compile |
| `ContinuousClock` / `any Clock<Duration>` / `AnyClock<Duration>` | 16 | 49 / 226 | `CompatContinuousClock`, `CompatClock`, `AnyClock<CompatDuration>` (swift-clocks already resolved) | Same |
| `Task.sleep(until:clock:)` | 16 | 3 / 4 (plus `.sleep(for:`/`.sleep(until:` in 123 / 243) | `CompatTask.sleep` | Same |
| `@Observable` / `Observable` / `ObservationRegistrar` / `withObservationTracking` (`import Observation`) | 17 | 20 imports; 3 registrar sites; 13 `Observable` conformances | swift-perception (already resolved 2.0.12): `@Perceptible`, `PerceptionRegistrar`, `withPerceptionTracking` | Script stage `observation`; conformances need the macro added per site |
| `Layout` protocol | 16 | 20 structs / 24 | **No backport exists.** Each custom layout must be re-expressed with frames/`GeometryReader`/flow logic | Per-file manual rewrite; inventory below |
| `ViewThatFits` | 16 | 10 / 17 | wrap measurement manually (`sizeThatFits` via background geometry trick) | Shim-able; provide helper |
| `AnyLayout` | 16 | 2 / 4 | two-branch `@ViewBuilder` (mechanical) | Manual, trivial |
| `Grid`/`GridRow` | 16 | 1 / 3 (MarkdownBands.swift:185-198) | `HStack`/`VStack` composition | Manual, trivial |
| `TextRenderer` / `.textRenderer(_:)` | 16 | 5 / 7 (VoiceCaptions:100, ArrivingText:483, SessionLinkChips:124, TitleBreathing:491) | **No backport.** Rewrite each renderer on Core Text over `Canvas` | Per-file manual rewrite (4 renderers) |
| `ShareLink` | 16 | 6 / 7 | `UIApplication.shared` present `UIActivityViewController` wrapper | Shim-able |
| `PhotosPicker` / `PhotosPickerItem` / `Transferable` / `loadTransferable` / `import CoreTransferable` | 16 | 1 + 4 / 6 | `PHPickerViewController` (iOS 14+) + `NSItemProvider` loading | Shim-able; touches composer attachment flow |
| `NavigationStack` | 16 | 18 / 21 | `CompatNavigationStack` (NavigationView.stack + isActive bridge) | Shim written |
| `.navigationDestination` | 16 | 8 / 8 | same shim | Shim written |
| `.presentationDetents` | 16 | 10 / 11 | `CompatPresentation` bridge over `UISheetPresentationController.detents` (iOS 15 has detents in UIKit) | Shim written |
| `.presentationDragIndicator` | 16 | 3 | grabber via same bridge | Shim written |
| `.presentationBackground` | 16.4 | 2 | degrade (ignore) on iOS 15 | Shim written |
| `.scrollIndicators`, `.scrollContentBackground`, `.scrollDismissesKeyboard`, … | 16–17 | 13/15, 5/6, 3/3 | UIKit-side equivalents on the hosting scroll views; several are cosmetic | Per-site; mostly C-severity |
| `.toolbarBackground` | 16 | 1 / 2 | UINavigationBarAppearance | Manual, trivial |
| `.symbolEffect`, `.contentTransition` | 17 | 15/16, 21/26 | degrade to no-op (动画已经 degraded) | Shim-able as no-ops |
| `.keyframeAnimator` | 17 | 3 / 3 | manual timeline via `TimelineView`/display link | Manual (3 sites, ShareView:417 is the load-bearing one) |
| `.sensoryFeedback` | 17 | 2 / 4 (ShareView:486-487) | route through existing `HapticsClient` (app already has one) | Manual, trivial |
| `.onKeyPress` | 17 | 1 (DrawerSearchPill:212) | delete on iOS 15 (hardware-key only) | Manual, trivial |
| `.fontWeight` on non-Text / `.fontDesign` | 16/16.1 | 4/9, 1 | `Font.system(size:weight:design:)` rewrites | Manual, mechanical |
| `WKWebView.isInspectable` | 16 | 2 (BrowserWebViews:160, MermaidRenderer:282) | `#available` gate (debug-only feature) | Manual, trivial |
| Regex literals / `Regex` type | 16 (SwiftStdlib 5.7) | 0 confirmed sites (heuristic scan) | none needed if scan holds; re-verify at first compile | — |
| `glassEffect` / `glassProminent` / `buttonStyle(.glass)` / `GlassEffectContainer` / `UIGlassEffect` / `UIScrollEdgeElementContainerInteraction` | 26 | 25 / 68 | `Core/Compat/CompatGlass.swift` (Material fallback; UIKit blur effect) | Shim written |

## B. Runtime incompatibilities (compiles on 16, fails on 15)

| Surface | Min iOS | Notes |
|---|---|---|
| TCA `@ObservableState` observation path | 17 fast path | falls back to PerceptionRegistrar (verified, see TCA report §2) |
| TCA `continuousClock` dependency | 16 | re-register against compat clock at bootstrap |
| View bodies without `WithPerceptionTracking` | — | silent observation breakage on iOS 15–16; ~91 view files |
| `Atomic` orderings on lock paths | 18 | shimmed; AnimationTimeScale's "lock-free" contract degrades (see shim header) |

## C. Feature degradations accepted on iOS 15

- Liquid Glass → Materials (system-wide; documented in CompatGlass).
- iOS 26 scroll-edge glass interactions → native pre-26 edges.
- Custom `TextRenderer` effects (4 renderers) → plain text until rewritten.
- `.presentationBackground` custom styles → system material.
- Hardware-key `onKeyPress` → none.
- `UIContentUnavailable`-style empty states: none found (scan).

## Verification of counts

Counts above come from a regex scan over all four Swift targets at commit
`4ff42cd` (fix(release): scope release notes to each app (#203)). Re-run with:

```sh
cd ios && grep -rn "NavigationStack" OpenCode --include='*.swift' | wc -l   # 21 refs / 18 files
python3 scripts/ios15-compat-rewrite.py --stage clock --dry-run            # full census
```

## Highest-cost items (ordering for implementation)

1. Duration/Clock rewrite (~800 touch points, mechanical via script).
2. `WithPerceptionTracking` view pass (~91 files, manual).
3. 20 custom `Layout` structs (manual, per-file).
4. 4 `TextRenderer` implementations (manual, per-file).
5. Everything else is shim/gated and small.

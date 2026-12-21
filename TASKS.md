# TASKS — OpenCode iOS 15 Backport (authoritative continuation ledger)

Updated: 2026-12-21 (OpenCode agent continuation). Read this first; it
supersedes older status claims in `docs/IOS15_HANDOFF.md` (kept as history).
Deep history: `docs/IOS15_AUDIT_2026-12-16.md`. Method: `docs/OPENBOT_PORTING_LEARNINGS.md`.

## State comparison (live, 2026-12-21)

| Area | Current actual state | Evidence | Next action |
|---|---|---|---|
| Branch/HEAD | `ios15-backport` @ `8b49a9e`, pushed to fork (recent: a2f4478, c4a0582, 90a50aa, 8b49a9e) | `git log` | — |
| DeepAI export | Done | `~/deepai-chat-exporter/exports/deepai-code-scratch-2026-12-15-continuation-master-p/…20261216T012237Z.md` | — |
| Project generation (Keel) | **Green** since `6b0b6e9` (historical) | CI runs 49698504929+ | keep green |
| Simulator build (16.1) | **Unknown (no new completed result in this update)** — latest CI run 50771626010 is `in_progress` for `90a50aa`; `8b49a9e` pushed after that run started | CI run 50771626010 (in_progress) | wait for run result / rerun on HEAD if needed |
| Generic device build + IPA | Not reached by this update (depends on CI) | workflow `needs:` / no new artifact evidence | after green compile leg |
| Unit tests | No new run recorded in this update | no new run evidence | retry when CI reaches tests |
| Deployment target | **16.1** (`ios/Project.swift` `platform`) | Project.swift:17 | Stage 2 → 15.0 |
| iOS 15.0 readiness | B0/B1/B2/B5/B7/B9 interim/B9c progress landed (see below); floor flip still blocked on remaining B3/C3 + B10 + CI green | commits + code audit notes | continue Stage-2 blockers |
| correct-check | **Green** (942 Swift files passed) | local `correct-check` run (user-reported) | keep green |
| Physical device | Profiled only: iPhone 7 Plus, iOS 15.8.3, `root@192.168.1.2`, legacy ssh-rsa (`8f72bf5`) | `scripts/ios15-deploy/` | SSH key auth (user, device-side), then Stage-2 IPA only |

## Stage 1 — iOS 16.1 compile baseline

- [x] Export DeepAI chat; audit branch vs `a959482`
- [x] Rewrite CI to a runner that can work (macos-26-intel compile + macos-26 tests; Xcode 26 hard-fail; Metal Toolchain download; booted-sim `SIM_UDID/SIM_DD`)
- [x] Keel `packages:` before `entitlements:` (all extensions)
- [x] correct-check green (942 files; `dev` baseline also green — all violations were backport-introduced and fixed)
- [ ] Simulator (Debug, generic) build green — **no new completed CI result recorded** (latest run 50771626010 in_progress for 90a50aa; 8b49a9e pushed after)
- [ ] Generic iOS device build (Release, `APP_STORE=1`) green
- [ ] IPA packaging + `verify-artifact` (checksum, bundle, appex count)
- [ ] Unit tests (smoke tier) green on arm64 simulator
- [ ] Record: run IDs, Xcode version, exact remaining diagnostics

## Stage 2 — iOS 15.0 migration (small compile-verified batches)

Inventory first (subagent/read-only audits running 2026-12-16; fold results in):
- [~] **Duration/Clock**: 273 refs/80 files + 191 clock refs/44 files; `CompatDuration` usage 0. B0 shim gaps audited as satisfied at HEAD (components property, BinaryInteger factories, Instant +=, _seconds backing, protocol defaults, CompatTask.sleep present). B1 rewrite-script gaps fixed in `a2f4478` (comma-safe `until:`, `Swift.Duration` guard, `Task.sleep(for:)` rule present, UITests in targets). B5 clock rewrite landed in `c4a0582` (22 files / ~28 sites); `PlaygroundSessionHost` kept on B9 key (see B9). Remaining: full TCA clock decision/cleanup beyond interim, stale `Package.resolved` vs fork pins, and any remaining unscripted sites.
- [~] **NavigationStack**: 19 hits/17 files. B2 shim fix landed in `c4a0582` (depth-safe chain verified; `.id(path[level])` mid-path replacement fix). Remaining: full Stage-2 nav wiring/batch work per graph (N2-N7) and Share membership/wiring as needed.
- [~] **Layout**: 20 files/25 conformances (iOS 16 protocol) — manual per-file rewrites, no backport. B7 progress in `c4a0582` (partial): see B7 note; HIGH-risk layouts still remain.
- [~] **TextRenderer**: 4 files (`TitleBreathing`, `ArrivingText`, `SessionLinkChips`, `VoiceCaptions`) — degraded for 15.0 compatibility in `c4a0582` (B7). Review quality/behavior at floor flip.
- [~] **ViewThatFits**: 10 files/12 hits — 11/12 gated for 15.0 in `c4a0582`; `ImageLinkThumbnail` + `PictureBand` + `HomeView` VTF fixed. Remaining HIGH/risky at floor flip: `ComposerLayout`/`ComposerFoldLayout`/`CaptionWordFlow`/`ResonanceBalancedLines` etc.
- [ ] **Presentation/system**: presentationDetents shim exists; Live Activities gate/exclude for 15.0 (`OpenCode/System/LiveActivity/*`, `OpenCodeWidgets/*`); ScrawlKit excluded at 15.0 (already out under `APP_STORE`); SpeechAnalyzer → unavailable below 26 (SFSpeechRecognizer port = later batch).
- [ ] **Deployment sweep**: Project.swift platform 15.0 in ONE commit; every target + local packages (`RuneKit` 15 ✓, `ScrawlKit` 16 → exclude/fix) + extension Info.plists; verify IPA `MinimumOSVersion` = 15.0.
- [x] Shims landed Stage-1-side: Mutex/Atomic, Perception/`@Entry` rewrite, glass, scrollBounce/contentMargins/zoom/smooth/onGeometryChange2, onChange shadow, trait-registration compat, mic-permission compat, UIGestureRecognizerRepresentable hosts.

### Stage-2 inventory results (read-only subagent audits, 2026-12-16)

**Clock/Duration** (full counts in audit session): `Duration` 362 occ/116 files
(app+share+tests), `ContinuousClock` 269/72, `Task.sleep(for:)` 534/182,
`continuousClock` dependency 484 occ (mostly tests). Shim gaps (P0, fix in
batch 0): missing `.components` property, missing `BinaryInteger` factory
overloads, missing `Instant +=`, `deadline(after:)` references stdlib
`Duration` (bug), protocol needs default `sleep` impls, 1 `.formatted` site
manual. Rewrite-script gaps: **no `Task.sleep(for:)` rule**, comma in
`until:` regex breaks 1 site, `Swift.Duration` corruption, UITests excluded,
`CompatClock.swift` not yet in Share `sharedSources`, `Package.resolved`
still lists upstream swift-clocks 1.1.1/TCA 1.26.2 (stale vs fork pin).
**Open decision before batches 4–5:** fork swift-clocks generalized over a
shared compat-types package vs app-owned `\.compatContinuousClock` key +
compat test clocks (~148 prod/test sites; `AnyClock` watchdog in Session).

**Navigation**: shim verified depth-1-only (deeper paths silently truncated;
pop does `removeFirst`); header counts stale; `CompatNavigationStack2`
referenced but nonexistent; script rename doesn't inject `destination:`.
Real inventory: 16 content-only drop-in stacks (14 files, incl. Settings
depth ≤3, WhatsNew ≤5 via iOS 15-safe APIs), 2 typed unbounded (DraftProjects
folder tree w/ external TCA `[Route]` + truncation sync; TranscriptImageViewer
derived `[Int]`), 1 hand-convert (ServerDetailsTrays depth-1 → plain link).
Share membership blocker: add `CompatNavigation.swift` to Share sources.
Adjacent unshimmed iOS 16 modifiers in-stack: `.toolbar(.hidden,for:)`,
`.navigationSubtitle` ×3, `.toolbarTitleMenu` (DraftProjects ancestor
climber), `.containerBackground(_:for:.navigation)`, `.toolbarBackground`.

**Layout/TextRenderer/ViewThatFits**: 24 `Layout` conformances/20 files,
4 `TextRenderer`, 12 `ViewThatFits`/10 files, 2 `AnyLayout`, 1
`LayoutValueKey` (ComposerFold), plus `Text.Layout` selection system
(separate workstream). Strategy: keep native ≥16 behind availability,
per-site <16 fallbacks. HIGH risk: `ComposerLayout`, `ComposerFoldLayout`
(pure `frames()` reusable; folds must pass explicitly), `TrailingFraction`,
UserBubble fold. LOW: `CenteredRow`/`TopAnchoredRow` → `frame`, Mermaid/
bento/justified pure-arithmetic layouts → GeometryReader, TextRenderers →
`.chunk` / plain text / per-word views / `.shimmer`. Trap: GeometryReader
inside self-sizing transcript cells (cached heights) — spike before use.
Note: one-param `onGeometryChange` is back-deployed to 16 only, **not 15**.

**Targets/deps** (manual census; subagent hit usage limit): single `platform`
constant drives all targets. Local floors: RuneKit iOS 15 ✓ (xcframework
slices ios-arm64 + ios-arm64-simulator only), ScrawlKit iOS 16 (exclude at
15.0), Keel macOS-only (build tool). Pins: TCA fork rev (Project.swift) —
`Package.resolved` stale (upstream 1.26.2 + swift-clocks 1.1.1 listed);
WebRTC 154.0.0, SwiftMath 1.7.3, atomics 1.2.0, Perception 2.0.12.

### Stage-2 progress snapshot (2026-12-21, evidence-based)

- [x] **B0 (audit/gaps)**: clock shim gaps already satisfied at HEAD per audit (`.components`, BinaryInteger factories, `Instant +=`, `_seconds` backing, protocol defaults, `CompatTask.sleep` present). No new shim-gap fix claimed beyond audit.
- [x] **B1**: rewrite-script gaps fixed in `a2f4478` (comma-safe `until:`, `Swift.Duration` guard, `Task.sleep(for:)` rule present, UITests in targets).
- [x] **B2**: navigation shim depth-safe chain verified; `.id(path[level])` mid-path replacement fix landed in `c4a0582`.
- [~] **B5**: clock rewrite landed in `c4a0582` (22 files / ~28 sites). `PlaygroundSessionHost` kept on B9 key (see B9).
- [~] **B7**: 4 TextRenderers degraded, 11/12 `ViewThatFits` gated, `ImageLinkThumbnail` + `PictureBand` + `HomeView` VTF fixed in `c4a0582`. Remaining HIGH at floor flip: `ComposerLayout`/`ComposerFoldLayout`/`CaptionWordFlow`/`ResonanceBalancedLines` etc.
- [~] **B9 interim**: `compatContinuousClock` dependency key added, 27 prod sites migrated, 120 test files migrated to compat clock overrides in `8b49a9e`. `Package.resolved` still stale vs fork pins.
- [x] **B9c (partial shim)**: `Atomic.add` already present; `OSAllocatedUnfairLock` shim added to `CompatConcurrency` in `a2f4478`. No in-app `OSAllocatedUnfairLock` sites (only ScrawlKit).
- [~] **B3 / ActivityKit**: C1/C2 already landed; C3 (weak-link + otool) remains for B10.
- [ ] **CI evidence**: latest run `50771626010` is `in_progress` for `90a50aa`; `8b49a9e` was pushed after that run started. Prior runs cancelled by concurrency (GitHub Actions concurrency behavior).

### Stage-2 implementation dependency graph (coordinator, 2026-12-16, from Wave-1 audits)

Gate G0: Stage-1 green (sim+device+IPA+tests at 16.1). **Nothing below starts
before G0.** Batches marked ∥ run in parallel (disjoint files); → = must precede.

```
B0  Clock (design DONE Wave-2, adjudicated): REAL gaps = .components   ∥ B1
    prop, BinaryInteger factories, Instant +=, NO Task.sleep(for:)
    script rule (2535 sites), comma-until bug, Swift.Duration guard,
    UITests excluded, stored `seconds` CONFLICTS with app extension
    `var seconds: Double` (rename backing to _seconds), protocols
    stricter than all conformers (shrink to defaults). FALSE claim:
    deadline(after:) binds Self.Duration — correct as-is.
    RECOMMENDED path A1: fork swift-clocks generalized (Compat types
    in Clocks module) + fork swift-dependencies (ungated
    compatContinuousClock key) + amend TCA fork (2 sites); app file →
    ~45-line typealiases. Interim fallback: complete in-app shim.
    External forks F1-F3 are prerequisites (Rocketkid300, rev-pinned).
    STATUS (2026-12-21): shim gaps audited satisfied at HEAD; see B1/B5/B9.
B1  Rewrite-script fixes (scripts/ios15-compat-rewrite.py ONLY:      [DONE a2f4478]
    Task.sleep(for:) rule, comma-safe until:, (?<!Swift\.) guard, UITests)
B2  Navigation shim depth fix (CompatNavigation.swift ONLY)         ∥ B0,B1 [DONE c4a0582: depth-safe chain + .id(path[level]) mid-path replacement]
B3  ActivityKit (design DONE, Wave-2): C1 extract framework-free    ∥ B0-B2 (files disjoint)
    ContentState/Data types + retarget signatures (behavior-identical
    at 16.1) → C2 @available(16.1) wrappers/owners/widgets + @17
    intents + stub liveValues → C3 floor+weak ActivityKit link+otool
    gate. COMPANION (15.0 compile blocker): AppIntents 16+ gating
    for System/Intents/* — separate design needed (Wave-3).
    STATUS (2026-12-21): C1/C2 already landed; C3 (weak-link+otool) remains for B10.
B4  Project.swift wiring: CompatClock+CompatNavigation → Share       → after B0,B2
    sharedSources; ScrawlKit exclusion at 15.0 (APP_STORE precedent)
B5  Clock call-site rewrite via script, leaf→core order:              → B0+B1+B4
    Core/Diagnostics → Media/Composer → Server → Voice
    STATUS (2026-12-21): PARTIAL DONE c4a0582 (22 files / ~28 sites rewritten);
    PlaygroundSessionHost kept on B9 key (see B9).
B6  Navigation (design DONE Wave-2): N1 recursive-chain shim fix +  → B2+B4
    adjacent-modifier shims (toolbarVisibility/navigationSubtitle/
    toolbarTitleMenu/containerBackground/toolbarBackground/ColorScheme
    — census complete, incl. missed toolbarColorScheme + item: site)
    → N2 rename-only A1-A16 → N3 WhatsNewActions item→isPresented →
    N4 ServerDetailsTrays plain-link → N5 TranscriptImageViewer →
    N6 DraftProjects FolderRouteLink forks → N7 Share membership
B7  Layout/TR/VTF (design DONE, Wave-2): A infra (CompatLayout.swift,
    15-lane onGeometryChange measurer — existing compat shim breaks at
    15 too) → B LOW frame swaps (#19,#20,#22,#23,#18, RollingNumber,
    TranscriptEntry, AnyLayout×2, TitleWave→shimmer) → C LOW-MED
    non-hosted → D TextRenderer degradations → E hosted arithmetic +
    invalidateMeasurement (Mermaid/bento/justified are MED-HIGH hosted,
    NOT low GeometryReader swaps) → F HIGH coupled (ComposerLayout/
    Fold, TrailingFraction, UserBubbleFold, RequestCollapse) → G
    NO-SAFE sign-off degradations (Text.Layout selection system →
    .textSelection fallback; ResonanceBalancedLines; CaptionWordFlow)
    STATUS (2026-12-21): PARTIAL c4a0582 — 4 TextRenderers degraded; 11/12
    ViewThatFits gated; ImageLinkThumbnail+PictureBand+HomeView VTF fixed.
    Remaining HIGH at floor flip: ComposerLayout/ComposerFoldLayout/
    CaptionWordFlow/ResonanceBalancedLines etc.
B8  HIGH-risk layouts — see B7-F; spike-gated, one file per commit
B9  @Dependency(\.continuousClock) decision (swift-clocks fork vs    → DECISION GATE:
    new key + compat test clocks) + Session AnyClock watchdog        blocks B5 Session/
    + tests/UITests sweep (2003 Task.sleep(for:) sites in UITests)   Drawer tail + tests
    STATUS (2026-12-21): INTERIM DONE 8b49a9e — compatContinuousClock dependency
    key added; 27 prod sites migrated; 120 test files migrated to compat clock
    overrides. Package.resolved still stale vs fork pins. Final fork/key decision
    still open for full cleanup.
B9c Concurrency (audit DONE Wave-2): Atomic.add(3 sites) shim gap  ∥ B5
    STATUS (2026-12-21): Atomic.add already present; OSAllocatedUnfairLock shim
    added to CompatConcurrency in a2f4478. No in-app OSAllocatedUnfairLock sites
    (only ScrawlKit). iOS16+ gap closed for in-app code; ScrawlKit remains
    excluded-at-15.0 concern.
B10 Floor flip Project.swift:20 16.1→15.0 + regen + pbxproj check    → ALL above
    + Package.resolved re-resolution vs fork (currently stale)       + G0
B11 Ungated-decl suspects RESOLVED by AppIntents design (Wave-3):
    IndexedEntity(18.0)/ControlConfigurationIntent(18.0)/
    AudioRecordingIntent(**18.0**)/LiveActivityIntent(17.0)/
    ControlCenter.reloadControls(18.0) are LATENT 16.1 errors masked
    behind trait errors (expect them in run 49811245234). Fix = A1
    extract plain SessionEntity/ProjectEntity + gated conformance
    extensions, A2 type gates @16/@17/@18 + 6 restructures (design
    done; ActivityKit-C2 owns the 3 LiveActivityIntent lines).
    ScreenCoveredTrait/AppThemeTrait UITraitDefinition decls: still
    0 CI errors — leave unless compile proves otherwise.
B3b AppIntents A1∥C1, A2∥C2 (disjoint files); A3 = fold into B10/C3
    with weak AppIntents+ActivityKit link + otool gate.
```

Parallel-safe implementation wave (post-G0): B0+B1+B2+B3+B7 concurrently
(exclusive files: CompatClock.swift / rewrite script / CompatNavigation.swift /
LiveActivity files / Layout leaf files). Sequential spine: G0 → B0/B2 → B4 →
B5/B6 → B9 decision → B10. CI: ONE run per merged wave, never per agent.

Wave-2 design agents (running): clock batch-0, navigation, layout/TR/VTF,
ActivityKit gating, concurrency deep-audit, test/regression audit — outputs
convert to the assignments above; no edits until G0.

## Stage 3 — Device diagnostics (build early, remove before final)
- [ ] Dev-only diagnostic path (startup/crash/network/session failures → LAN receiver), no secrets/content, build-ID tagged, off-switch; marker-grep the final IPA to prove removal. (OpenBot §C7 pattern; receiver `~/build-bridge/log-receiver.py` exists from that project.)

## Stage 4 — Physical iPhone (iPhone 7 Plus, iOS 15.8.3, Dopamine + TrollStore)
- [ ] User: one-time SSH publickey authorization on device (key lives on Arch host; never in repo/logs)
- [ ] Download CI IPA artifact, verify sha256 + `MinimumOSVersion`, serve LAN + QR (OpenBot flow), install via TrollStore — never re-sign on device with plain `ldid`
- [ ] Launch, collect diagnostics, correlate to commit/run ID
- [ ] Acceptance pass (record per-feature: implemented/compiled/unit/simulator/installed/launched/runtime/verified — never upgrade without evidence): launch, onboarding, server+pairing, auth, project select, session create/history, streaming, composer/keyboard, tools, permissions, interrupt, todos, attachments/media, navigation, settings, notifications, error recovery, accessibility/layout.

## CI run ledger (significant runs; historical list + latest observed)

| Run | Commit | Result | Actual blocker |
|---|---|---|---|
| 49572308343…49590309034 (9 runs, Dec 15) | DeepAI `ed3790c`…`a959482` | failure/cancelled | Runner never acquired (macos-15/-intel); no compile ever ran |
| 49695614294 | `c70ad25` | failure 15m2s | macOS arm64 acquisition (annotation) |
| 49697906641 | `6047d75` | failure 2m34s | Keel: `packages` must precede `entitlements` (Project.swift:108/140/166) |
| 49698504929 | `6b0b6e9` | failure 6m52s | First compile diag: Widgets iOS17/18/26 surfaces + Mutex isolation (21 unique) |
| 49699992030 | `f882af6` | failure 15m4s | LiveActivity `isStale`/`fill.tertiary`/`Button(intent:)` (10) |
| 49702693201 | `094940a` | failure 8m20s | `Activity.end(_:dismissalPolicy:)` 16.2 (1) |
| 49703975696 | `b357862` | failure 13m46s | ActivityContent also 16.2 (3) |
| 49705947192 | `5693534` | failure 9m25s | `@ViewBuilder` branch mismatch (2) |
| 49707510923 | `8aa07f2` | failure | `Self` return type (2) |
| 49709910168 | `0e81889` | failure 9m13s | strict-concurrency sending `self`/state (8) |
| 49711284791 | `abcbedf` | failure 13m8s | sending `self` (4) |
| 49713216513 | `709db0e` | failure 11m34s | sending `activity` param (4) |
| 49715118906 | `67326fc` | failure 13m42s | ScrawlKit floor: Duration/Spring/OSAllocatedUnfairLock (~40) |
| 49717178966 | `2e36306` | failure 2m52s | `.v16_1` unresolved in SwiftPM |
| 49717644399 | `76810f7` | failure 12m25s | ScrawlSpring `private` access (20) |
| 49719416721 | `d9fcf39` | **runner lost comms 47m** (attempt 1); attempt 2 failure | AVAudioApplication iOS 17 (4) |
| 49728348575 | `83baeee` | failure 17m51s | Metal Toolchain missing (Swift compile had passed) |
| 49730842975 | `b054eb4` | failure 9m43s | Share surfaces (traits/transitions/Speech/Bindable/Spring) |
| 49733062982 | `57a8f6b` | failure 17m15s | `requestRecordPermission` label (1) |
| 49735693787 | `5c4d665` | failure 12m56s | ScrawlKit onChange/union/phaseAnimator (~14) |
| 49737875654 | `11b0f62` | failure 8m20s | Group has no `.fill` (1) |
| 49779892633 | `f652c60` | failure 12m18s | UIGestureRecognizerRepresentable + 2 wrong gates (3) |
| 49782480489 | `c600aa5` | failure 15m36s | `registerForTraitChanges` iOS 17 (1 shown; 18 sites) |
| 49785514314 | `16c891e` | failure 15m47s | `UITrait` currency iOS 17 (2) |
| 49788424784 | `c3de91f` | failure 15m24s | Share batch (glass/audio/txn/blurReplace/ContentUnavailableView/Spring/Bindable) |
| 49792141699 | `a481f5c` | failure 14m27s | Trait subscript read iOS 17 (1) — **fix ready** |
| 49795164644 | `cffa1d9` | failure | Trait compat `[AnyObject.Type]`/concrete-`Self` signature errors (2) |
| 49800314905 | `6c05424` | failure 20m09s | `UITraitDefinition` itself iOS 17-only; `@retroactive` on same-module protocol (3 unique) — fixed: `[Any.Type]` currency, `@retroactive` dropped |
| 49804719734 | `5f7f520` | failure 20m04s | Trait forwarding branch: `Self: UITraitEnvironment` required + metatype-of-metatype `compactMap` inference (4 errors, CompatModifiers:171,174). Fix independently reviewed (APPROVE-WITH-CHANGES: `[UITrait]` cast, not `[UITrait.Type]`), mock-verified locally, parse + correct-check green |
| 49811245234 | `51b83d0` | failure 14m47s | **1 error**: DotScopeView:199 `(view: Self)` in `init` doesn't bind → annotate concrete type. Same latent bug fixed at 3 more init sites (BackgroundWorkProbe ProbeView, DrawerListGhostCell, DrawerListHeaderCell). Batch also carries Atomic.add shim (CAS loop, stdlib-exact overflow) + @dynamicMemberLookup + 13 CompatShim tests — independently reviewed APPROVE-WITH-CHANGES, all required changes applied, parse + correct-check green |
| 49826741252 | `bd3e8e6` | failure 8m31s | **1 error**: ShareSender:249 closure captures local `server` before its `let server = server` (:251) — reordered, fixed locally. Trait init fixes + Atomic.add + tests all compiled clean (no other errors surfaced) |
| 49833783598 | `23f69f9` | failure 21m05s | Stage-2 wave-1 (72 files) reached typecheck deep: **2 errors**, one root — C2 command-inbox enums' `instance` MainActor-isolated, referenced from nonisolated `shared` (VoiceCallActivity:137,139). Fixed: `nonisolated enum` ×4 (Live+Fallback, Voice+Dictation). Everything else in wave-1 compiled clean |
| 49839935173 | `ba28c3c` | **cancelled** 15m02s | Runner cancelled mid-build (conclusion=cancelled, no errors captured). No code conclusion. Response: workflow diet (parallel legs, Metal cache, folded verify, path filter) — local, rides next push |
| 49858418797 | `d9f3ccc` | failure 24m (device) | 20 errors: Compat types/protocols MainActor-isolated (ShareSender/Composition), missing Instant−Instant, ShareModel/ShareViewController unscripted stdlib clocks, ShareSender await cascade. Tests cancelled@acquisition. |
| 50050444907 | `04a74c9` | failure 18m16s (device) | **swiftc frontend crash** (diagnostics preserved this time): EarlyPerfInliner crash on DotScopeMetalView.Coordinator implicit deinit (DotScopeView:105) in OpenCodeShare Release WMO + 1 more SwiftCompile failure unknown. Fix: explicit nonisolated deinit {}. Tests cancelled@acquisition again. |
| 50082647798 | `04a74c9`+Track2-local | failure 35m28s (device) | 10 errors: invented PhotosPickerItem members (no itemProvider/loadDataRepresentation on that type — fallbacks deleted, items are 16+ anyway), Transferable conformances needed nonisolated extension+struct, SharedLocation double-guard-let, @concurrent-closure frontend ICE (x2, restructured to pre-bound local shape), ImageDrawingEditor typecheck timeout (extracted builders), VideoPage MagnificationGesture.Value=magnification factor. (Run tested 04a74c9; Track-2 commits 73b62d3/803e65b were local-unpushed at its start.) |
| 50076893632 | `9d1270e` | failure 25m28s (device) | **1 unique error**: scrollIndicatorsCompat used `Visibility` where native wants `ScrollIndicatorVisibility` (CompatModifiers:590). Fixed with mirror enum + inline switch. Tests cancelled@acquisition. |
| 50065638432 | `61e6962` | failure 29m55s (device) | 44 unique errors (from 600): morph self-capture, FadingScroll.Edges generic, ComposerPersistence clock seam (snapshot-first shape), Spring response-init, FocusState binding, ServerFlowTitle conditional-view, SharedLocation continuation, CompatPresentation .resize nonexistent, @concurrent closure pins, FocusedValueKey double-optional, MediaPresentation Perception import, withEscapedDependencies import, VideoPage MagnifyGesture builder, Color.tertiary->tertiaryLabel, CaptionWordRenderer gated use. All fixed locally. Tests cancelled@acquisition. |
| 50054239094 | `7b30c4a` | failure 23m01s (device) | 600 unique errors (full app typecheck reached): Perception imports missing (18f), @Bindable ambiguity/$store cascades, F1 Morph initializers, iOS17/26 API long tail (Spring, shaders, glass transitions, ScrollPosition, trait layer Theme, onChange scene), DotScope deinit crash fixed in this commit's parent. Tests cancelled@acquisition. Track-1 fixes in next commit. |
| 50044189812 | `bebe1a9` | failure 25m57s (device) | **Diagnostics lost**: tee target dir `.build` missing → device-build.log never created, grep fallback failed. "(2 failures)": SwiftCompile OpenCodeShare batch + 1 more (unknown — census iOS17 layer likely + Share unknown). Workflow mkdir fix local, rides next push. Tests cancelled@acquisition again. |
| 50040634531 | `d1c11b7` | failure 19m43s (device) | **6 errors, 2 roots**: CompatDurationProtocol conformance + operators still isolated via plain `extension` decls (Apple frontend stricter than Linux) — all 5 CompatClock extensions marked nonisolated. Tests cancelled@acquisition again. |
| 49846485868 | `b8ed197` | failure 29m (parallel legs) | **Workflow diet works** (Metal cache ✓, legs concurrent). Device leg errors: CompatLayout missing from Share sources (CompatModifiers:289), CompatNavigation signature bugs (:41,51,64,123), navigationSubtitle actually iOS **26** (:237), ShareView iOS17 APIs masked until now (`animation(_:body:)`×2, named spaces/bounds(of:)). Unit-tests leg **cancelled at runner acquisition** (0 steps, 15m) — infra, not code. Fixes in flight (nav shim agent + ShareView agent + Project Share+=CompatLayout) |
| 50771626010 | `90a50aa` | in_progress | Latest run observed in this update (CI). `8b49a9e` was pushed after this run started; prior runs cancelled by concurrency (per CI behavior). No result invented. |
| — (suspect, unverified) | — | — | Grep audits flag ungated `ScreenCoveredTrait`/`AppThemeTrait: UITraitDefinition`, `LiveActivityIntent` structs, `SessionControlConfiguration: ControlConfigurationIntent` — but **zero** of 7+ CI runs at 16.1 ever errored on these declaration lines; do not churn without compile evidence (annotating @available(iOS 17,*) would break `[ScreenCoveredTrait.self]` call sites at 16.1) |

## Device-test record
- Device: iPhone 7 Plus (`iPhone9,4` expected), iOS 15.8.3, Dopamine rootless, TrollStore.
- SSH: `root@192.168.1.2:22`, legacy ssh-rsa algorithms (`8f72bf5`); publickey auth **pending user device-side step**. No session established this continuation; no credentials reproduced here.
- IPA installed/launched/tested: **none yet** (no successful build). Previous-good IPA: none yet — first green IPA becomes it.

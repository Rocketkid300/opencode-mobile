# iOS 15 backport — `ios/Project.swift` status

This file used to be an apply-ready patch; the manifest has since been updated in-tree.
It now documents the **current** state (keep it in sync when the floor moves).

## Current state

- **Deployment floor:** `Platform.iOS("16.1")` (Stage 1). Single source of truth for app + all extensions (Keel maps to `IPHONEOS_DEPLOYMENT_TARGET`). 16.1 (not 16.0) because ActivityKit / Live Activities are compiled ungated; Stage 2 lowers to **15.0** together with the CompatClock shim and Live-Activity gating/exclusion.
- **TCA pin:** fork `Rocketkid300/swift-composable-architecture`, pinned by **revision** `c09889df228e2c7b1a6ebef5a5b1a561bec8c92d` (fork of 1.26.2 with the platform floor lowered to `.iOS(.v15)`, plus clocks/deps repoint and `CompatContinuousClock` in TestStore). Not upstream exact.
- **Forked TCA deps (explicit, self-documenting):** `Rocketkid300/swift-clocks` @ `b690cb0a0429f4fd2bff762f5b609f30f7c42ba6`, `Rocketkid300/swift-dependencies` @ `99fa90cb9d41580ea50fbcd21e1a3f407e0ca52c` (transitively resolved by TCA already).
- **Backport shims (already wired):** `swift-atomics` 1.2.0 (`Core/Compat/CompatConcurrency.swift` Atomic shim, iOS 18+ API), `swift-perception` 2.0.12 (Observation shim / `WithPerceptionTracking` for iOS < 17).
- **ScrawlKit auto-exclusion:** dropped when `APP_STORE` or `platform.deploymentVersion == "15.0"` (PackageRef stays declared for resolution; product/link excluded). See the `packages` list in `Project.swift`.
- **Not changed (deliberate):** Swift 6 language mode, `defaultIsolation: .mainActor`, `approachableConcurrency`, signing, versioning, entitlements, extension source lists.

## Stage 2 (when flipping to iOS 15.0)

1. Set `let platform = Platform.iOS("15.0")` in `ios/Project.swift`.
2. Gate/exclude the Live Activities (ActivityKit) subsystem for < 16.1.
3. Regenerate: `cd ios && scripts/ensure-project.sh`.
4. Verify every target picked up the floor:
   ```sh
   grep -n "IPHONEOS_DEPLOYMENT_TARGET" OpenCode.xcodeproj/project.pbxproj | sort -u
   # every occurrence must read 15.0 (and CI's verify-artifact step asserts this)
   ```
5. Confirm ScrawlKit is excluded at 15.0 (the manifest condition above) and the build no longer links it.

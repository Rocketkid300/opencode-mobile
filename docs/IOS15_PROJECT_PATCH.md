# Deliverable 6 — `ios/Project.swift` migration patch

Apply with: `git apply ios15-project.patch` from the repo root.
Only deployment targets, the TCA pin, and one new package are touched.
Nothing else in the manifest changes.

For the **iOS 16 floor** (Stage 1), apply only `Hunk 1`.
For **iOS 15.0** (Stage 2), apply both hunks; Hunk 2 pins the TCA fork that
lowers `swift-composable-architecture`'s platform floor from `.iOS(.v16)` to
`.iOS(.v15)` (upstream 1.26.2 declares `.iOS(.v16)`, verified from
`Package.swift` tag 1.26.2, while its observation machinery falls back to
`PerceptionRegistrar` below iOS 17 — see docs/TCA_COMPATIBILITY_REPORT.md).

```diff
--- a/ios/Project.swift
+++ b/ios/Project.swift
@@
-let platform = Platform.iOS("26.0")
+// iOS 15 backport: single source of deployment truth for every target,
+// exactly as upstream configured it (Keel maps this to
+// IPHONEOS_DEPLOYMENT_TARGET for app + extensions; see
+// Vendor/Keel/Sources/Keel/Platform.swift:18-20).
+let platform = Platform.iOS("15.0")
@@
 let tca = PackageRef(
     "ComposableArchitecture",
     url: "https://github.com/pointfreeco/swift-composable-architecture",
-    .exact("1.26.2"),
+    // iOS 15: upstream 1.26.2 declares platforms [.iOS(.v16), …]. Our fork
+    // lowers the floor to .v15; the observation machinery keeps its
+    // PerceptionRegistrar fallback below iOS 17 (verified in
+    // ObservationStateRegistrar.swift at 1.26.2). Stage 1 (iOS 16 floor)
+    // keeps upstream .exact("1.26.2").
+    .exact("1.26.2-opencode-ios15"),
     traits: ["ComposableArchitecture2Deprecations"]
 )
+// Backing for the Atomic shim (Core/Compat/CompatConcurrency.swift):
+// swift-atomics has the exact `load/store/exchange/wrappingAdd` + ordering
+// API the app uses, and runs on iOS 12+.
+let swiftAtomics = PackageRef("Atomics",
+    url: "https://github.com/apple/swift-atomics", .exact("1.2.0"))
```

After applying, regenerate the project on macOS/CI:

```sh
cd ios && scripts/ensure-project.sh
```

Extension targets (OpenCodeShare, OpenCodeNotifications, OpenCodeWidgets)
inherit `platform` from the same `let platform` binding — verify with:

```sh
grep -c IPHONEOS_DEPLOYMENT_TARGET OpenCode.xcodeproj/project.pbxproj
# every occurrence must read 15.0 (or 16.0 for Stage 1)
```

**Not changed, deliberately:** Swift 6 language mode, `defaultIsolation:
.mainActor`, `approachableConcurrency`, signing team, versioning, entitlements,
extension source lists. These are orthogonal to the deployment target.

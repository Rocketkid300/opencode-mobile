# iOS 15 Test Matrix

Status: prepared. Tiers reuse the upstream `TestPlans/tiers.json` mechanism
(`scripts/test-tier.sh <tier>`). Nothing here has run yet.

## Layer 1 — compile & unit (GitHub macOS runners, every push)

| Check | Command | Proves |
|---|---|---|
| Project generation on lowered targets | `ios/scripts/ensure-project.sh` | Keel accepts `Platform.iOS("15.0")`, extensions inherit |
| Deployment-target spread | `grep -c IPHONEOS_DEPLOYMENT_TARGET=15.0 OpenCode.xcodeproj/project.pbxproj` equals occurrences of `IPHONEOS_DEPLOYMENT_TARGET` | every target actually lowered |
| Simulator build (iOS 16 runtime image) | xcodebuild build, iPhone 16 sim (workflow `build-simulator`) | Stage-1 floor compiles |
| Device build unsigned | xcodebuild build, `generic/platform=iOS` (workflow `build-device-ipa`) | IPA input valid |
| Unit smoke tier | `scripts/test-tier.sh smoke` | logic-level regressions |
| Unit full tier (scheduled) | `scripts/test-tier.sh full` | full suite |

## Layer 2 — iOS 15 runtime (simulator, needs iOS 15.5 runtime)

Gated behind workflow job `ios15-sim` (currently disabled; needs a self-hosted
Mac with Xcode 14.2 or a runtime .dmg install). Verifies, in order:

1. App boots to Home without crashing.
2. `WithPerceptionTracking` warnings absent (TCA logs untracked perceptible
   access — treat any occurrence as a test failure).
3. Sheet detents match pre-16 behavior (medium/large).
4. Push navigation round-trips through the NavigationView bridge.
5. Materials render where glass was gated.

## Layer 3 — physical device (Dopamine/TrollStore iPhone, driven from Arch)

| Check | Tool | Pass criterion |
|---|---|---|
| Install | `scripts/ios15-deploy/deploy-ipa.sh install` | TrollStore accepts IPA, no signature errors |
| Launch | `deploy-ipa.sh verify` | app to foreground; no crash log within 30 s |
| Smoke | in-app diagnostics | diagnostics timeline records navigation + a session open |
| Diagnostics export | `deploy-ipa.sh diagnostics` | bounded pull ≤ 20 files / 5 MB |
| Rollback | `deploy-ipa.sh rollback` | previous IPA reinstalls, data intact |

## Regression policy

- Every shim file carries its own unit test in `OpenCodeTests/` where logic
  exists (CompatDuration arithmetic, CompatMutex concurrency, detent mapping).
- Glass/navigation/presentation shims are verified by snapshot of fallback
  rendering on the iOS 16 simulator image.
- The rewrite script runs in CI (`--dry-run` diff check) so drift between
  upstream `dev` and the backport shows up as a reviewable diff, not a
  surprise.

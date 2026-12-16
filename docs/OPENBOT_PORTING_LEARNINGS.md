# OpenBot porting learnings — transferred to this native Swift project

Source: `~/AI-OS/projects/openbot-ios15/OPENBOT_IOS15_PORTING_PLAYBOOK.md`
(forensic report on the successful OpenBot iOS 15.8.3 port, final CI run
46226621596). This file is the distilled, native-Swift adaptation. The Expo
SDK downgrade itself does **not** transfer (different stack); the
engineering process does.

## Build engineering (adopted here)
- Print `xcodebuild -version` first, every run. A too-old Xcode masquerades
  as source errors (OpenBot lost several runs to this). Here: hard-fail
  select of newest `Xcode_26*.app`; never `|| true` a missing Xcode.
- Verify a runner actually **started** before debugging code: 10 of this
  branch's first 11 runs died at runner acquisition, zero compile evidence.
- Explicit scheme (`OpenCode`), `set -o pipefail`, never `tail` a build
  without it, dump **all** sorted unique `error:` lines on failure
  (workflow uses `head -200`), upload logs on failure with
  `if-no-files-found: error`.
- One named failure per commit; record run ID + commit + outcome (ledger in
  `TASKS.md`). Batch related fixes to save macOS minutes; ~10–17 min/run here.
- Preserve artifacts; a skipped/failed leg is never reported green.

## Compatibility engineering (adopted here)
- Inventory by grep **before** editing (counts per API, per target).
- The deployment target is a **sweep**, not a setting: app, every extension,
  every local package, every vendored xcframework. Verify the final IPA's
  `MinimumOSVersion` from its plist, not from intent.
- Centralized compat layer where behavior must be preserved
  (`ios/OpenCode/Core/Compat/`); rewrite where no equivalent exists
  (Layout/TextRenderer/clock); availability-gate with a documented resting
  fallback where the feature is OS-gated (Live Activities, Controls, Speech).
- Gate early with capability checks returning null-object surfaces
  (`ShareUnavailableSpeechSession`, APP_STORE stub pattern) instead of
  deleting features late.
- A shim that already works at a higher floor must not silently change
  behavior there (module-local shadows forward to native APIs on new OSes).

## Device testing (to adopt at Stage 3/4)
- Built ≠ installed ≠ launched ≠ verified. Label honestly per build.
- Diagnostic build early: LAN receiver + on-screen state + crash `.ips`
  collection, tagged with build/commit. Remove diagnostics before the
  final build and **prove removal by grepping the IPA bundle** for markers.
- Keep a previous-good IPA; restore last-green target shape if a change
  destabilises the build.
- Correlate every user device report to an exact build/run ID; batch fixes
  per build; soak-test after fixes (built-but-unverified is a real status).

## Deployment (OpenBot flow, reused verbatim where possible)
1. GitHub Actions unsigned IPA → download exact artifact → verify sha256 +
   `MinimumOSVersion`.
2. Serve on LAN (`python3 -m http.server`), QR code → Safari → Open in
   TrollStore. User's proven preference; LocalSend was rejected as clumsy.
3. **Never re-sign the installed app on-device with plain `ldid`** — it
   breaks the CoreTrust signature and the app vanishes. TrollStore signs
   at install; entitlement fixes must be signed in CI/at install correctly.
4. No secrets in logs/reports; credentials by location only.

## Cross-session continuity (adopted here)
- `TASKS.md` at repo root is the authoritative ledger (this file's companion).
- Per-area read-only subagent audits before editing shared areas; check
  evidence before accepting; no fabricated agent usage.
- Mark unconfirmed claims and say where they were checked (or not).
- Keep going without asking on routine reversible work; stop only for
  destructive/security/human-only steps (e.g. device-side SSH authorization).

## What does NOT transfer
- Expo SDK 55 downgrade, Bun patches, `expo prebuild`, QR-JS bundle
  mechanics (this project is native Swift + Keel-generated Xcode project;
  never hand-edit generated `.xcodeproj`).
- OpenBot's `--no-verify` typecheck debt — this branch keeps
  `correct-check.py` green per commit instead.

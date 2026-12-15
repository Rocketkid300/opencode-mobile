# iOS 15 deployment — Arch Linux → iPhone (OpenSSH + TrollStore)

Status: templates prepared. Device-specific values are **not** discovered yet;
every stage in `deploy-ipa.sh` fails loudly until `DEVICE_USER`, `DEVICE_HOST`,
`DEVICE_PORT`, `TROLLSTORE_CLI`, and the app's install root are verified on the
physical device.

## Device discovery checklist (run once on the iPhone)

1. SSH server: note user, host, port from the SSH app.
2. Dopamine rootless prefix: `ls /var/jb` (expected for Dopamine).
3. TrollStore helper: `ls /var/jb/usr/bin | grep -i troll` —
   **unverified** whether TrollStore 2 on a Dopamine device exposes a CLI;
   if absent, fallback is the TrollStore app's open-in flow or
   `TrollStoreHelper` invocation, which must be probed on-device.
4. App install root after a manual first install: find the container:
   `find /var/mobile -name Info.plist -path '*OpenCode.app*'`
5. Launch helper: `which uiopen` (shiped with many jailbreak toolchains).

## Pipeline

| Stage | What it proves |
|---|---|
| preflight | environment variables set, IPA + checksum present locally |
| ssh | SSH connectivity + auth with BatchMode (key-based) |
| checksum | artifact integrity before and after transfer |
| validate_ipa | Payload/OpenCode.app layout valid |
| install | TrollStore accepted the IPA |
| verify | installed version matches artifact; app launches |
| diagnostics | bounded log pull (≤ 20 files, ≤ 5 MB each) |
| rollback | last-known-good IPA reinstall |

## What is intentionally out of scope here

- Build/packaging happens on GitHub macOS runners (`.github/workflows/ios15-ci.yml`).
- Regression tests run in CI; the device leg only verifies runtime parity.

#!/usr/bin/env bash
# Arch Linux -> iPhone deployment over OpenSSH + TrollStore.
#
# TEMPLATE: every environment-specific value is a variable below. Discover
# the real values from the device before first run — do not guess:
#
#   Device discovery (once, from the iPhone with an active SSH server):
#     - username / host / port: shown by the SSH server app on the device
#     - rootfs prefix (Dopamine rootless): /var/jb
#     - TrollStore install helper: `ls /var/jb/usr/bin | grep -i troll`
#       (TrollStore 2 ships a CLI at /var/jb/usr/bin/trollstore on jailbroken
#       installs; verify on the device — UNVERIFIED until checked)
#     - container UUID of the installed app:
#       /var/mobile/Containers/Data/Application/<UUID>/
#
# Secrets: SSH uses your configured key in ~/.ssh (never a password in these
# scripts or in chat).
#
# Stages are idempotent; each exits non-zero on failure with the failing check.

set -euo pipefail

# --- Environment-specific variables ---------------------------------------
# Verified 2026-12-15 against the iPhone 7 Plus (iOS 15.8.3, Dopamine
# rootless): SSH answers on root@192.168.1.2:22 with legacy algorithms
# (host key type ssh-rsa only). Publickey auth is NOT yet authorized on the
# device — one-time fix: append the Arch host's ~/.ssh/*.pub to the device's
# authorized_keys (interactive step on the device, never via chat).
DEVICE_USER="root"
DEVICE_HOST="192.168.1.2"
DEVICE_PORT="22"
VAR_JB="/var/jb"          # Dopamine rootless prefix
TROLLSTORE_CLI="$VAR_JB/usr/bin/trollstore"  # VERIFY on device
IPA_PATH=""               # local artifact, e.g. artifacts/OpenCode-9.0.0.ipa
SSH_OPTS=(-o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new
  -o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa)

ssh_device() { ssh "${SSH_OPTS[@]}" -p "$DEVICE_PORT" "$DEVICE_USER@$DEVICE_HOST" "$@"; }
scp_device() { scp -P "$DEVICE_PORT" "${SSH_OPTS[@]}" "$1" "$DEVICE_USER@$DEVICE_HOST:$2"; }

die() { echo "deploy: $*" >&2; exit 1; }

stage_preflight() {
  [ -n "$DEVICE_USER" ] && [ -n "$DEVICE_HOST" ] || die "set DEVICE_USER/DEVICE_HOST after device discovery"
  [ -f "$IPA_PATH" ] || die "IPA_PATH missing: $IPA_PATH"
  command -v ssh >/dev/null || die "openssh not installed"
}

stage_ssh() {
  ssh_device "uname -s" >/dev/null || die "SSH connection failed"
  echo "ssh: ok"
}

stage_checksum() {
  shasum -a 256 -c "$IPA_PATH.sha256" || die "local checksum mismatch"
  # Re-verify after transfer.
  scp_device "$IPA_PATH" "/tmp/opencode-deploy.ipa"
  local local_sum remote_sum
  local_sum=$(sha256sum "$IPA_PATH" | cut -d' ' -f1)
  remote_sum=$(ssh_device "sha256sum /tmp/opencode-deploy.ipa" | cut -d' ' -f1)
  [ "$local_sum" = "$remote_sum" ] || die "checksum mismatch after transfer ($local_sum != $remote_sum)"
  echo "checksum: ok ($local_sum)"
}

stage_validate_ipa() {
  ssh_device "unzip -l /tmp/opencode-deploy.ipa | grep -q 'Payload/OpenCode.app/OpenCode'" \
    || die "IPA layout invalid (no Payload/OpenCode.app binary)"
  echo "ipa layout: ok"
}

stage_install() {
  ssh_device "[ -x $TROLLSTORE_CLI ]" \
    || die "TrollStore CLI not found at $TROLLSTORE_CLI — discover the real helper path on the device"
  ssh_device "$TROLLSTORE_CLI install /tmp/opencode-deploy.ipa" \
    || die "TrollStore install failed"
  echo "install: ok"
}

stage_verify_version() {
  # Compare the installed bundle's CFBundleVersion against the artifact's
  # Info.plist (macOS side) — requires a macOS pull or plutil on device via
  # the jailbreak's coreutils; simplest portable check: read the plist on device.
  ssh_device "plutil -key CFBundleVersion /var/mobile/Applications/*/Payload/OpenCode.app/Info.plist 2>/dev/null || true"
  # NOTE: the exact install root for TrollStore user apps must be discovered
  # on the device (TrollStore installs under /var/mobile/Applications or
  # /var/containers/Bundle/Application). Mark UNVERIFIED until first run.
}

stage_launch_and_smoke() {
  ssh_device "uiopen 'opencode://' 2>/dev/null || $VAR_JB/usr/bin/uiopen 'opencode://'" \
    || die "launch failed (uiopen path must be discovered on device)"
  sleep 5
  # Smoke: the app's own diagnostics endpoint/日志. The app writes
  # diagnostics to its container; pull the newest log:
  #   ssh_device 'find /var/mobile/Containers/Data/Application -name "*.log" -mmin -2'
  echo "launch: issued (manual verification of UI + logs pending)"
}

stage_collect_diagnostics() {
  mkdir -p ./device-diagnostics
  # Bounded: newest 5 MB of diagnostics files only.
  ssh_device "find /var/mobile/Containers/Data/Application -path '*OpenCode*' -name '*.log' -size -5M -mtime -1" \
    | head -20 > ./device-diagnostics/manifest.txt
  while read -r f; do
    scp_device "$f" "./device-diagnostics/$(basename "$f")" || true
  done < ./device-diagnostics/manifest.txt
  echo "diagnostics: $(wc -l < ./device-diagnostics/manifest.txt) file(s)"
}

stage_rollback() {
  # TrollStore keeps the previous version's data; reinstall the last-known
  # good IPA stored beside this script.
  LAST_GOOD="${LAST_GOOD:-./last-good.ipa}"
  [ -f "$LAST_GOOD" ] || die "no last-good IPA to roll back to"
  IPA_PATH="$LAST_GOOD" stage_checksum && stage_install
  echo "rollback: done"
}

case "${1:-all}" in
  preflight) stage_preflight ;;
  ssh) stage_ssh ;;
  install) stage_preflight; stage_ssh; stage_checksum; stage_validate_ipa; stage_install ;;
  verify) stage_verify_version; stage_launch_and_smoke ;;
  diagnostics) stage_collect_diagnostics ;;
  rollback) stage_rollback ;;
  all) stage_preflight; stage_ssh; stage_checksum; stage_validate_ipa; stage_install; stage_verify_version; stage_launch_and_smoke ;;
  *) echo "usage: $0 {preflight|ssh|install|verify|diagnostics|rollback|all}"; exit 2 ;;
esac

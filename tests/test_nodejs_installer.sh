#!/usr/bin/env bash
# Focused tests for the NodeSource-backed Node.js 22 installer.
#
# Covers detection plus the hardened repository setup: the NodeSource setup
# script must never be executed, the signing key fingerprint must match the
# pinned constant (fail closed on mismatch), and the .list must be written
# with signed-by scoping.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/lib/nodejs_installer.sh"

calls=()
msg() { calls+=("msg:$*"); }
log() { calls+=("log:$*"); }
need_cmd() { [[ "$1" == node ]]; }
node() { printf 'v22.99.0\n'; }

detect_nodejs_22
[[ "$(nodejs_major_version)" == 22 ]]

need_cmd() { return 1; }
[[ "$(nodejs_major_version)" == 0 ]]
! detect_nodejs_22

# The NodeSource setup script must be gone from the installer entirely.
! grep -q 'NODEJS_SETUP_URL' "$ROOT/lib/nodejs_installer.sh"
! grep -q 'bash "$setup_script"' "$ROOT/lib/nodejs_installer.sh"
grep -q 'NODESOURCE_GPG_FINGERPRINT="6F71F525282841EEDAF851B42F59B5F99B1BE0B4"' "$ROOT/lib/nodejs_installer.sh"

# run_install_case - Run install_nodejs_22 with mocked curl/gpg/apt inside an
# isolated LIS_NODESOURCE_APT_DIR. The gpg mock reports fingerprint $1 for
# --show-keys. Sets RC (install_nodejs_22's exit status) and CASE_DIR.
# Parameters: $1 - fingerprint to emit from the mocked gpg --show-keys.
# Returns: zero; inspect RC, CASE_DIR, APT_CALLS and calls afterwards.
CASE_DIR=""
RC=0
APT_CALLS=()
run_install_case() {
  local mock_fpr="$1"
  CASE_DIR="$(mktemp -d)"
  LIS_NODESOURCE_APT_DIR="$CASE_DIR"
  APT_CALLS=()
  APT_INSTALLED=0
  apt() { APT_CALLS+=("apt:$1"); return 0; }
  apt_install() {
    APT_CALLS+=("apt_install:$*")
    if [ "${1:-}" = "nodejs" ]; then APT_INSTALLED=1; fi
    return 0
  }
  need_cmd() {
    if [ "$1" = "node" ] && [ "$APT_INSTALLED" = "1" ]; then return 0; fi
    return 1
  }
  node() { printf 'v22.99.0\n'; }
  npm() { printf '10.9.0\n'; }
  curl() {
    local out=""
    while [ $# -gt 0 ]; do
      if [ "$1" = "-o" ]; then shift; out="$1"; fi
      shift
    done
    if [ -n "$out" ]; then printf 'fake nodesource key' >"$out"; fi
    return 0
  }
  gpg() {
    if [ "$1" = "--show-keys" ]; then
      printf 'fpr:::::::::%s:\n' "$mock_fpr"
    else
      cat
    fi
  }
  RC=0
  install_nodejs_22 || RC=$?
}

# Happy path: pinned fingerprint matches, repository is configured directly.
run_install_case "$NODESOURCE_GPG_FINGERPRINT"
[[ "$RC" == 0 ]]
list_file="$CASE_DIR/sources.list.d/nodesource.list"
keyring="$CASE_DIR/keyrings/nodesource.gpg"
[ -f "$list_file" ]
[ -s "$keyring" ]
[ "$(cat "$list_file")" = "deb [arch=amd64 signed-by=$keyring] https://deb.nodesource.com/node_22.x nodistro main" ]
[ "$(cat "$keyring")" = "fake nodesource key" ]
[ "${APT_CALLS[*]}" = "apt_install:ca-certificates curl gnupg apt:update apt_install:nodejs" ]
printf '%s\n' "${calls[@]}" | grep -q 'fingerprint verified'
rm -rf "$CASE_DIR"

# Fail closed: a mismatched fingerprint must abort before any APT change.
calls=()
run_install_case "0000000000000000000000000000000000000000"
[[ "$RC" == 1 ]]
[ ! -e "$CASE_DIR/sources.list.d/nodesource.list" ]
[ ! -e "$CASE_DIR/keyrings/nodesource.gpg" ]
[ "${APT_CALLS[*]}" = "apt_install:ca-certificates curl gnupg" ]
printf '%s\n' "${calls[@]}" | grep -q 'fingerprint mismatch'
printf '%s\n' "${calls[@]}" | grep -q 'refusing to trust the key'
rm -rf "$CASE_DIR"

printf 'Node.js installer tests passed\n'

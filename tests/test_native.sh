#!/usr/bin/env bash
# test_native.sh — Tests for lib/native.sh, the bridge to lis-tools.
# Run with: bash tests/test_native.sh

set -euo pipefail

TEST_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$TEST_SCRIPT_DIR")"
LIS_INSTALLER_LOG_LEVEL=error
source "$TEST_SCRIPT_DIR/native_stubs.sh"

# Use a throwaway checkout so the real build is untouched.
SCRIPT_DIR="$STUB_DIR/checkout"
TARGET_HOME="$STUB_DIR/home"
LIS_NATIVE_BIN="$SCRIPT_DIR/target/release/lis-tools"
mkdir -p "$SCRIPT_DIR/src" "$SCRIPT_DIR/target/release" "$TARGET_HOME"
touch "$SCRIPT_DIR/src/main.rs" "$SCRIPT_DIR/Cargo.toml" "$SCRIPT_DIR/Cargo.lock"

# Print a failure and stop.
# Parameters: $1 - message.
# Returns: never.
fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }

# Write a program that reports state and exits with a chosen status.
# Parameters: none.
# Returns: the write status.
fake_program() {
  printf '%s\n' '#!/bin/bash' 'printf "sudo\tstep one\napt-updated\t\n" >>"$LIS_NATIVE_REPORT"' \
    'exit "${2:-0}"' >"$LIS_NATIVE_BIN"
  chmod +x "$LIS_NATIVE_BIN"
}

# Without cargo on PATH, root gets the signed Ubuntu package first.
BARE="$STUB_DIR/bare"
mkdir "$BARE"
for tool in sh env find mktemp rm test cat bash chmod mkdir; do ln -s "$(type -P "$tool")" "$BARE/$tool"; done
ln -s "$STUB_DIR/id" "$BARE/id"
apt_install() {
  printf 'apt_install %s\n' "$*" >>"$STUB_CALLS"
  printf '#!/bin/bash\nprintf "cargo %%s\\n" "$*" >>"$STUB_CALLS"\n' >"$BARE/cargo"
  chmod +x "$BARE/cargo"
}
(PATH="$BARE"; lis_native_build) || fail "bootstrap without cargo failed"
grep -qx 'apt_install cargo' "$STUB_CALLS" || fail "cargo package was not installed"
grep -q '^cargo build .*--locked' "$STUB_CALLS" || fail "program was not built"

rm "$BARE/cargo"
if (PATH="$BARE"; STUB_UID=1000; export STUB_UID; lis_native_build) 2>/dev/null; then
  fail "missing cargo without root must fail"
fi

# A fresh program runs without cargo; its reports reach the installer.
fake_program
: >"$STUB_CALLS"
APT_UPDATED=0
status=0
lis_native step 5 || status=$?
[ "$status" -eq 5 ] || fail "status was $status, expected 5"
[ "$APT_UPDATED" -eq 1 ] || fail "apt refresh was not taken over"
[ "${SUDO_NOTES[*]}" = "step one" ] || fail "deferred step was not taken over"
[ ! -s "$STUB_CALLS" ] || fail "fresh program triggered a build"

# Newer sources make it stale.
touch -d '+1 minute' "$SCRIPT_DIR/src/main.rs"
! lis_native_is_fresh || fail "newer source was not noticed"
printf 'Native bridge tests passed\n'

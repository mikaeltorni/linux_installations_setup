#!/usr/bin/env bash
# app_case.sh — shared fixture for application installer tests.
# Source this after setting PROJECT_DIR.

source "$PROJECT_DIR/tests/native_stubs.sh"
LIS_INSTALLER_LOG_LEVEL=info
export FIXTURES="$SANDBOX_DIR/fixtures" MOCK_FPR=''
mkdir "$FIXTURES"
OUTPUT="$SANDBOX_DIR/output"
LIS_ETCHER_VERSION=latest
unset LIS_ALBERT_OBS_SERIES LIS_NODEJS_MAJOR

# Start a case with an empty APT root, fresh stubs and a signing key.
# Parameters: $1 - fingerprint gpg reports.
# Returns: zero.
start_case() {
  printf 'fingerprint=%s\n' "$1"
  MOCK_FPR="$1"
  APT_ROOT="$(mktemp -d "$SANDBOX_DIR/apt.XXXXXX")"
  LIS_APP_APT_DIR="$APT_ROOT"
  LIS_NODESOURCE_APT_DIR="$APT_ROOT"
  LIS_ALBERT_APT_DIR="$APT_ROOT"
  APT_UPDATED=0
  : >"$STUB_CALLS"
  : >"$OUTPUT"
  rm -f "$STUB_DIR"/{node,npm,gh,google-chrome,balena-etcher,lsb_release} "$FIXTURES"/*
  stub apt 'exit 0'
  stub dpkg 'echo amd64'
  # Serve the fixture named like the address, or key text.
  stub curl 'while [ $# -gt 0 ]; do
  case "$1" in -o) out="$2"; shift ;; https://*) name="${1##*/}" ;; esac
  shift
done
if [ -f "$FIXTURES/$name" ]; then cat "$FIXTURES/$name" >"$out"; else printf "key body" >"$out"; fi'
  stub gpg 'if [ "$1" != --show-keys ]; then exec cat; fi
printf "pub::\nfpr:::::::::%s:\nfpr:::::::::SUBKEY:\n" "$MOCK_FPR"'
  source "$PROJECT_DIR/lib/app_installer.sh"
  source "$PROJECT_DIR/lib/nodejs_installer.sh"
  hash -r
  printf '0\n'
}

# Run an installer and keep its output. Parameters: $@ - command. Returns: its status.
capture_run() { "$@" >"$OUTPUT" 2>&1 </dev/null; }

# Require a command to fail; "!" alone would not stop a case.
# Parameters: $@ - command.
# Returns: zero when it fails.
refute() { if "$@"; then return 1; fi; }

# Search the recorded calls. Parameters: $1 - extended pattern. Returns: match status.
called() { grep -qE -- "$1" "$STUB_CALLS"; }

# Search the captured output. Parameters: $1 - fixed text. Returns: match status.
said() { grep -qF -- "$1" "$OUTPUT"; }

# Test that the APT root holds no file. Parameters: none. Returns: zero when empty.
apt_root_is_clean() { [ -z "$(find "$APT_ROOT" -type f)" ]; }

# Run each case in its own shell and count failures.
# Parameters: $@ - case functions.
# Returns: zero when all pass.
run_cases() {
  local name status failed=0
  for name in "$@"; do
    # A case tested by "if" would ignore set -e.
    set +e
    (
      trap - EXIT
      set -eE
      trap 'echo "failed: $BASH_COMMAND" >&2' ERR
      "$name"
    ) >"$SANDBOX_DIR/case" 2>&1
    status=$?
    set -e
    if [ "$status" -eq 0 ]; then
      printf '  %s... PASS\n' "$name"
    else
      printf '  %s... FAIL\n' "$name"
      cat "$SANDBOX_DIR/case" "$OUTPUT"
      failed=$((failed + 1))
    fi
  done
  printf 'Results: %s of %s failed\n' "$failed" "$#"
  [ "$failed" -eq 0 ]
}

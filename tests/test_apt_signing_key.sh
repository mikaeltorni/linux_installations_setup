#!/usr/bin/env bash
# Focused tests for lib/apt_signing_key.sh failure paths and curl options.
# The installer suites cover verified and mismatched keys end to end.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/lib/apt_signing_key.sh"

PIN="1111111111111111111111111111111111111111"
WORK="$(mktemp -d)"
trap 'rm -rf -- "$WORK"' EXIT
export TMPDIR="$WORK/tmp"
mkdir "$TMPDIR"
CURL_STATUS=0
DEARMOR_STATUS=0
MOCK_FPR="$PIN"
logs=()

# log - Record installer messages.
# Parameters: $@ - level and message.
# Returns: zero.
log() { printf 'parameters=%s\n' "$*" >&2; logs+=("$*"); printf '0\n' >&2; }

# curl - Write a fake key to the -o target and record the arguments.
# Parameters: $@ - curl arguments ending in the destination.
# Returns: CURL_STATUS.
curl() {
  printf 'parameters=%s\n' "$*" >&2
  CURL_ARGS="$*"
  printf 'fake key' >"${!#}"
  printf '%s\n' "$CURL_STATUS" >&2
  return "$CURL_STATUS"
}

# gpg - Report MOCK_FPR for --show-keys, otherwise copy stdin.
# Parameters: $@ - gpg arguments.
# Returns: zero for --show-keys, otherwise DEARMOR_STATUS.
gpg() {
  printf 'parameters=%s\n' "$*" >&2
  if [ "$1" = "--show-keys" ]; then
    printf 'fpr:::::::::%s:\n' "$MOCK_FPR"
    printf '0\n' >&2
    return 0
  fi
  cat
  printf '%s\n' "$DEARMOR_STATUS" >&2
  return "$DEARMOR_STATUS"
}

# expect_refusal - Require a failed install that leaves no keyring or temp file.
# Parameters: $1 - expected log text; $2 - pinned fingerprint.
# Returns: zero when refused cleanly; exits the test otherwise.
expect_refusal() {
  printf 'parameters=%s\n' "$*" >&2
  logs=()
  ! install_pinned_apt_key "Test key" https://example.invalid/key "$2" \
    "$WORK/apt" "$WORK/apt/keyrings/test.gpg" || { echo "accepted: $1" >&2; exit 1; }
  [[ "${logs[*]}" == *"$1"* ]] || { echo "missing log: $1" >&2; exit 1; }
  [ ! -e "$WORK/apt/keyrings/test.gpg" ] || { echo "keyring left: $1" >&2; exit 1; }
  [ -z "$(ls -A "$TMPDIR")" ] || { echo "temporary files left: $1" >&2; exit 1; }
  printf '0\n' >&2
}

CURL_STATUS=22
expect_refusal "Failed to download the Test key" "$PIN"
CURL_STATUS=0
MOCK_FPR=""
expect_refusal "fingerprint mismatch" "$PIN"
expect_refusal "fingerprint mismatch" ""
[ ! -e "$WORK/apt" ] || { echo "APT root changed before verification" >&2; exit 1; }
MOCK_FPR="$PIN"
DEARMOR_STATUS=1
expect_refusal "Failed to dearmor" "$PIN"
DEARMOR_STATUS=0

install_pinned_apt_key "Test key" https://example.invalid/key "$PIN" \
  "$WORK/apt" "$WORK/apt/keyrings/test.gpg" --max-time 300
[ "$(cat "$WORK/apt/keyrings/test.gpg")" = "fake key" ]
[ "$(stat -c %a "$WORK/apt/keyrings/test.gpg")" = 644 ]
[ -d "$WORK/apt/sources.list.d" ]
[[ "$CURL_ARGS" == *"--max-time 300"* ]]
[ -z "$(ls -A "$TMPDIR")" ]
echo "APT signing-key tests passed"

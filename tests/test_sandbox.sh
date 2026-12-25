#!/usr/bin/env bash
# test_sandbox.sh — Prove that tests cannot reach the host.
# Run with: bash tests/test_sandbox.sh
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
real_home="$HOME"
source "$PROJECT_DIR/tests/sandbox.sh"

[[ ":$PATH:" != *:/usr/* && ":$PATH:" != *:/bin:* && ":$PATH:" != *:/sbin:* ]]
[ "$HOME" != "$real_home" ]
[ "$(getent passwd anyone | cut -d: -f6)" = "$HOME" ]
[ -z "${DBUS_SESSION_BUS_ADDRESS:-}${DISPLAY:-}" ]
for tool in apt sudo pkexec systemctl snap curl; do
  status=0
  "$tool" anything || status=$?
  [ "$status" -eq 97 ] || { echo "FAIL: $tool returned $status" >&2; exit 1; }
done
# A command nobody stubbed must be missing, also for child processes.
rm "$STUB_DIR/systemctl"
hash -r
if bash -c 'command -v systemctl' || command -v reboot; then
  echo "FAIL: an unstubbed command was found" >&2
  exit 1
fi
printf 'Sandbox tests passed\n'

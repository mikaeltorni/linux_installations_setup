#!/usr/bin/env bash
# Verify the native Codex prerequisites on a disposable Ubuntu guest.
set -euo pipefail
cd "$(dirname "$0")/.."
sudo env INSTALLER_NO_REBOOT=1 bash install.sh --select build_tools
for tool in make cmake pkg-config; do
  "$tool" --version
done

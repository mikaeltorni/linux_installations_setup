#!/usr/bin/env bash
# Verify the native Codex prerequisites on a disposable Ubuntu guest.
set -euo pipefail
cd "$(dirname "$0")/.."
marker=$(mktemp)
trap 'rm -f "$marker"' EXIT
sudo env INSTALLER_NO_REBOOT=1 bash install.sh --select build_tools
for tool in make cmake pkg-config; do
  "$tool" --version
done
[[ /var/lib/mt-stack/receipts/linux_installations_setup/build_tools -nt "$marker" ]]
[[ ! "$HOME/.local/state/isc/receipts/linux_installations_setup/build_tools" -nt "$marker" ]]
pkg-config --modversion openssl

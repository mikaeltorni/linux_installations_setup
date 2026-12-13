#!/usr/bin/env bash
# Run only on a disposable Ubuntu live ISO after the base prerequisites.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $(findmnt -no FSTYPE /) == overlay && $(findmnt -no FSTYPE /rofs) == squashfs ]]
[[ -e /cdrom/casper/filesystem.size && ! -e /boot/grub/grub.cfg ]]
output=$(sudo env INSTALLER_NO_REBOOT=1 bash install.sh --select bluetooth_kernel_fix 2>&1) || {
  printf '%s\n' "$output" >&2
  exit 1
}
grep -F 'Skipping Bluetooth kernel selection on Ubuntu live media' <<<"$output"
[[ ! -e /boot/grub/grub.cfg && ! -e /boot/grub/grubenv ]]

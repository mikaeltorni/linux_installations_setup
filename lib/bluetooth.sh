#!/usr/bin/env bash
# bluetooth.sh — settings and detection for the opt-in Bluetooth kernel fix.
#
# The author's MediaTek MT7922 adapter exposes Bluetooth correctly on the
# installed 6.17.0-40-generic kernel, while the current kernel does not. This
# component only prepares the next boot; it never reboots the machine.

LIS_BLUETOOTH_KERNEL_VERSION="${LIS_BLUETOOTH_KERNEL_VERSION:-6.17.0-40-generic}"
LIS_BLUETOOTH_GRUB_CONFIG="${LIS_BLUETOOTH_GRUB_CONFIG:-/etc/default/grub}"
LIS_BLUETOOTH_GRUB_CFG="${LIS_BLUETOOTH_GRUB_CFG:-/boot/grub/grub.cfg}"
LIS_BLUETOOTH_GRUB_ENV="${LIS_BLUETOOTH_GRUB_ENV:-/boot/grub/grubenv}"

# Test whether the next boot already selects the requested kernel.
# Parameters: none.
# Returns: zero when grubenv names the ID of that kernel's menu entry.
bluetooth_kernel_boot_configured() {
  local next_entry menu_line
  need_cmd grub-editenv || return 1
  [ -r "$LIS_BLUETOOTH_GRUB_CFG" ] || return 1
  next_entry="$(grub-editenv "$LIS_BLUETOOTH_GRUB_ENV" list 2>/dev/null |
    sed -n 's/^next_entry=//p')"
  [ -n "$next_entry" ] || return 1
  menu_line="$(grep -m 1 -F "menuentry 'Ubuntu, with Linux ${LIS_BLUETOOTH_KERNEL_VERSION}'" \
    "$LIS_BLUETOOTH_GRUB_CFG")" || return 1
  [[ "$menu_line" == *menuentry_id_option*"'$next_entry'"* ]]
}

# Back up GRUB defaults and select the kernel for the next boot. The shared
# safe-system-action wrapper remains the only reboot path.
# Parameters: none.
# Returns: zero on success, on live media or when deferred, else non-zero.
configure_bluetooth_kernel_boot() {
  lis_native configure-bluetooth "$LIS_BLUETOOTH_KERNEL_VERSION" "$LIS_BLUETOOTH_GRUB_CONFIG" \
    "${LIS_BLUETOOTH_GRUB_BACKUP_DIR:-$(dirname "$LIS_BLUETOOTH_GRUB_CONFIG")}" \
    "$LIS_BLUETOOTH_GRUB_CFG" "$LIS_BLUETOOTH_GRUB_ENV"
}

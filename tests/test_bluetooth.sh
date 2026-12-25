#!/usr/bin/env bash
# test_bluetooth.sh — Tests for the opt-in Bluetooth kernel/GRUB fix.
# Run with: bash tests/test_bluetooth.sh

set -euo pipefail

TEST_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$TEST_SCRIPT_DIR")"
source "$TEST_SCRIPT_DIR/native_stubs.sh"
FIXTURE_DIR="$SANDBOX_DIR/fixture"
mkdir "$FIXTURE_DIR"
LIS_INSTALLER_LOG_LEVEL=error

export LIS_BLUETOOTH_KERNEL_VERSION="6.17.0-40-generic"
export LIS_BLUETOOTH_GRUB_CONFIG="$FIXTURE_DIR/grub"
export LIS_BLUETOOTH_GRUB_CFG="$FIXTURE_DIR/grub.cfg"
export LIS_BLUETOOTH_GRUB_ENV="$FIXTURE_DIR/grubenv"
export LIS_BLUETOOTH_GRUB_BACKUP_DIR="$FIXTURE_DIR"

source "$PROJECT_DIR/lib/bluetooth.sh"

printf '%s\n' 'GRUB_DEFAULT=0' > "$LIS_BLUETOOTH_GRUB_CONFIG"
printf '%s\n' \
  "menuentry 'Ubuntu, with Linux 6.17.0-40-generic' --class ubuntu \$menuentry_id_option 'gnulinux-6.17.0-40-generic-advanced-test' {" \
  > "$LIS_BLUETOOTH_GRUB_CFG"
: > "$LIS_BLUETOOTH_GRUB_ENV"

stub grub-editenv '[ "$2" = list ] && cat "$1"'
stub grub-reboot 'printf "next_entry=%s\n" "$1" >"$LIS_BLUETOOTH_GRUB_ENV"'

run_tests() {
  local passed=0 failed=0 total=0

  check() {
    local description="$1"
    shift
    ((total++)) || true
    echo -n "  $description... "
    if "$@"; then
      echo "PASS"
      ((passed++)) || true
    else
      echo "FAIL"
      ((failed++)) || true
    fi
  }

  # Parameters: none. Returns: zero when a missing menu entry changes nothing.
  refuses_missing_kernel_entry() {
    ! LIS_BLUETOOTH_KERNEL_VERSION=1.2.3-missing configure_bluetooth_kernel_boot || return 1
    [ ! -s "$LIS_BLUETOOTH_GRUB_ENV" ] && [ "$(count_backups)" -eq 0 ]
  }

  # Parameters: none. Returns: zero, printing the number of GRUB backups.
  count_backups() {
    find "$FIXTURE_DIR" -maxdepth 1 -type f -name 'grub.backup.*' | wc -l
  }

  # Parameters: none. Returns: zero when reruns share one backup and changed
  # defaults get a second one.
  backs_up_grub_config_once() {
    configure_bluetooth_kernel_boot && configure_bluetooth_kernel_boot || return 1
    [ "$(count_backups)" -eq 1 ] || return 1
    cmp -s "$LIS_BLUETOOTH_GRUB_CONFIG" "$FIXTURE_DIR"/grub.backup.* || return 1
    printf '%s\n' 'GRUB_DEFAULT=saved' >"$LIS_BLUETOOTH_GRUB_CONFIG"
    configure_bluetooth_kernel_boot && configure_bluetooth_kernel_boot || return 1
    [ "$(count_backups)" -eq 2 ]
  }

  selects_next_boot_without_rebooting() {
    : >"$LIS_BLUETOOTH_GRUB_ENV"
    ! bluetooth_kernel_boot_configured || return 1
    configure_bluetooth_kernel_boot || return 1
    [ "$(sed -n 's/^next_entry=//p' "$LIS_BLUETOOTH_GRUB_ENV")" = "gnulinux-6.17.0-40-generic-advanced-test" ]
    [ -f "$LIS_BLUETOOTH_GRUB_CONFIG" ]
    bluetooth_kernel_boot_configured
  }

  defers_grub_fix_when_not_root() {
    (
      export STUB_UID=1000
      before="$(cat "$LIS_BLUETOOTH_GRUB_ENV" 2>/dev/null || true)"
      configure_bluetooth_kernel_boot
      after="$(cat "$LIS_BLUETOOTH_GRUB_ENV" 2>/dev/null || true)"
      [ "$before" = "$after" ] || exit 1
      [ "${#SUDO_NOTES[@]}" -eq 1 ] || exit 1
      case "${SUDO_NOTES[0]}" in *"grub-reboot"*) ;; *) exit 1 ;; esac
    )
  }

  check "refuses a kernel without a menu entry" refuses_missing_kernel_entry
  check "backs up the GRUB defaults once per distinct content" backs_up_grub_config_once
  check "selects the next GRUB boot without rebooting" selects_next_boot_without_rebooting
  check "defers the GRUB fix with note_sudo_required when not root" defers_grub_fix_when_not_root

  echo
  echo "Bluetooth tests: $passed passed, $failed failed ($total total)"
  [ "$failed" -eq 0 ]
}

run_tests

#!/usr/bin/env bash
# albert_installer.sh — Albert launcher installation. Login startup is owned by
# the master [S] selection and linux_configuration_setup.

# Install Albert and enable its Applications provider as the desktop user.
# Parameters: none. LIS_ALBERT_APT_DIR can override the APT configuration root.
# Returns: zero with the result in the log; non-zero when lis-tools is unavailable.
install_albert() {
  lis_native_build || return 1
  lis_native install-albert "${LIS_ALBERT_APT_DIR:-/etc/apt}" || return 0
  msg "Enabling Albert Applications provider"
  run_as_target "$LIS_NATIVE_BIN" enable-albert-applications \
    "$TARGET_HOME/.config/albert/config" || true
  msg "Albert launcher installed"
}

#!/usr/bin/env bash
# test_albert_installer.sh — Albert repository and Applications provider.
# Run with: bash tests/test_albert_installer.sh
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$PROJECT_DIR/tests/app_case.sh"

# Published primary key. A changed pin in src/ must be a deliberate change here.
ALBERT_PIN=A4B83CD05FDF5C5178482D4A1488EB46E192A257
WRONG_PIN=0000000000000000000000000000000000000000

# Cases take no parameters and return zero when the behavior holds.

albert_is_installed_and_configured() {
  local config="$HOME/.config/albert/config"
  start_case "$ALBERT_PIN"
  stub lsb_release 'if [ "$1" = -cs ]; then echo noble; else echo 24.04; fi'
  mkdir -p "$APT_ROOT/trusted.gpg.d" "${config%/*}"
  : >"$APT_ROOT/trusted.gpg.d/home_manuelschneid3r.gpg"
  printf '%s\n' '[General]' 'telemetry=false' '[applications]' 'enabled=false' >"$config"
  capture_run install_albert
  said 'Albert launcher installed'
  grep -qF "deb [signed-by=$APT_ROOT/keyrings/home_manuelschneid3r.gpg] https://download.opensuse.org/repositories/home:/manuelschneid3r/xUbuntu_24.04/ /" \
    "$APT_ROOT"/sources.list.d/*manuelschneid3r.list
  # The legacy keyring would trust the key for every repository.
  [ ! -e "$APT_ROOT/trusted.gpg.d/home_manuelschneid3r.gpg" ]
  [ "$(cat "$config")" = $'[General]\ntelemetry=false\n[applications]\nenabled=true' ]
  [ ! -e "$HOME/.config/autostart" ]
}

albert_failures_leave_no_source() {
  export LIS_ALBERT_OBS_SERIES=xUbuntu_25.04
  start_case "$WRONG_PIN"
  capture_run install_albert
  said 'xUbuntu_25.04'
  said 'fingerprint mismatch'
  apt_root_is_clean
  refute called '^apt'
  start_case "$ALBERT_PIN"
  stub apt '[ "$1" = update ]'
  capture_run install_albert
  said 'Failed to install albert'
  refute said 'Albert launcher installed'
  apt_root_is_clean
}

albert_skips_unknown_releases() {
  start_case "$ALBERT_PIN"
  stub lsb_release 'if [ "$1" = -cs ]; then echo plucky; else echo 25.04; fi'
  capture_run install_albert
  said 'Could not detect Ubuntu codename'
  refute called '^(apt|curl)'
  apt_root_is_clean
}

run_cases albert_is_installed_and_configured albert_failures_leave_no_source \
  albert_skips_unknown_releases

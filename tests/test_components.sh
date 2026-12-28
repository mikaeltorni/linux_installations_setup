#!/usr/bin/env bash
# test_components.sh — Tests for the modular component manifest.
#
# Guards that every user-visible feature is exposed as an independently
# selectable component with an explicit default state, that each component maps to a defined
# install function, and that the per-feature package groups together reproduce
# the full APT_BASE_PACKAGES set (so a clean install installs everything unless
# the user deselects a feature).
#
# Run with: bash tests/test_components.sh

set -euo pipefail

TEST_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$TEST_SCRIPT_DIR")"
source "$PROJECT_DIR/tests/sandbox.sh"

# Load install.sh's package/snap arrays and the component manifest in a
# subshell with stubbed helpers (no system changes).
load_env() {
  cd "$PROJECT_DIR"
  SCRIPT_DIR="$PROJECT_DIR"
  source lib/logging.sh
  msg() { :; }
  need_cmd() { command -v "$1" >/dev/null 2>&1; }
  run_as_target() { "$@"; }
  ensure_root() { :; }
  ensure_session_bus() { :; }
  nvidia_gpu_detected() { return 1; }
  # Extract just the APT_*/SNAP_* array declarations from install.sh. Capture
  # starts at an array assignment and ends at the line carrying its closing
  # ")" — handles both single-line and multi-line array literals.
  eval "$(awk '/^(APT|SNAP)_[A-Z0-9_]*=\(/{p=1} p{print} /\)/{if(p)p=0}' install.sh)"
  source lib/hardware.sh
  source lib/apt_helpers.sh
  source lib/system_services.sh
  source lib/nodejs_installer.sh
  source lib/bluetooth.sh
  source lib/inotify_limits.sh
  source installer/components.sh
}

# every_component_default_state_is_explicit - scenario check for the component manifest contract.
# Parameters: none.
# Returns: zero on success, non-zero on failure.
every_component_default_state_is_explicit() {
  ( load_env
    for entry in "${ISC_COMPONENTS[@]}"; do
      IFS='|' read -r _id _label default _fn <<< "$entry"
      [ "$default" = "on" ] || [ "$default" = "off" ] || exit 1
    done
  )
}

# every_component_function_defined - scenario check for the component manifest contract.
# Parameters: none.
# Returns: zero on success, non-zero on failure.
every_component_function_defined() {
  ( load_env
    for entry in "${ISC_COMPONENTS[@]}"; do
      local _id _label _default fn
      IFS='|' read -r _id _label _default fn _ <<<"$entry"
      declare -F "$fn" >/dev/null 2>&1 || exit 1
    done
  )
}

# groups_cover_base_packages - scenario check for the component manifest contract.
# Parameters: none.
# Returns: zero on success, non-zero on failure.
groups_cover_base_packages() {
  # Compare feature package groups with the compatibility aggregate.
  # Parameters: none.
  # Returns: the equality check status (zero when both package sets match).
  printf '%s\n' 'parameters=none'
  local result
  ( load_env
    local union=(
      "${APT_GIT[@]}" "${APT_CURL[@]}" "${APT_GPG[@]}" "${APT_JQ[@]}"
      "${APT_7ZIP[@]}" "${APT_GNOME_TOOLING[@]}" "${APT_BUILD_TOOLS[@]}"
      "${APT_TERMINAL[@]}" "${APT_PYTHON[@]}" "${APT_DESKTOP_UTILS[@]}"
      "${APT_AUDIO_SPEECH[@]}" "${APT_VLC[@]}" "${APT_OBS[@]}"
      "${APT_EASYEFFECTS[@]}" "${APT_BAOBAB[@]}" "${APT_REMOTE_DESKTOP[@]}"
      "${APT_TMUX[@]}" "${APT_VIRTUALIZATION[@]}" "${APT_GPARTED[@]}"
    )
    local a b
    a="$(printf '%s\n' "${union[@]}" | sort)"
    b="$(printf '%s\n' "${APT_BASE_PACKAGES[@]}" | sort)"
    [ "$a" = "$b" ]
  )
  result=$?
  printf '%s\n' "$result"
  return "$result"
}

# feature_components_present - scenario check for the component manifest contract.
# Parameters: none.
# Returns: zero on success, non-zero on failure.
feature_components_present() {
  printf 'parameters=none\n' >&2
  local result
  ( load_env
    local ids
    ids="$(printf '%s\n' "${ISC_COMPONENTS[@]}" | cut -d'|' -f1)"
    for want in git curl gpg jq p7zip vlc obs easyeffects \
                virtualization remote_desktop tmux \
                snap_gitkraken snap_spotify snap_discord chrome etcher smartgit \
                gh_cli github_login albert baobab essential_drivers bluetooth_kernel_fix \
                nvidia inotify_limits; do
      grep -qx "$want" <<< "$ids" || exit 1
    done
    ! grep -Eq '^(core_utils|multimedia)$' <<<"$ids"
  )
  result=$?
  printf '%s\n' "$result" >&2
  return "$result"
}

# essential_driver_component_is_opt_in_and_complete - scenario check for the component manifest contract.
# Parameters: none.
# Returns: zero on success, non-zero on failure.
essential_driver_component_is_opt_in_and_complete() {
  ( load_env
    local entry actual
    entry="$(printf '%s\n' "${ISC_COMPONENTS[@]}" | awk -F'|' '$1 == "essential_drivers"')"
    [ "$entry" = "essential_drivers|Essential hardware drivers (Linux firmware + Bluetooth)|off|lis_install_essential_drivers|detect_essential_drivers||Drivers & hardware" ] || exit 1
    printf '%s\n' "${APT_ESSENTIAL_DRIVERS[@]}" | grep -qx linux-firmware
    printf '%s\n' "${APT_ESSENTIAL_DRIVERS[@]}" | grep -qx bluez
    apt_install() { printf '%s\n' "$*"; }
    actual="$(lis_install_essential_drivers)"
    [ "$actual" = "linux-firmware bluez" ] || exit 1
    declare -F detect_essential_drivers >/dev/null 2>&1
  )
}

# bluetooth_kernel_fix_component_is_opt_in_and_depends_on_essential_drivers - scenario check for the component manifest contract.
# Parameters: none.
# Returns: zero on success, non-zero on failure.
bluetooth_kernel_fix_component_is_opt_in_and_depends_on_essential_drivers() {
  ( load_env
    local entry
    entry="$(printf '%s\n' "${ISC_COMPONENTS[@]}" | awk -F'|' '$1 == "bluetooth_kernel_fix"')"
    [ "$entry" = "bluetooth_kernel_fix|Bluetooth MT7922 kernel fix (author's system; selects 6.17.0-40)|off|lis_configure_bluetooth_kernel_boot|detect_bluetooth_kernel_boot||Drivers & hardware|essential_drivers" ] || exit 1
    declare -F lis_configure_bluetooth_kernel_boot >/dev/null 2>&1 || exit 1
    declare -F detect_bluetooth_kernel_boot >/dev/null 2>&1 || exit 1
    [ "${LIS_BLUETOOTH_KERNEL_VERSION:-6.17.0-40-generic}" = "6.17.0-40-generic" ]
  )
}

# discrete_components_install_one_package_each - scenario check for the component manifest contract.
# Parameters: none.
# Returns: zero on success, non-zero on failure.
discrete_components_install_one_package_each() {
  ( load_env
    local entry id fn expected actual
    for entry in \
      'git|git' 'curl|curl' 'gpg|gpg' 'jq|jq' 'p7zip|p7zip-full' \
      'vlc|vlc' 'obs|obs-studio' 'easyeffects|easyeffects' 'baobab|baobab'; do
      IFS='|' read -r id expected <<<"$entry"
      fn="$(printf '%s\n' "${ISC_COMPONENTS[@]}" | awk -F'|' -v id="$id" '$1 == id { print $4 }')"
      apt_install() { printf '%s\n' "$*"; }
      actual="$($fn)"
      [ "$actual" = "$expected" ] || exit 1
    done
  )
}

# keyring_hidden_dependency - scenario check for the component manifest contract.
# Parameters: none.
# Returns: zero on success, non-zero on failure.
keyring_hidden_dependency() {
  ( load_env
    local ids
    ids="$(printf '%s\n' "${ISC_COMPONENTS[@]}" | cut -d'|' -f1)"
    ! grep -qx keyring <<< "$ids" || exit 1
    printf '%s\n' "${APT_PYTHON[@]}" | grep -qx gnome-keyring
    printf '%s\n' "${APT_PYTHON[@]}" | grep -qx gir1.2-secret-1
    printf '%s\n' "${APT_PYTHON[@]}" | grep -qx dbus-daemon
  )
}

# nodejs_22_component_contract - scenario check for the component manifest contract.
# Parameters: none.
# Returns: zero on success, non-zero on failure.
nodejs_22_component_contract() {
  ( load_env
    printf '%s\n' "${ISC_COMPONENTS[@]}" |
      grep -q '^nodejs|Node.js 22 runtime (includes npm)|on|install_nodejs_22|detect_nodejs_22||Core CLI utilities$' || exit 1
    declare -F install_nodejs_22 >/dev/null || exit 1
    declare -F detect_nodejs_22 >/dev/null || exit 1
  )
}

# baobab_default_install_and_favorite_contract - scenario check for the component manifest contract.
# Parameters: none.
# Returns: zero on success, non-zero on failure.
baobab_default_install_and_favorite_contract() {
  ( load_env
    local row
    row="$(printf '%s\n' "${ISC_COMPONENTS[@]}" | awk -F'|' '$1 == "baobab"')"
    [ "$row" = "baobab|Baobab disk usage analyzer|on|lis_install_baobab|detect_baobab||Desktop applications" ] || exit 1
    printf '%s\n' "${APT_BASE_PACKAGES[@]}" | grep -qx baobab || exit 1
    source "$PROJECT_DIR/lib/lifecycle.sh"
    lis_pkgs_installed() { printf '%s\n' "$*"; }
    [ "$(detect_baobab)" = "baobab" ] || exit 1
    grep -qx $'baobab\torg.gnome.baobab.desktop\ton' <<<"$(lis_list_favorite_components)" || exit 1
    grep -qx $'baobab\torg.gnome.baobab.desktop\toff\t0' <<<"$(lis_list_startup_components)"
  )
}

# startup_metadata_covers_installed_desktop_apps - scenario check for the component manifest contract.
# Parameters: none.
# Returns: zero on success, non-zero on failure.
startup_metadata_covers_installed_desktop_apps() {
  printf 'parameters=none\n' >&2
  local result
  ( load_env
    local output ids
    output="$(lis_list_startup_components)"
    ids="$(cut -f1 <<<"$output")"
    for want in terminal vlc obs easyeffects remote_desktop chrome etcher \
                snap_gitkraken snap_spotify snap_discord smartgit albert nvidia \
                baobab virtualization; do
      grep -qx "$want" <<<"$ids" || exit 1
    done
    grep -qx $'vlc\tvlc.desktop\toff\t0' <<<"$output"
    grep -qx $'obs\tcom.obsproject.Studio.desktop\toff\t0' <<<"$output"
    grep -qx $'easyeffects\tcom.github.wwmm.easyeffects.desktop|org.gnome.EasyEffects.desktop\ton\t0' <<<"$output"
    grep -qx $'snap_spotify\tspotify.desktop|spotify_spotify.desktop\ton\t1' <<<"$output"
    grep -qx $'snap_discord\tdiscord.desktop|discord_discord.desktop\ton\t1' <<<"$output"
    grep -qx $'chrome\tgoogle-chrome.desktop|com.google.Chrome.desktop\toff\t0' <<<"$output"
    grep -qx $'smartgit\tsmartgit.desktop\ton\t0' <<<"$output"
    grep -qx $'baobab\torg.gnome.baobab.desktop\toff\t0' <<<"$output"
  )
  result=$?
  printf '%s\n' "$result" >&2
  return "$result"
}

# desktop_application_components_are_startup_capable - scenario check for the component manifest contract.
# Parameters: none.
# Returns: zero on success, non-zero on failure.
desktop_application_components_are_startup_capable() {
  ( load_env
    local startup_ids id label default fn detect uninstall section
    startup_ids="$(lis_list_startup_components | cut -f1)"
    for entry in "${ISC_COMPONENTS[@]}"; do
      IFS='|' read -r id label default fn detect uninstall section _ <<<"$entry"
      [ "$section" = "Desktop applications" ] || continue
      grep -qx "$id" <<<"$startup_ids" || exit 1
    done
  )
}

# desktop_application_components_are_favorite_capable - scenario check for the component manifest contract.
# Parameters: none.
# Returns: zero on success, non-zero on failure.
desktop_application_components_are_favorite_capable() {
  # Every "Desktop applications" component must be pinnable as a dock
  # favourite from the master menu — no hand-maintained exclusions (the old
  # split lists silently dropped vlc, etcher, and albert from favourites).
  ( load_env
    local favorite_ids id label default fn detect uninstall section
    favorite_ids="$(lis_list_favorite_components | cut -f1)"
    for entry in "${ISC_COMPONENTS[@]}"; do
      IFS='|' read -r id label default fn detect uninstall section _ <<<"$entry"
      [ "$section" = "Desktop applications" ] || continue
      grep -qx "$id" <<<"$favorite_ids" || exit 1
    done
  )
}

# favorite_and_startup_lists_share_desktop_metadata - scenario check for the component manifest contract.
# Parameters: none.
# Returns: zero on success, non-zero on failure.
favorite_and_startup_lists_share_desktop_metadata() {
  # Both action lists are derived from LIS_DESKTOP_APPS, so an app can never
  # again be eligible for one action but not the other, and the .desktop
  # candidates can never drift apart between the two lists.
  ( load_env
    local fav_row start_row id fav_desktops start_desktops _default
    while IFS=$'\t' read -r id fav_desktops _default; do
      start_row="$(lis_list_startup_components | awk -F'\t' -v id="$id" '$1 == id')"
      [ -n "$start_row" ] || exit 1
      start_desktops="$(cut -f2 <<<"$start_row")"
      [ "${fav_desktops//,/|}" = "$start_desktops" ] || exit 1
    done < <(lis_list_favorite_components)
  )
}

# favorite_defaults_preserve_existing_dock — Check public install-selection
# defaults and preserve the existing dock entries for unrelated apps.
# Parameters: none. Returns: zero when the public defaults match expectations.
favorite_defaults_preserve_existing_dock() {
  printf 'parameters=none\n'
  local result
  (
    local favorites components startup
    favorites="$(bash "$PROJECT_DIR/install.sh" --list-favorite-components)"
    components="$(bash "$PROJECT_DIR/install.sh" --list-components)"
    startup="$(bash "$PROJECT_DIR/install.sh" --list-startup-components)"
    grep -qx $'vlc\tvlc.desktop\toff' <<<"$favorites" || exit 1
    grep -qx $'etcher\tbalena-etcher.desktop,balenaEtcher.desktop\toff' <<<"$favorites" || exit 1
    grep -qx $'albert\talbert.desktop\toff' <<<"$favorites" || exit 1
    grep -qx $'terminal\tkitty.desktop\ton' <<<"$favorites" || exit 1
    grep -qx $'chrome\tgoogle-chrome.desktop,com.google.Chrome.desktop\ton' <<<"$favorites" || exit 1
    grep -qx $'snap_spotify\tspotify.desktop,spotify_spotify.desktop\toff' <<<"$favorites" || exit 1
    grep -qx $'snap_discord\tdiscord.desktop,discord_discord.desktop\toff' <<<"$favorites" || exit 1
    grep -qx $'snap_spotify\tSpotify (snap)\ton\tDesktop applications' <<<"$components" || exit 1
    grep -qx $'snap_discord\tDiscord (snap)\ton\tDesktop applications' <<<"$components" || exit 1
    grep -qx $'snap_spotify\tspotify.desktop|spotify_spotify.desktop\ton\t1' <<<"$startup" || exit 1
    grep -qx $'snap_discord\tdiscord.desktop|discord_discord.desktop\ton\t1' <<<"$startup" || exit 1
    grep -qx $'smartgit\tsmartgit.desktop\ton' <<<"$favorites" || exit 1
    grep -qx $'baobab\torg.gnome.baobab.desktop\ton' <<<"$favorites"
  )
  result=$?
  printf '%s\n' "$result"
  return "$result"
}

# startup_monitor_defaults_pin_media_apps_to_monitor_one - scenario check for the component manifest contract.
# Parameters: none.
# Returns: zero on success, non-zero on failure.
startup_monitor_defaults_pin_media_apps_to_monitor_one() {
  # The [m] master action reads its clean-install defaults from the fourth
  # startup column: Spotify and Discord open on display 1, everything else
  # stays unpinned (0) and keeps following the session's own placement.
  ( load_env
    local output id _desktops _startup monitor
    output="$(lis_list_startup_components)"
    while IFS=$'\t' read -r id _desktops _startup monitor; do
      [ -n "$monitor" ] || exit 1
      case "$id" in
        snap_spotify|snap_discord) [ "$monitor" = "1" ] || exit 1 ;;
        *) [ "$monitor" = "0" ] || exit 1 ;;
      esac
    done <<<"$output"
  )
}

# component_sections_are_contiguous - scenario check for the component manifest contract.
# Parameters: none.
# Returns: zero on success, non-zero on failure.
component_sections_are_contiguous() {
  ( load_env
    local entry section previous="" closed="" _id _label _default _fn _detect _uninstall
    for entry in "${ISC_COMPONENTS[@]}"; do
      IFS='|' read -r _id _label _default _fn _detect _uninstall section _ <<<"$entry"
      [ -n "$section" ] || exit 1
      if [ "$section" != "$previous" ]; then
        grep -Fxq "$section" <<<"$closed" && exit 1
        [ -n "$previous" ] && closed="${closed}${closed:+$'\n'}${previous}"
        previous="$section"
      fi
    done
  )
}

# application_installers_do_not_bypass_startup_selection - scenario check for the component manifest contract.
# Parameters: none.
# Returns: zero on success, non-zero on failure.
application_installers_do_not_bypass_startup_selection() {
  # The master [S] selector and linux_configuration_setup are the only
  # authority allowed to create per-application login launchers. Package
  # installers must not write ~/.config/autostart directly.
  ! grep -R -n -E '\.config/autostart|X-GNOME-Autostart-enabled' \
    "$PROJECT_DIR/lib" --include='*.sh'
}

# root_gate_records_non_root_deferral - scenario check for the component manifest contract.
# Parameters: none.
# Returns: zero on success, non-zero on failure.
root_gate_records_non_root_deferral() {
  # lis_require_root must defer (not run) when not root and record the step
  # via note_sudo_required so the final SUDO_REQUIRED_STEPS report lists it.
  ( load_env
    SUDO_NOTES=()
    note_sudo_required() { SUDO_NOTES+=("$1"); }
    if [ "$(id -u)" -eq 0 ]; then
      lis_require_root "remove test app" || exit 1
      [ "${#SUDO_NOTES[@]}" -eq 0 ] || exit 1
    else
      if lis_require_root "remove test app"; then exit 1; fi
      [ "${#SUDO_NOTES[@]}" -eq 1 ] || exit 1
      [ "${SUDO_NOTES[0]}" = "remove test app" ] || exit 1
    fi
  )
}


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

  run_manifest_contract_checks
  run_driver_component_checks
  run_package_group_checks
  run_desktop_metadata_checks
  run_root_gate_checks

  echo
  echo "Components tests: $passed passed, $failed failed, $total total"
  [ "$failed" -eq 0 ]
}

# run_manifest_contract_checks - Run the core component-manifest contract checks (explicit defaults, defined functions, package-group coverage, feature presence).
# Parameters: none (calls check from run_tests).
# Returns: none; failures are tallied by check.
run_manifest_contract_checks() {
check "every component has an explicit default state" every_component_default_state_is_explicit
check "every component maps to a defined function" every_component_function_defined
check "package groups reproduce APT_BASE_PACKAGES" groups_cover_base_packages
check "all expected feature components are present" feature_components_present
}

# run_driver_component_checks - Run the opt-in driver component checks (essential drivers, Bluetooth kernel fix).
# Parameters: none (calls check from run_tests).
# Returns: none; failures are tallied by check.
run_driver_component_checks() {
check "essential drivers are opt-in and install firmware plus BlueZ" essential_driver_component_is_opt_in_and_complete
check "Bluetooth kernel fix is opt-in and depends on essential drivers" bluetooth_kernel_fix_component_is_opt_in_and_depends_on_essential_drivers
}

# run_package_group_checks - Run the per-package group and hidden-dependency checks (discrete packages, keyring libs, Node.js 22).
# Parameters: none (calls check from run_tests).
# Returns: none; failures are tallied by check.
run_package_group_checks() {
check "discrete CLI and multimedia components install one package each" discrete_components_install_one_package_each
check "keyring libraries are hidden in python runtime dependencies" keyring_hidden_dependency
check "Node.js 22 is a default-on component" nodejs_22_component_contract
}

# run_desktop_metadata_checks - Run the desktop-app metadata checks (Baobab, startup/favorite lists, dock defaults, monitor pins, section contiguity).
# Parameters: none (calls check from run_tests).
# Returns: none; failures are tallied by check.
run_desktop_metadata_checks() {
check "Baobab installs by default and is a default dock favorite" baobab_default_install_and_favorite_contract
check "startup metadata covers installed desktop apps" startup_metadata_covers_installed_desktop_apps
check "every desktop application component supports [S]" desktop_application_components_are_startup_capable
check "every desktop application component supports [f]" desktop_application_components_are_favorite_capable
check "favorite and startup lists derive from one metadata table" favorite_and_startup_lists_share_desktop_metadata
check "favorite defaults preserve the existing dock selection" favorite_defaults_preserve_existing_dock
check "startup rows advertise Spotify/Discord monitor defaults" startup_monitor_defaults_pin_media_apps_to_monitor_one
check "component menu sections are contiguous" component_sections_are_contiguous
}

# run_root_gate_checks - Run the root-gate and startup-bypass checks (deferral notes, grep pins).
# Parameters: none (calls check from run_tests).
# Returns: none; failures are tallied by check.
run_root_gate_checks() {
check "application installers do not bypass [S] startup selection" application_installers_do_not_bypass_startup_selection
check "root gate records non-root deferral via note_sudo_required" root_gate_records_non_root_deferral
check "uninstall root gate uses note_sudo_required" grep -q 'note_sudo_required "$1"' "$PROJECT_DIR/lib/lifecycle.sh"
check "sysctl write is root-gated with deferral" grep -q 'note_sudo_required' "$PROJECT_DIR/src/inotify.rs"
check "GRUB fix is root-gated with deferral" grep -q 'note_sudo_required' "$PROJECT_DIR/src/bluetooth.rs"
}

run_tests

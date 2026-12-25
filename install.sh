#!/usr/bin/env bash
# install.sh — Linux Installation Setup (Phase 1 of 7)
#
# This installer handles base system setup:
#   - Installs base system packages and utilities
#   - Detects hardware (NVIDIA GPU) and installs drivers
#   - Installs applications (Baobab, Chrome, Etcher, snaps, GH CLI, Albert)
#
# Note: Repository cloning and sub-repo orchestration is handled by the
# master installer at installation_scripts/install.sh. This script focuses
# only on base packages, hardware detection, and application installation.
#
# Usage: sudo bash install.sh

set -euo pipefail

TARGET_USER="${SUDO_USER:-$USER}"
TARGET_UID="$(id -u "$TARGET_USER")"
TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUNTIME_DIR="/run/user/${TARGET_UID}"
DISPLAY_VAL="${DISPLAY:-:0}"
USER_BUS="unix:path=${RUNTIME_DIR}/bus"

LIS_ETCHER_VERSION="${LIS_ETCHER_VERSION:-latest}"
LIS_BLUETOOTH_KERNEL_VERSION="${LIS_BLUETOOTH_KERNEL_VERSION:-6.17.0-40-generic}"

source "$SCRIPT_DIR/lib/logging.sh"

# Load the licensed support package before libraries use shared helpers. The
# source of truth is linux_installation_scripts_functions, which generates the
# packaged copy for standalone use without sibling downloads.
source "$SCRIPT_DIR/.installer-support/bootstrap.sh"
isc_load_helpers

# "Variable already exists" notification. The framework's installer_helpers.sh
# provides isc_env_var_notice; use it when the vendored support package already
# carries it, otherwise fall back to a local copy so the notice works until the
# support package is regenerated from linux_installation_scripts_functions.
if ! declare -F isc_env_var_notice >/dev/null 2>&1; then
  # isc_env_var_notice - local fallback mirroring the framework helper.
  #   Args: $1 - variable name; $2 - "overwrite" (default) or "keep".
  #   Checks the current environment, ~/.bashrc, ~/.profile, ~/.zshrc,
  #   /etc/environment, systemctl --user show-environment, and
  #   ~/.config/environment.d/*.conf. Returns 0 when a definition was found.
  isc_env_var_notice() {
    local var="${1:?isc_env_var_notice: variable name required}"
    local action="${2:-overwrite}"
    local home="${HOME:-${TARGET_HOME:-}}"
    local found=0 f value
    # "Current environment" means an exported variable, so script-local
    # defaults assigned by the installer itself do not trigger the notice.
    if [[ -n "${!var+x}" ]] && case "$(declare -p "$var" 2>/dev/null)" in "declare -x"*) true;; *) false;; esac; then
      printf 'Notice: %s already exists in the current environment (current value: %s) - the installer will %s it\n' \
        "$var" "${!var}" "$action"
      found=1
    fi
    for f in "$home/.bashrc" "$home/.profile" "$home/.zshrc" /etc/environment "$home/.config/environment.d/"*.conf; do
      [[ -r "$f" ]] || continue
      if grep -qE "^[[:space:]]*(export[[:space:]]+)?${var}=" "$f" 2>/dev/null; then
        value="$(grep -E "^[[:space:]]*(export[[:space:]]+)?${var}=" "$f" 2>/dev/null | tail -n1 | sed -E 's/^[^=]*=//; s/^["'\'']//; s/["'\'']$//')"
        printf 'Notice: %s already exists in %s (current value: %s) - the installer will %s it\n' \
          "$var" "$f" "$value" "$action"
        found=1
      fi
    done
    if command -v systemctl >/dev/null 2>&1 \
      && systemctl --user show-environment 2>/dev/null | grep -qE "^${var}="; then
      value="$(systemctl --user show-environment 2>/dev/null | grep -E "^${var}=" | tail -n1 | cut -d= -f2-)"
      printf 'Notice: %s already exists in the systemd user environment (current value: %s) - the installer will %s it\n' \
        "$var" "$value" "$action"
      found=1
    fi
    return $((1 - found))
  }
fi

source "$SCRIPT_DIR/lib/native.sh"
source "$SCRIPT_DIR/lib/hardware.sh"
source "$SCRIPT_DIR/lib/apt_helpers.sh"
source "$SCRIPT_DIR/lib/bluetooth.sh"
source "$SCRIPT_DIR/lib/inotify_limits.sh"
source "$SCRIPT_DIR/lib/system_services.sh"
source "$SCRIPT_DIR/lib/nodejs_installer.sh"

APT_UPDATED=0

# Base packages are split into feature groups so every feature is an
# independently selectable component (see installer/components.sh). Each group
# is default-on, so a clean install reproduces the full package set unless the
# user deselects a group. The aggregate APT_BASE_PACKAGES is retained as the
# union of all groups for backward compatibility and documentation/tests.

# Core CLI utilities used throughout the setup family. Each tool has its own
# array/component so it can be selected independently; APT_CORE_UTILS remains
# their compatibility union for install_base_packages and external callers.
APT_GIT=(git)
APT_CURL=(curl)
APT_GPG=(gpg)
APT_JQ=(jq)
APT_7ZIP=(p7zip-full)
APT_CORE_UTILS=(
  "${APT_GIT[@]}" "${APT_CURL[@]}" "${APT_GPG[@]}" "${APT_JQ[@]}"
  "${APT_7ZIP[@]}"
)

# GNOME Shell extension and tweak tooling consumed by the configuration repos.
APT_GNOME_TOOLING=(
  gnome-shell-extension-manager chrome-gnome-shell gnome-tweaks
  gnome-shell-extension-prefs dconf-cli dconf-service
)

# Build toolchain and development headers for compiling extensions/helpers.
APT_BUILD_TOOLS=(make cmake gettext build-essential pkg-config libssl-dev libx11-dev libxi-dev libev-dev)

# Kitty terminal emulator.
APT_TERMINAL=(kitty)

# GNOME Disk Usage Analyzer.
APT_BAOBAB=(baobab)
APT_GPARTED=(gparted)

# Python runtime and configuration libraries (evdev for hotkeys, Pillow for
# cursor assets, PyGObject plus Secret Service libraries for the keyring
# migration). The keyring libraries are intentionally part of this default group
# instead of a separate menu row: Ubuntu usually preinstalls them, but a clean
# minimal system still needs them for linux_configuration_setup.
APT_PYTHON=(
  python3 python3-evdev python3-pil python3-gi
  gnome-keyring gir1.2-secret-1 dbus-daemon
)

# X11 and desktop utilities (screenshotting, the documented Alt+F2 shell reload,
# desktop entry handling, key binding daemon).
APT_DESKTOP_UTILS=(
  xbindkeys gnome-screenshot x11-xserver-utils x11-apps xdotool desktop-file-utils
)

# Audio stack and speech synthesis (TTS announcements, sound theme).
APT_AUDIO_SPEECH=(
  pulseaudio-utils pipewire-audio speech-dispatcher espeak-ng sound-theme-freedesktop
)

# Optional hardware support for machines that need the distro-provided
# firmware and Bluetooth userspace stack. The kernel-side btusb/btmtk modules
# come from the running Ubuntu kernel and are not separate APT packages.
APT_ESSENTIAL_DRIVERS=(linux-firmware bluez)

# Multimedia applications. Keep each app independently selectable while
# retaining APT_MULTIMEDIA as the compatibility union.
APT_VLC=(vlc)
APT_OBS=(obs-studio)
APT_EASYEFFECTS=(easyeffects)
APT_MULTIMEDIA=("${APT_VLC[@]}" "${APT_OBS[@]}" "${APT_EASYEFFECTS[@]}")

# Remmina remote desktop client and RDP/secret plugins.
APT_REMOTE_DESKTOP=(remmina remmina-plugin-rdp remmina-plugin-secret)

# Terminal multiplexer.
APT_TMUX=(tmux)

# KVM/libvirt virtualization stack.
APT_VIRTUALIZATION=(virtinst virt-manager libvirt-daemon-system libvirt-clients bridge-utils)

# Union of every group; kept for backward compatibility and reference.
APT_BASE_PACKAGES=(
  "${APT_CORE_UTILS[@]}" "${APT_GNOME_TOOLING[@]}" "${APT_BUILD_TOOLS[@]}"
  "${APT_TERMINAL[@]}" "${APT_PYTHON[@]}" "${APT_DESKTOP_UTILS[@]}"
  "${APT_AUDIO_SPEECH[@]}" "${APT_MULTIMEDIA[@]}" "${APT_BAOBAB[@]}" "${APT_GPARTED[@]}" "${APT_REMOTE_DESKTOP[@]}"
  "${APT_TMUX[@]}" "${APT_VIRTUALIZATION[@]}"
)

# Snap applications, split so each is independently selectable via components.
SNAP_GITKRAKEN=("gitkraken --classic")
SNAP_SPOTIFY=("spotify")
SNAP_DISCORD=("discord")
SNAP_APPS=("${SNAP_GITKRAKEN[@]}" "${SNAP_SPOTIFY[@]}" "${SNAP_DISCORD[@]}")

# Component selection runtime and this repository's component manifest. The
# manifest maps each component id to an install_* step from the lib files above.
# The framework was already resolved above (for isc_load_helpers); activate the
# component runtime from the same checkout.
# Root package operations must not create root-owned state in the desktop home.
if [[ $EUID -eq 0 && -z ${XDG_STATE_HOME:-} && -z ${ISC_RECEIPT_DIR:-} ]]; then
  ISC_RECEIPT_DIR=/var/lib/mt-stack/receipts
fi
isc_activate_components
source "$SCRIPT_DIR/installer/components.sh"

INSTALLER_NO_REBOOT="${INSTALLER_NO_REBOOT:-0}"

# Apply the accepted plan or the retained legacy LIS_FEATURES selection.
# Parameters: $@ - already validated installer arguments. Returns: selected operation status.
main_inner() {
  printf 'arguments=%s\n' "$*" >&2
  msg "=== Linux Installation Setup ==="
  
  # Feature-specific installation support (--features=feature1,feature2,...)
  SELECTED_FEATURES="${LIS_FEATURES:-}"
  
  if [[ "${_LIS_PLAN_READY:-0}" == 1 ]]; then
    _isc_apply_plan "$ISC_ARGUMENT_ORIGIN"
  elif [ -n "$SELECTED_FEATURES" ]; then
    IFS="," read -ra FEATURE_ARRAY <<< "$SELECTED_FEATURES"
    msg "Feature filter active: ${FEATURE_ARRAY[*]}"
    
    local select_arg=""
    for arg in "$@"; do
      if [[ "${arg}" == --select=* ]]; then
        local selected_components="${arg#--select=}"
        local filtered="" first=true
        
        for comp_id in ${selected_components}; do
          for feature in "${FEATURE_ARRAY[@]}"; do  
            if [ "$comp_id" = "$feature" ]; then
              if $first; then filtered="$comp_id"; first=false; else filtered="$filtered,$comp_id"; fi  
              break
            fi  
          done  
        done
        
        select_arg="--select=$filtered"
        break
      fi
    done
    
    # If no specific --select, use feature list directly as component IDs
    if [ -z "$select_arg" ]; then
      local features_as_components="" first=true
      for feature in "${FEATURE_ARRAY[@]}"; do
        if $first; then features_as_components="$feature"; first=false; else features_as_components="$features_as_components,$feature"; fi
      done
      select_arg="--select=$features_as_components"
    fi
    
    component_main "$select_arg"  
  else
    msg "Installing all configured components"
    component_main "$@"
  fi
  
  local rc=$?
  msg "=== Linux Installation Setup Complete ==="
  printf '%s\n' "$rc" >&2
  return "$rc"
}

# Resolve terminal selection before piping installation output or scheduling reboot.
# Parameters: $@ - already parsed installer arguments. Returns: zero on completion or cancellation.
run_and_log_with_reboot() {
  printf 'arguments=%s\n' "$*" >&2
  if [[ -z "${LIS_FEATURES:-}" ]]; then
    isc_plan_install
    case "$ISC_PLAN_ACTION" in
      cancel) printf '0\n' >&2; return 0 ;;
      remove)
        local remove_rc
        _isc_apply_plan "$ISC_ARGUMENT_ORIGIN"; remove_rc=$?
        printf '%s\n' "$remove_rc" >&2
        return "$remove_rc"
        ;;
    esac
    _LIS_PLAN_READY=1
  fi
  local ts log_dir log_file
  ts=$(date +"%Y%m%d-%H%M%S")
  log_dir="$SCRIPT_DIR/.log"
  mkdir -p "$log_dir"
  log_file="$log_dir/linux_installations_setup-$ts.log"

  # The plan is accepted and about to be applied: before writing/applying its
  # values, notify when an owned environment variable already exists in the
  # system (current environment, shell rc files, /etc/environment, systemd
  # user environment, env files).
  for _lis_env_var in \
    LIS_ETCHER_VERSION LIS_BLUETOOTH_KERNEL_VERSION LIS_BLUETOOTH_GRUB_CONFIG \
    LIS_BLUETOOTH_GRUB_CFG LIS_BLUETOOTH_GRUB_ENV LIS_BLUETOOTH_GRUB_BACKUP_DIR \
    LIS_NVIDIA_DRIVER_PACKAGE LIS_NVIDIA_APT_CONFIG_DIR LIS_ALBERT_OBS_SERIES \
    LIS_ALBERT_APT_DIR LIS_APP_APT_DIR LIS_SMARTGIT_VERSION \
    LIS_SMARTGIT_ARCHIVE_URL LIS_SMARTGIT_ARCHIVE_SHA256 \
    LIS_SMARTGIT_INSTALL_ROOT LIS_SMARTGIT_DESKTOP_FILE LIS_SMARTGIT_LAUNCHER \
    LIS_NODEJS_MAJOR LIS_NODESOURCE_APT_DIR LIS_SYSCTL_D \
    LIS_INOTIFY_MAX_USER_INSTANCES LIS_INOTIFY_MAX_USER_WATCHES \
    LIS_INOTIFY_MAX_QUEUED_EVENTS LIS_INSTALLER_LOG_LEVEL \
    LIS_INSTALLER_PRODUCTION LIS_INSTALLER_REQUIRE_GITHUB_LOGIN \
    LIS_FEATURES INSTALLER_NO_REBOOT; do
    isc_env_var_notice "$_lis_env_var" overwrite || true
  done
  unset _lis_env_var

  main_inner "$@" 2>&1 | tee "$log_file"
  msg "All done. Log file written to: $log_file"
  
  if [[ "${INSTALLER_NO_REBOOT:-0}" == "1" ]]; then
    msg "Skipping reboot due to INSTALLER_NO_REBOOT=1"
  else
    safe_system_action reboot
  fi
  printf '0\n' >&2
  return 0
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    # Listing/help must print only their own output (the master installer parses
    # --list-components) and must not require root or trigger a reboot.
    case "${1:-}" in
      --list-favorite-components) lis_list_favorite_components; exit $? ;;
      --list-startup-components) lis_list_startup_components; exit $? ;;
    esac
    if isc_route_readonly_args "$@"; then exit $?; fi
    run_and_log_with_reboot "$@"
fi

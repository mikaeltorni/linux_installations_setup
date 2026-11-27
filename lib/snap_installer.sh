#!/usr/bin/env bash
# snap_installer.sh — Snap application installation
#
# Components:
#   - install_snaps(): Install configured SNAP_APPS entries and their options.
#
# Requires SNAP_APPS, msg(), log(), and apt_install() from the main installer.

install_snaps() {
  install_snap_apps "${SNAP_APPS[@]}"
}

# install_snap_apps — install one or more snap specs ("name [options]").
#
# Ensures snapd is present, then installs each spec. Used by the per-app snap
# components so GitKraken, Spotify, and Discord are independently selectable.
# Parameters: $@ - snap specs, each a name optionally followed by snap flags.
# Returns: zero if all requested snaps install, nonzero if any attempt fails.
install_snap_apps() {
  printf 'specs=%s\n' "$*" >&2
  if [ "$#" -eq 0 ]; then
    log "warn" "SNAP_APPS is empty; no snap apps requested, skipping snap installation"
    printf '0\n' >&2
    return 0
  fi
  msg "Installing snap applications"
  if ! apt_install snapd || ! command -v snap >/dev/null 2>&1; then
    log "error" "snap command not available after requesting snapd"
    printf '1\n' >&2
    return 1
  fi
  local app_spec status=0
  local -a snap_arguments
  for app_spec in "$@"; do
    read -r -a snap_arguments <<< "$app_spec"
    msg "  Installing snap: $app_spec"
    if ! snap install "${snap_arguments[@]}"; then
      log "warn" "Failed to install snap: $app_spec"
      status=1
    fi
  done
  printf '%s\n' "$status" >&2
  return "$status"
}

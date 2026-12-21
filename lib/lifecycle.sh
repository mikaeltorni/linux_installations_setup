#!/usr/bin/env bash
# lifecycle.sh - Detection and uninstall functions for linux_installations_setup.
#
# detect_* report live install state for --detect (read-only; safe without root).
# Uninstall is provided only for the discrete application components (Chrome,
# Etcher, SmartGit, multimedia apps, the snaps, GitHub CLI, Albert). Shared base package
# groups and core CLIs intentionally ship NO uninstall
# function: apt-removing shared system toolchains is dangerous and could break
# the desktop, so their [u] action only clears the install record (the shared
# runtime's safe fallback). Detection still reports them accurately.

# lis_pkgs_installed - true only when every named dpkg package is installed.
lis_pkgs_installed() {
  local p
  for p in "$@"; do dpkg -s "$p" >/dev/null 2>&1 || return 1; done
  [ "$#" -gt 0 ]
}

# lis_snap_installed - true when the snap named in $1 (first token) is present.
lis_snap_installed() {
  local name="${1%% *}"
  command -v snap >/dev/null 2>&1 && snap list "$name" >/dev/null 2>&1
}

# --- Detection: base package groups -----------------------------------------
detect_git()            { lis_pkgs_installed "${APT_GIT[@]}"; }
detect_curl()           { lis_pkgs_installed "${APT_CURL[@]}"; }
detect_gpg()            { lis_pkgs_installed "${APT_GPG[@]}"; }
detect_jq()             { lis_pkgs_installed "${APT_JQ[@]}"; }
detect_p7zip()          { lis_pkgs_installed "${APT_7ZIP[@]}"; }
detect_gnome_tooling()  { lis_pkgs_installed "${APT_GNOME_TOOLING[@]}"; }
detect_build_tools()    { lis_pkgs_installed "${APT_BUILD_TOOLS[@]}"; }
detect_terminal()       { lis_pkgs_installed "${APT_TERMINAL[@]}"; }
detect_python_runtime() { lis_pkgs_installed "${APT_PYTHON[@]}"; }
detect_desktop_utils()  { lis_pkgs_installed "${APT_DESKTOP_UTILS[@]}"; }
detect_inotify_limits() { inotify_limits_configured; }
detect_audio_speech()   { lis_pkgs_installed "${APT_AUDIO_SPEECH[@]}"; }
detect_essential_drivers() { lis_pkgs_installed "${APT_ESSENTIAL_DRIVERS[@]}"; }
detect_bluetooth_kernel_boot() { bluetooth_kernel_boot_configured; }
detect_vlc()            { lis_pkgs_installed "${APT_VLC[@]}"; }
detect_baobab()         { lis_pkgs_installed "${APT_BAOBAB[@]}"; }
detect_gparted() {
  # Report whether GParted's APT package is installed.
  # Parameters: none.
  # Returns: success when every GParted package is installed.
  printf '%s\n' 'parameters=none'
  local result=0
  lis_pkgs_installed "${APT_GPARTED[@]}" || result=$?
  printf '%s\n' "$result"
  return "$result"
}
detect_obs()            { lis_pkgs_installed "${APT_OBS[@]}"; }
detect_easyeffects()    { lis_pkgs_installed "${APT_EASYEFFECTS[@]}"; }
detect_remote_desktop() { lis_pkgs_installed "${APT_REMOTE_DESKTOP[@]}"; }
detect_tmux()           { lis_pkgs_installed "${APT_TMUX[@]}"; }
detect_virtualization() { lis_pkgs_installed "${APT_VIRTUALIZATION[@]}"; }

# --- Detection: applications -------------------------------------------------
detect_chrome()        { need_cmd google-chrome || need_cmd google-chrome-stable; }
detect_etcher()        { need_cmd balena-etcher; }
detect_smartgit()       { smartgit_installation_complete; }
detect_snap_gitkraken(){ lis_snap_installed "${SNAP_GITKRAKEN[@]}"; }
detect_snap_spotify()  { lis_snap_installed "${SNAP_SPOTIFY[@]}"; }
detect_snap_discord()  { lis_snap_installed "${SNAP_DISCORD[@]}"; }
detect_gh_cli()        { need_cmd gh && gh_cli_apt_source_has_readable_keyring; }
detect_github_login()  { need_cmd gh && gh auth status >/dev/null 2>&1; }
detect_albert()        { need_cmd albert; }
detect_nvidia() {
  # Check if any NVIDIA GPU hardware exists on this system. If no NVIDIA
  # hardware is present, report the component as unavailable (red X) rather than
  # missing or failed — the feature simply cannot run on this machine.
  local has_gpu=0
  
  # Check for NVIDIA in lspci output (if lspci is available)  
  if command -v lspci >/dev/null 2>&1; then
    lspci -nn 2>/dev/null | grep -qi "NVIDIA" && has_gpu=1
  fi
  
  # Also check nvidia-smi directly as fallback
  command -v nvidia-smi >/dev/null 2>&1 && has_gpu=1
  
  if [ "$has_gpu" -eq 0 ]; then
    return 1  # No GPU = unavailable (UI should show red X)
  fi
  
  # GPU present; check if NVIDIA driver is installed
  need_cmd nvidia-smi
}

# --- Uninstall: applications only (root-guarded) -----------------------------
# lis_require_root - Gate a root-only uninstall step. When not root the step is
#   deferred and recorded in SUDO_REQUIRED_STEPS via note_sudo_required (when
#   the shared helpers are loaded) so the final report lists it.
#   Args: $1 - human-readable step description. Returns: 0 when root, 1 when the
#   step was deferred.
lis_require_root() {
  if [ "$(id -u)" -ne 0 ]; then
    if declare -F note_sudo_required >/dev/null 2>&1; then
      note_sudo_required "$1"
    else
      msg "SKIP (requires sudo): $1"
    fi
    return 1
  fi
}

uninstall_chrome() {
  lis_require_root "remove Google Chrome" || return 0
  msg "Removing Google Chrome"
  apt remove -y google-chrome-stable 2>/dev/null || true
  rm -f /etc/apt/sources.list.d/google-chrome.list /etc/apt/keyrings/google-chrome.gpg
}
uninstall_etcher() {
  lis_require_root "remove balenaEtcher" || return 0
  msg "Removing balenaEtcher"
  apt remove -y balena-etcher balena-etcher-electron 2>/dev/null || true
}
uninstall_smartgit() {
  lis_require_root "remove SmartGit" || return 0
  msg "Removing SmartGit ${LIS_SMARTGIT_VERSION}"
  rm -f -- "$LIS_SMARTGIT_DESKTOP_FILE" "$LIS_SMARTGIT_LAUNCHER" "$(smartgit_current_dir)"
  rm -rf -- "$(smartgit_install_dir)"
  if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$(dirname "$LIS_SMARTGIT_DESKTOP_FILE")" >/dev/null 2>&1 || \
      log "warn" "Could not refresh the desktop application database after SmartGit removal."
  fi
}
uninstall_vlc() {
  lis_require_root "remove VLC" || return 0
  msg "Removing VLC"
  apt remove -y vlc 2>/dev/null || true
}
uninstall_obs() {
  lis_require_root "remove OBS Studio" || return 0
  msg "Removing OBS Studio"
  apt remove -y obs-studio 2>/dev/null || true
}
uninstall_easyeffects() {
  lis_require_root "remove EasyEffects" || return 0
  msg "Removing EasyEffects"
  apt remove -y easyeffects 2>/dev/null || true
}
uninstall_gh_cli() {
  lis_require_root "remove GitHub CLI" || return 0
  msg "Removing GitHub CLI"
  apt remove -y gh 2>/dev/null || true
}
uninstall_albert() {
  lis_require_root "remove Albert" || return 0
  msg "Removing Albert launcher"
  apt remove -y albert 2>/dev/null || true
}
uninstall_snap_gitkraken() { msg "Removing GitKraken snap"; command -v snap >/dev/null 2>&1 && snap remove gitkraken 2>/dev/null || true; }
uninstall_snap_spotify()   { msg "Removing Spotify snap";   command -v snap >/dev/null 2>&1 && snap remove spotify  2>/dev/null || true; }
uninstall_snap_discord()   { msg "Removing Discord snap";   command -v snap >/dev/null 2>&1 && snap remove discord  2>/dev/null || true; }
uninstall_inotify_limits() {
  lis_require_root "remove inotify sysctl drop-in" || return 0
  msg "Removing inotify desktop sysctl drop-in"
  log info "uninstall_inotify_limits: removing $INOTIFY_SYSCTL_FILE"
  remove_inotify_limits
}

#!/usr/bin/env bash
# app_installer.sh — settings, detection and entry points for Chrome,
# balenaEtcher, SmartGit and GitHub CLI. lis-tools does the installation.

source "$SCRIPT_DIR/lib/albert_installer.sh"
source "$SCRIPT_DIR/lib/snap_installer.sh"

# APT configuration root of the Chrome and GitHub CLI repositories.
: "${LIS_APP_APT_DIR:=/etc/apt}"
GH_CLI_APT_KEYRING="${LIS_APP_APT_DIR}/keyrings/githubcli-archive-keyring.gpg"
GH_CLI_APT_SOURCE="${LIS_APP_APT_DIR}/sources.list.d/github-cli.list"

: "${LIS_SMARTGIT_VERSION:=26.1.059}"
: "${LIS_SMARTGIT_INSTALL_ROOT:=/opt}"
: "${LIS_SMARTGIT_DESKTOP_FILE:=/usr/share/applications/smartgit.desktop}"
: "${LIS_SMARTGIT_LAUNCHER:=/usr/local/bin/smartgit}"

# Print the versioned SmartGit directory.
# Parameters: none.
# Returns: zero.
smartgit_install_dir() {
  printf '%s/smartgit-%s\n' "$LIS_SMARTGIT_INSTALL_ROOT" "$LIS_SMARTGIT_VERSION"
}

# Print the stable link to the installed SmartGit version.
# Parameters: none.
# Returns: zero.
smartgit_current_dir() {
  printf '%s/smartgit\n' "$LIS_SMARTGIT_INSTALL_ROOT"
}

# smartgit_installation_complete - Check the managed SmartGit files.
#
# Returns success only when the versioned archive, stable symlink, launcher,
# PNG desktop icon, and desktop entry are all present and point at the current
# stable path. This lets reinstall/reconfigure repair a partially completed or
# stale deployment without treating an unrelated `smartgit` command in PATH as
# a complete installation.
smartgit_installation_complete() {
  local current_dir desktop_file
  current_dir="$(smartgit_current_dir)"
  desktop_file="$LIS_SMARTGIT_DESKTOP_FILE"
  [ -x "$current_dir/bin/smartgit.sh" ] || return 1
  [ -f "$current_dir/bin/smartgit.svg" ] || return 1
  [ -f "$current_dir/bin/smartgit-256.png" ] || return 1
  [ -L "$current_dir" ] || return 1
  [ -L "$LIS_SMARTGIT_LAUNCHER" ] || return 1
  [ -x "$LIS_SMARTGIT_LAUNCHER" ] || return 1
  [ -f "$desktop_file" ] || return 1
  grep -Fxq "Exec=$current_dir/bin/smartgit.sh %U" "$desktop_file" || return 1
  grep -Fxq "Icon=$current_dir/bin/smartgit-256.png" "$desktop_file"
}

# Install the pinned SmartGit release.
# Parameters: none.
# Returns: zero when SmartGit is complete, else non-zero.
install_smartgit() {
  if smartgit_installation_complete; then
    msg "SmartGit ${LIS_SMARTGIT_VERSION} already installed, skipping"
    return 0
  fi
  lis_native install-smartgit "$LIS_SMARTGIT_VERSION" "$(smartgit_install_dir)" \
    "$(smartgit_current_dir)" "$LIS_SMARTGIT_DESKTOP_FILE" "$LIS_SMARTGIT_LAUNCHER"
}

# Install Google Chrome from Google's APT repository.
# Parameters: none. LIS_APP_APT_DIR can override the APT configuration root.
# Returns: zero with the result in the log; non-zero when lis-tools is unavailable.
install_google_chrome() {
  if need_cmd google-chrome; then
    msg "Google Chrome already installed, skipping"
    return 0
  fi
  lis_native install-chrome "$LIS_APP_APT_DIR"
}

# Install a checksum-verified balenaEtcher release.
# Parameters: none. LIS_ETCHER_VERSION selects "latest" or a version.
# Returns: zero with the result in the log; non-zero when lis-tools is unavailable.
install_balena_etcher() {
  if need_cmd balena-etcher; then
    msg "balena-etcher already in PATH, skipping"
    return 0
  fi
  lis_native install-etcher "$LIS_ETCHER_VERSION"
}

# gh_cli_apt_source_has_readable_keyring - validate the configured gh apt key.
#
# Returns success when no GitHub CLI source is configured, or when its
# signed-by keyring exists and is non-empty. A missing key leaves apt update
# broken even if the gh binary is already installed, so detection uses this to
# force a repair pass.
gh_cli_apt_source_has_readable_keyring() {
  [ -f "$GH_CLI_APT_SOURCE" ] || return 0
  local signed_by
  signed_by="$(sed -n 's/.*signed-by=\([^] ]*\).*/\1/p' "$GH_CLI_APT_SOURCE" | head -n 1)"
  [ -n "$signed_by" ] && [ -s "$signed_by" ]
}

# Install GitHub CLI from GitHub's APT repository, or Ubuntu's own package when
# that repository cannot be verified.
# Parameters: none. LIS_APP_APT_DIR can override the APT configuration root.
# Returns: the package installation status.
install_gh_cli() {
  if need_cmd gh && gh_cli_apt_source_has_readable_keyring; then
    msg "GitHub CLI already installed, skipping"
    return 0
  fi
  lis_native install-gh "$LIS_APP_APT_DIR" "$GH_CLI_APT_KEYRING" "$GH_CLI_APT_SOURCE"
}

#!/usr/bin/env bash
# app_installer.sh — settings, detection and entry points for Chrome,
# balenaEtcher and GitHub CLI. lis-tools does the installation.

source "$SCRIPT_DIR/lib/albert_installer.sh"
source "$SCRIPT_DIR/lib/snap_installer.sh"

# APT configuration root of the Chrome and GitHub CLI repositories.
: "${LIS_APP_APT_DIR:=/etc/apt}"
GH_CLI_APT_KEYRING="${LIS_APP_APT_DIR}/keyrings/githubcli-archive-keyring.gpg"
GH_CLI_APT_SOURCE="${LIS_APP_APT_DIR}/sources.list.d/github-cli.list"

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

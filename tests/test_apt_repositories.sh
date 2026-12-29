#!/usr/bin/env bash
# test_apt_repositories.sh — Chrome, GitHub CLI and Node.js sources.
# Run with: bash tests/test_apt_repositories.sh
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$PROJECT_DIR/tests/app_case.sh"

# Published primary keys. A changed pin in src/ must be a deliberate change here.
CHROME_PIN=EB4C1BFD4F042F6DDDCCEC917721F63BD38B4796
GH_PIN=2C6106201985B60E6C7AC87323F3D4EA75716059
NODE_PIN=6F71F525282841EEDAF851B42F59B5F99B1BE0B4
WRONG_PIN=0000000000000000000000000000000000000000

# Cases take no parameters and return zero when the behavior holds.

chrome_trusts_the_pinned_key() {
  start_case "$CHROME_PIN"
  capture_run install_google_chrome
  said 'fingerprint verified'
  [ "$(cat "$APT_ROOT/keyrings/google-chrome.gpg")" = 'key body' ]
  [ "$(stat -c %a "$APT_ROOT/keyrings/google-chrome.gpg")" = 644 ]
  [ "$(cat "$APT_ROOT/sources.list.d/google-chrome.list")" = \
    "deb [arch=amd64 signed-by=$APT_ROOT/keyrings/google-chrome.gpg] https://dl.google.com/linux/chrome/deb/ stable main" ]
  called '^apt update -y$'
  called '^apt install -y google-chrome-stable$'
}

chrome_refuses_other_keys() {
  start_case "$WRONG_PIN"
  capture_run install_google_chrome
  said 'fingerprint mismatch'
  said 'Skipping Chrome installation.'
  apt_root_is_clean
  refute called '^apt '
}

chrome_failed_package_drops_the_source() {
  start_case "$CHROME_PIN"
  stub apt '[ "$1" != install ]'
  capture_run install_google_chrome
  said 'Failed to install google-chrome-stable'
  [ ! -e "$APT_ROOT/sources.list.d/google-chrome.list" ]
}

unusable_keys_change_nothing() {
  start_case ''
  capture_run install_google_chrome
  said "got '<unreadable>'"
  stub curl 'exit 22'
  capture_run install_google_chrome
  said 'Failed to download the Google signing key'
  start_case "$CHROME_PIN"
  stub gpg '[ "$1" = --show-keys ] || exit 2
printf "fpr:::::::::%s:\n" "$MOCK_FPR"'
  capture_run install_google_chrome
  said 'Failed to dearmor the verified Google signing key'
  apt_root_is_clean
}

installed_chrome_is_skipped() {
  start_case "$CHROME_PIN"
  stub google-chrome 'exit 0'
  capture_run install_google_chrome
  said 'already installed'
  [ ! -s "$STUB_CALLS" ]
}

gh_uses_the_pinned_repository() {
  start_case "$GH_PIN"
  capture_run install_gh_cli
  grep -qF "signed-by=$GH_CLI_APT_KEYRING] https://cli.github.com/packages stable main" "$GH_CLI_APT_SOURCE"
  [ "$(cat "$GH_CLI_APT_KEYRING")" = 'key body' ]
  called '^apt install -y curl apt-transport-https gnupg$'
  called '^apt install -y gh$'
}

gh_falls_back_to_ubuntu() {
  start_case "$WRONG_PIN"
  capture_run install_gh_cli
  said 'Falling back to the Ubuntu gh package.'
  apt_root_is_clean
  called '^apt install -y gh$'
  start_case "$GH_PIN"
  stub apt '[ "$1" != update ]'
  capture_run install_gh_cli
  said 'apt update still failed'
  apt_root_is_clean
  called '^apt install -y gh$'
}

gh_reports_failure_and_repairs_the_keyring() {
  start_case "$GH_PIN"
  stub apt '[ "$*" != "install -y gh" ]'
  refute capture_run install_gh_cli
  stub gh 'exit 0'
  : >"$GH_CLI_APT_KEYRING"
  refute gh_cli_apt_source_has_readable_keyring
  stub apt 'exit 0'
  capture_run install_gh_cli
  said 'repairing repository configuration'
  gh_cli_apt_source_has_readable_keyring
  capture_run install_gh_cli
  said 'already installed'
}

# Let the apt stub provide Node.js.
# Parameters: $1 - version node reports.
# Returns: zero.
apt_provides_node() {
  printf 'version=%s\n' "$1"
  stub apt "[ \"\$*\" = 'install -y --reinstall nodejs' ] || exit 0
for tool in node npm; do
  version=$1
  [ \$tool != npm ] || version=10.9.0
  printf '#!/bin/bash\necho %s\n' \$version >'$STUB_DIR'/\$tool
  chmod +x '$STUB_DIR'/\$tool
done"
  printf '0\n'
}

node_is_installed_and_checked() {
  start_case "$NODE_PIN"
  apt_provides_node v22.99.0
  capture_run install_nodejs_22
  said 'Installed Node.js v22.99.0'
  [ "$(cat "$APT_ROOT/sources.list.d/nodesource.list")" = \
    "deb [arch=amd64 signed-by=$APT_ROOT/keyrings/nodesource.gpg] https://deb.nodesource.com/node_22.x nodistro main" ]
  called '^curl -fsSL --max-time 300 '
  refute called 'setup_22'
  : >"$STUB_CALLS"
  capture_run install_nodejs_22
  said 'already installed'
  refute called '^apt'
}

node_failures_are_reported() {
  start_case "$WRONG_PIN"
  refute capture_run install_nodejs_22
  said 'fingerprint mismatch'
  apt_root_is_clean
  start_case "$NODE_PIN"
  apt_provides_node v18.1.0
  refute capture_run install_nodejs_22
  said 'active node major is 18'
  start_case "$NODE_PIN"
  stub apt '[ "$1" != update ]'
  refute capture_run install_nodejs_22
  apt_root_is_clean
}

# Require working npm before reusing Node and after a repair.
# Parameters: none.
# Returns: zero when all mocked repairs and rejections behave as expected.
node_requires_npm() {
  printf 'parameters=none\n' >&2
  local body
  for body in '' 'echo 10.9.0; exit 1' 'echo garbage' 'exit 0'; do
    start_case "$NODE_PIN"
    stub node 'echo v22.1.0'
    if [[ -n "$body" ]]; then stub npm "$body"; fi
    refute capture_run detect_nodejs_22
    refute capture_run install_nodejs_22
    said 'npm'
    apt_provides_node v22.1.0
    capture_run install_nodejs_22
    called '^apt install -y --reinstall nodejs$'
    capture_run detect_nodejs_22
  done
  start_case "$NODE_PIN"
  stub apt '[ "$*" != "install -y --reinstall nodejs" ] || exit 1'
  refute capture_run install_nodejs_22
  refute said 'installation completed'
  printf '0\n' >&2
}

run_cases chrome_trusts_the_pinned_key chrome_refuses_other_keys \
  chrome_failed_package_drops_the_source unusable_keys_change_nothing \
  installed_chrome_is_skipped gh_uses_the_pinned_repository gh_falls_back_to_ubuntu \
  gh_reports_failure_and_repairs_the_keyring node_is_installed_and_checked \
  node_failures_are_reported node_requires_npm

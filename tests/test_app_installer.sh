#!/usr/bin/env bash
# test_app_installer.sh — balenaEtcher and SmartGit installation.
# Run with: bash tests/test_app_installer.sh
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$PROJECT_DIR/tests/app_case.sh"

DEB=balena-etcher_2.1.9_amd64.deb
SUMS=SHA256SUMS.Linux.x64.txt
WRONG_SHA="$(printf '0%.0s' {1..64})"

# Publish an Etcher release fixture.
# Parameters: $1 - checksum list text.
# Returns: zero.
etcher_release() {
  printf 'sums=%s\n' "$1"
  printf 'deb body' >"$FIXTURES/$DEB"
  printf '%s\n' "$1" >"$FIXTURES/$SUMS"
  jq -n --arg deb "$DEB" --arg sums "$SUMS" '{tag_name: "v2.1.9", assets:
    ["other.rpm", $deb, $sums] | map({name: ., browser_download_url: "https://downloads.example/\(.)"})}' \
    >"$FIXTURES/latest"
  printf '0\n'
}

# Offer a SmartGit archive with a matching checksum.
# Parameters: none.
# Returns: zero.
smartgit_release() {
  printf 'parameters=none\n'
  local bin="$SANDBOX_DIR/tree/smartgit/bin"
  start_case ''
  mkdir -p "$bin"
  printf '#!/bin/bash\n' >"$bin/smartgit.sh"
  chmod 0755 "$bin/smartgit.sh"
  : >"$bin/smartgit.svg"
  : >"$bin/smartgit-256.png"
  tar -czf "$FIXTURES/smartgit.tar.gz" -C "$SANDBOX_DIR/tree" smartgit
  export LIS_SMARTGIT_ARCHIVE_URL=https://downloads.example/smartgit.tar.gz
  LIS_SMARTGIT_ARCHIVE_SHA256="$(sha256sum "$FIXTURES/smartgit.tar.gz" | cut -d' ' -f1)"
  export LIS_SMARTGIT_ARCHIVE_SHA256
  LIS_SMARTGIT_INSTALL_ROOT="$APT_ROOT/opt"
  LIS_SMARTGIT_DESKTOP_FILE="$APT_ROOT/applications/smartgit.desktop"
  LIS_SMARTGIT_LAUNCHER="$APT_ROOT/bin/smartgit"
  stub apt-cache '[ "$2" = libgtk-3-0 ]'
  stub update-desktop-database 'exit 0'
  printf '0\n'
}

# Cases take no parameters and return zero when the behavior holds.

etcher_installs_a_verified_package() {
  start_case ''
  etcher_release "$(printf 'deb body' | sha256sum | cut -d' ' -f1)  $DEB"
  capture_run install_balena_etcher
  said 'resolved to tag v2.1.9'
  said 'sha256 verified'
  said 'Balena Etcher installed successfully'
  called '^apt install -y /.*/balena-etcher\.deb$'
  # A fixed path in /tmp could be prepared by another user.
  refute called '/tmp/balena-etcher-install'
}

etcher_refuses_bad_checksums() {
  local sums
  for sums in "$WRONG_SHA  $DEB" "$WRONG_SHA  other.deb"; do
    start_case ''
    etcher_release "$sums"
    capture_run install_balena_etcher
    said 'refusing to install.'
    refute called '^apt install .*balena-etcher\.deb'
  done
}

etcher_refuses_incomplete_releases() {
  start_case ''
  printf '{"tag_name":"v2","assets":[{"name":"a_amd64.deb","browser_download_url":"https://x/a"}]}' >"$FIXTURES/latest"
  capture_run install_balena_etcher
  said "has no $SUMS asset"
  printf '{"tag_name":"v2","assets":[]}' >"$FIXTURES/latest"
  capture_run install_balena_etcher
  said 'No amd64 Debian package found'
  stub curl 'exit 22'
  LIS_ETCHER_VERSION=v1.2.3
  capture_run install_balena_etcher
  said 'Failed to query Etcher release API'
  called '/releases/tags/v1\.2\.3( |$)'
  refute called '^apt install .*\.deb'
}

smartgit_installs_once() {
  local root
  smartgit_release
  root="$LIS_SMARTGIT_INSTALL_ROOT"
  refute smartgit_installation_complete
  # An incomplete copy of the same version is replaced.
  mkdir -p "$root/smartgit-$LIS_SMARTGIT_VERSION/stale"
  capture_run install_smartgit
  smartgit_installation_complete
  [ ! -e "$root/smartgit/stale" ]
  [ "$(readlink "$root/smartgit")" = "$root/smartgit-$LIS_SMARTGIT_VERSION" ]
  grep -Fxq 'Categories=Development;RevisionControl;' "$LIS_SMARTGIT_DESKTOP_FILE"
  called '^apt install -y libgtk-3-0$'
  : >"$STUB_CALLS"
  capture_run install_smartgit
  said 'already installed, skipping'
  [ ! -s "$STUB_CALLS" ]
}

smartgit_refuses_unverified_archives() {
  smartgit_release
  export LIS_SMARTGIT_ARCHIVE_SHA256="$WRONG_SHA"
  refute capture_run install_smartgit
  said 'checksum verification failed'
  [ ! -e "$LIS_SMARTGIT_INSTALL_ROOT" ]
  # A changed address needs its own checksum before any download.
  : >"$STUB_CALLS"
  unset LIS_SMARTGIT_ARCHIVE_SHA256
  refute capture_run install_smartgit
  said 'LIS_SMARTGIT_ARCHIVE_SHA256'
  refute called '^curl'
  # Without overrides the official address is used, with its own checksum.
  unset LIS_SMARTGIT_ARCHIVE_URL
  refute capture_run install_smartgit
  called '^curl .*https://download\.smartgit\.dev/smartgit/smartgit-26_1_059-linux-amd64\.tar\.gz$'
  said 'checksum verification failed'
}

run_cases etcher_installs_a_verified_package etcher_refuses_bad_checksums \
  etcher_refuses_incomplete_releases smartgit_installs_once smartgit_refuses_unverified_archives

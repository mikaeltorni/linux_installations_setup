#!/usr/bin/env bash
# test_app_installer.sh — balenaEtcher installation.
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

run_cases etcher_installs_a_verified_package etcher_refuses_bad_checksums \
  etcher_refuses_incomplete_releases

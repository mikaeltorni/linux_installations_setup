#!/usr/bin/env bash
# test_app_installer.sh — Tests for lib/app_installer.sh
#
# Guards that the application installers expose the expected functions and that
# the GitHub CLI APT source is written with a readable full keyring.
# APT only reads files in /etc/apt/sources.list.d/ that end in ``.list`` (or
# ``.sources``); a name without that extension is silently ignored, so the
# regression below pins the correct filename.
#
# Run with: bash tests/test_app_installer.sh

set -euo pipefail

TEST_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$TEST_SCRIPT_DIR")"
APP_INSTALLER="$PROJECT_DIR/lib/app_installer.sh"
LIFECYCLE="$PROJECT_DIR/lib/lifecycle.sh"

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

  check "install_google_chrome defined" grep -q '^install_google_chrome()' "$APP_INSTALLER"
  check "install_balena_etcher defined" grep -q '^install_balena_etcher()' "$APP_INSTALLER"
  check "install_smartgit defined" grep -q '^install_smartgit()' "$APP_INSTALLER"
  check "install_gh_cli defined" grep -q '^install_gh_cli()' "$APP_INSTALLER"
  check "SmartGit archive is checksum pinned" grep -q 'SMARTGIT_ARCHIVE_SHA256' "$APP_INSTALLER"
  check "SmartGit archive checksum is verified" grep -q 'sha256sum -c' "$APP_INSTALLER"
  check "SmartGit desktop entry is installed" grep -q 'smartgit.desktop' "$APP_INSTALLER"
  check "SmartGit detection is defined" grep -q '^detect_smartgit()' "$LIFECYCLE"
  check "SmartGit uninstall is defined" grep -q '^uninstall_smartgit()' "$LIFECYCLE"
  check "gh source file ends in .list" grep -q 'sources.list.d/github-cli\.list' "$APP_INSTALLER"
  check "no extensionless gh source file" bash -c "! grep -q 'github-cli-list' '$APP_INSTALLER'"
  check "gh keyring is not truncated" bash -c "! grep -q 'bs=128 count=1' '$APP_INSTALLER'"
  check "gh keyring is installed atomically" grep -q 'mv "$tmp_keyring" "$keyring"' "$APP_INSTALLER"
  check "gh apt update failure is logged" grep -q 'apt update failed after adding GitHub CLI repo' "$APP_INSTALLER"
  check "gh detection validates apt source keyring" grep -q 'detect_gh_cli().*gh_cli_apt_source_has_readable_keyring' "$LIFECYCLE"
  check "Etcher downloads the release SHA256SUMS asset" grep -q 'SHA256SUMS\.Linux\.x64\.txt' "$APP_INSTALLER"
  check "Etcher verifies the .deb sha256 before install" grep -q 'sha256sum "$tmpdir/balena-etcher.deb"' "$APP_INSTALLER"
  check "Etcher refuses install on checksum mismatch" grep -q 'refusing to install' "$APP_INSTALLER"
  check "Etcher pins the resolved release tag in the log" grep -q 'resolved to tag' "$APP_INSTALLER"

  check "SmartGit archive installs a launchable desktop entry" smartgit_installer_round_trip
  check "Etcher install verifies SHA256SUMS and installs" etcher_install_case good
  check "Etcher refuses install on SHA256SUMS mismatch" etcher_install_case tampered

  echo ""
  echo "Results: $passed passed, $failed failed ($total total)"
  [ "$failed" -eq 0 ]
}

smartgit_installer_round_trip() (
  set -euo pipefail

  local tmpdir fixture_dir archive sha256
  tmpdir="$(mktemp -d)"
  fixture_dir="$tmpdir/smartgit"
  mkdir -p "$fixture_dir/bin"
  printf '%s\n' '#!/usr/bin/env bash' 'exit 0' > "$fixture_dir/bin/smartgit.sh"
  chmod 0755 "$fixture_dir/bin/smartgit.sh"
  printf '%s\n' '<svg xmlns="http://www.w3.org/2000/svg"/>' > "$fixture_dir/bin/smartgit.svg"
  printf '%s' 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=' | base64 -d > "$fixture_dir/bin/smartgit-256.png"
  archive="$tmpdir/smartgit.tar.gz"
  tar -czf "$archive" -C "$tmpdir" smartgit
  sha256="$(sha256sum "$archive" | cut -d' ' -f1)"

  SMARTGIT_INSTALL_ROOT="$tmpdir/opt"
  SMARTGIT_DESKTOP_FILE="$tmpdir/applications/smartgit.desktop"
  SMARTGIT_LAUNCHER="$tmpdir/bin/smartgit"
  SMARTGIT_ARCHIVE_URL="file://$archive"
  SMARTGIT_ARCHIVE_SHA256="$sha256"
  source "$APP_INSTALLER"
  source "$LIFECYCLE"
  apt_install() { :; }
  msg() { :; }
  log() { :; }

  install_smartgit || return 1
  detect_smartgit || return 1
  [ -L "$SMARTGIT_INSTALL_ROOT/smartgit" ] || return 1
  [ -L "$SMARTGIT_LAUNCHER" ] || return 1
  grep -Fxq "Exec=$SMARTGIT_INSTALL_ROOT/smartgit/bin/smartgit.sh %U" "$SMARTGIT_DESKTOP_FILE" || return 1
  grep -Fxq "Icon=$SMARTGIT_INSTALL_ROOT/smartgit/bin/smartgit-256.png" "$SMARTGIT_DESKTOP_FILE" || return 1

  # A second pass must keep the complete installation intact and remain
  # idempotent without downloading or overwriting the managed files.
  install_smartgit || return 1
  detect_smartgit || return 1
  rm -rf "$tmpdir"
)

# etcher_install_case - Drive install_balena_etcher against fixture release
# assets served by a mocked curl. Mode "good" serves a matching SHA256SUMS
# entry (install must proceed); mode "tampered" serves a wrong checksum
# (install must be refused). Uses the real jq.
# Parameters: $1 - mode: "good" or "tampered".
# Returns: zero when the expected install/refusal behavior is observed.
etcher_install_case() (
  set -euo pipefail

  local mode="$1"
  local tmpdir deb_file sums_file json_file deb_sha served_sha
  tmpdir="$(mktemp -d)"
  deb_file="$tmpdir/balena-etcher_2.1.9_amd64.deb"
  printf 'fake etcher deb payload' > "$deb_file"
  deb_sha="$(sha256sum "$deb_file" | cut -d' ' -f1)"
  served_sha="$deb_sha"
  if [ "$mode" = "tampered" ]; then
    served_sha="0000000000000000000000000000000000000000000000000000000000000000"
  fi
  sums_file="$tmpdir/SHA256SUMS.Linux.x64.txt"
  printf '%s  balena-etcher_2.1.9_amd64.deb\n' "$served_sha" > "$sums_file"
  json_file="$tmpdir/release.json"
  cat > "$json_file" <<'JSON'
{
  "tag_name": "v2.1.9",
  "assets": [
    {"name": "balena-etcher_2.1.9_amd64.deb", "browser_download_url": "https://downloads.example/balena-etcher_2.1.9_amd64.deb"},
    {"name": "SHA256SUMS.Linux.x64.txt", "browser_download_url": "https://downloads.example/SHA256SUMS.Linux.x64.txt"}
  ]
}
JSON

  APT_CALLS=()
  LOG_LINES=()
  apt() { APT_CALLS+=("$*"); return 0; }
  apt_install() { :; }
  msg() { :; }
  log() { LOG_LINES+=("$1:$2"); }
  need_cmd() { return 1; }
  curl() {
    local out="" url="" i
    local args=("$@")
    for ((i = 0; i < ${#args[@]}; i++)); do
      case "${args[$i]}" in
        -o) out="${args[$((i + 1))]}"; i=$((i + 1)) ;;
        -*) ;;
        *) url="${args[$i]}" ;;
      esac
    done
    case "$url" in
      *api.github.com*) cat "$json_file" ;;
      *SHA256SUMS*) if [ -n "$out" ]; then cp "$sums_file" "$out"; else cat "$sums_file"; fi ;;
      *) if [ -n "$out" ]; then cp "$deb_file" "$out"; else cat "$deb_file"; fi ;;
    esac
  }

  ETCHER_VERSION="latest"
  source "$APP_INSTALLER"
  install_balena_etcher

  printf '%s\n' "${LOG_LINES[@]}" | grep -q 'resolved to tag v2.1.9'
  if [ "$mode" = "good" ]; then
    printf '%s\n' "${LOG_LINES[@]}" | grep -q 'sha256 verified'
    [ "${#APT_CALLS[@]}" -eq 1 ] || { echo "expected one apt call, got ${#APT_CALLS[@]}" >&2; exit 1; }
    [[ "${APT_CALLS[0]}" == *"balena-etcher.deb" ]] || { echo "apt call missing deb: ${APT_CALLS[0]}" >&2; exit 1; }
  else
    printf '%s\n' "${LOG_LINES[@]}" | grep -q 'sha256 mismatch'
    printf '%s\n' "${LOG_LINES[@]}" | grep -q 'refusing to install'
    [ "${#APT_CALLS[@]}" -eq 0 ] || { echo "apt ran despite checksum mismatch" >&2; exit 1; }
  fi
  rm -rf "$tmpdir"
)

run_tests

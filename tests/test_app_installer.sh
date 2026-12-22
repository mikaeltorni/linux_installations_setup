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
APT_SIGNING_KEY="$PROJECT_DIR/lib/apt_signing_key.sh"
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

  run_installer_surface_checks
  run_smartgit_pin_checks
  run_gh_source_checks
  run_etcher_pin_checks
  run_chrome_pin_checks
  run_gh_key_pin_checks
  run_installer_behavior_checks

  echo ""
  echo "Results: $passed passed, $failed failed ($total total)"
  [ "$failed" -eq 0 ]
}

# run_installer_surface_checks - Check that every installer/detector function
# the component manifest relies on is defined in the expected library file.
# Parameters: none (calls check from run_tests).
# Returns: none; failures are tallied by check.
run_installer_surface_checks() {
  check "install_google_chrome defined" grep -q '^install_google_chrome()' "$APP_INSTALLER"
  check "install_balena_etcher defined" grep -q '^install_balena_etcher()' "$APP_INSTALLER"
  check "install_smartgit defined" grep -q '^install_smartgit()' "$APP_INSTALLER"
  check "install_gh_cli defined" grep -q '^install_gh_cli()' "$APP_INSTALLER"
}

# run_smartgit_pin_checks - Check the SmartGit archive pin constants and the
# fail-closed pair rule in lib/app_installer.sh.
# Parameters: none (calls check from run_tests).
# Returns: none; failures are tallied by check.
run_smartgit_pin_checks() {
  check "SmartGit archive is checksum pinned" grep -q 'LIS_SMARTGIT_ARCHIVE_SHA256' "$APP_INSTALLER"
  check "SmartGit archive checksum is verified" grep -q 'sha256sum -c' "$APP_INSTALLER"
  check "SmartGit default archive URL is a pinned constant" grep -q 'SMARTGIT_DEFAULT_ARCHIVE_URL="https://download.smartgit.dev/smartgit/smartgit-26_1_059-linux-amd64.tar.gz"' "$APP_INSTALLER"
  check "SmartGit default archive sha256 is a pinned constant" grep -q 'SMARTGIT_DEFAULT_ARCHIVE_SHA256="ea7c7b7854c2e71385a8fb23814b4ec38fd8f6e63311d76a4d048754c124d50d"' "$APP_INSTALLER"
  check "SmartGit pair rule refuses a lone URL override" grep -q 'requires LIS_SMARTGIT_ARCHIVE_SHA256 set too' "$APP_INSTALLER"
  check "SmartGit refuses an unpaired URL override before any download" smartgit_unpaired_url_refused
  check "SmartGit desktop entry is installed" grep -q 'smartgit.desktop' "$APP_INSTALLER"
  check "SmartGit detection is defined" grep -q '^detect_smartgit()' "$LIFECYCLE"
  check "SmartGit uninstall is defined" grep -q '^uninstall_smartgit()' "$LIFECYCLE"
}

# run_gh_source_checks - Check the GitHub CLI APT source filename and keyring
# handling in lib/app_installer.sh.
# Parameters: none (calls check from run_tests).
# Returns: none; failures are tallied by check.
run_gh_source_checks() {
  check "gh source file ends in .list" grep -q 'sources.list.d/github-cli\.list' "$APP_INSTALLER"
  check "no extensionless gh source file" bash -c "! grep -q 'github-cli-list' '$APP_INSTALLER'"
  check "gh keyring is not truncated" bash -c "! grep -q 'bs=128 count=1' '$APP_INSTALLER'"
  check "gh keyring is installed atomically" grep -q 'mv "$tmp_keyring" "$keyring"' "$APP_INSTALLER"
  check "gh apt update failure is logged" grep -q 'apt update failed after adding GitHub CLI repo' "$APP_INSTALLER"
  check "gh detection validates apt source keyring" grep -q 'detect_gh_cli().*gh_cli_apt_source_has_readable_keyring' "$LIFECYCLE"
}

# run_etcher_pin_checks - Check the Etcher SHA256SUMS verification and tmpdir
# hygiene pins in lib/app_installer.sh.
# Parameters: none (calls check from run_tests).
# Returns: none; failures are tallied by check.
run_etcher_pin_checks() {
  check "Etcher downloads the release SHA256SUMS asset" grep -q 'SHA256SUMS\.Linux\.x64\.txt' "$APP_INSTALLER"
  check "Etcher verifies the .deb sha256 before install" grep -q 'sha256sum "$tmpdir/balena-etcher.deb"' "$APP_INSTALLER"
  check "Etcher refuses install on checksum mismatch" grep -q 'refusing to install' "$APP_INSTALLER"
  check "Etcher pins the resolved release tag in the log" grep -q 'resolved to tag' "$APP_INSTALLER"
  check "Etcher no longer uses a fixed /tmp install dir" bash -c "! grep -qE '\"/tmp/balena-etcher-install\"' '$APP_INSTALLER'"
  check "Etcher works in a mktemp -d directory" grep -qF 'tmpdir="$(mktemp -d)"' "$APP_INSTALLER"
  check "Etcher registers an EXIT cleanup trap" bash -c "grep -qE 'trap .*rm -rf -- .*tmpdir.* EXIT' '$APP_INSTALLER'"
}

# run_chrome_pin_checks - Check the Chrome signing-key fingerprint pin and the
# atomic keyring install in lib/app_installer.sh.
# Parameters: none (calls check from run_tests).
# Returns: none; failures are tallied by check.
run_chrome_pin_checks() {
  check "Chrome signing key fingerprint is pinned as a plain constant" grep -q 'GOOGLE_CHROME_SIGNING_KEY_FINGERPRINT="EB4C1BFD4F042F6DDDCCEC917721F63BD38B4796"' "$APP_INSTALLER"
  check "Chrome fingerprint pin is not env-overridable" bash -c "! grep -qE ':\\s*\"\\$\\{GOOGLE_CHROME_SIGNING_KEY_FINGERPRINT' '$APP_INSTALLER'"
  check "Chrome key fingerprint is read via gpg --show-keys" grep -q 'gpg --show-keys --with-colons' "$APT_SIGNING_KEY"
  check "Chrome keyring is installed atomically after verification" grep -q 'mv -f "$tmp_dearmored" "$keyring"' "$APT_SIGNING_KEY"
  check "Chrome refuses an untrusted signing key" grep -q 'refusing to trust the key' "$APT_SIGNING_KEY"
}

# run_gh_key_pin_checks - Check the GitHub CLI keyring fingerprint pin and the
# fail-closed fallback in lib/app_installer.sh.
# Parameters: none (calls check from run_tests).
# Returns: none; failures are tallied by check.
run_gh_key_pin_checks() {
  check "gh keyring fingerprint is pinned as a plain constant" grep -q 'GH_CLI_ARCHIVE_KEY_FINGERPRINT="2C6106201985B60E6C7AC87323F3D4EA75716059"' "$APP_INSTALLER"
  check "gh fingerprint pin is not env-overridable" bash -c "! grep -qE ':\\s*\"\\$\\{GH_CLI_ARCHIVE_KEY_FINGERPRINT' '$APP_INSTALLER'"
  check "gh keyring fingerprint is verified before install" grep -q 'fetch_pinned_apt_key "GitHub CLI keyring"' "$APP_INSTALLER"
  check "gh refuses an untrusted keyring and falls back" grep -q 'Falling back to the Ubuntu gh package.' "$APP_INSTALLER"
}

# run_installer_behavior_checks - Drive the real installers against mocked
# curl/gpg/apt fixtures and check the observed behavior.
# Parameters: none (calls check from run_tests).
# Returns: none; failures are tallied by check.
run_installer_behavior_checks() {
  check "SmartGit archive installs a launchable desktop entry" smartgit_installer_round_trip
  check "Etcher install verifies SHA256SUMS and installs" etcher_install_case good
  check "Etcher refuses install on SHA256SUMS mismatch" etcher_install_case tampered
  check "Chrome install trusts the pinned signing key" chrome_key_case good
  check "Chrome refuses a signing key with a wrong fingerprint" chrome_key_case tampered
  check "gh install trusts the pinned keyring" gh_key_case good
  check "gh refuses a keyring with a wrong fingerprint" gh_key_case tampered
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

  LIS_SMARTGIT_INSTALL_ROOT="$tmpdir/opt"
  LIS_SMARTGIT_DESKTOP_FILE="$tmpdir/applications/smartgit.desktop"
  LIS_SMARTGIT_LAUNCHER="$tmpdir/bin/smartgit"
  LIS_SMARTGIT_ARCHIVE_URL="file://$archive"
  LIS_SMARTGIT_ARCHIVE_SHA256="$sha256"
  source "$APP_INSTALLER"
  source "$LIFECYCLE"
  apt_install() { :; }
  msg() { :; }
  log() { :; }

  install_smartgit || return 1
  detect_smartgit || return 1
  [ -L "$LIS_SMARTGIT_INSTALL_ROOT/smartgit" ] || return 1
  [ -L "$LIS_SMARTGIT_LAUNCHER" ] || return 1
  grep -Fxq "Exec=$LIS_SMARTGIT_INSTALL_ROOT/smartgit/bin/smartgit.sh %U" "$LIS_SMARTGIT_DESKTOP_FILE" || return 1
  grep -Fxq "Icon=$LIS_SMARTGIT_INSTALL_ROOT/smartgit/bin/smartgit-256.png" "$LIS_SMARTGIT_DESKTOP_FILE" || return 1

  # A second pass must keep the complete installation intact and remain
  # idempotent without downloading or overwriting the managed files.
  install_smartgit || return 1
  detect_smartgit || return 1
  rm -rf "$tmpdir"
)

# smartgit_unpaired_url_refused - A LIS_SMARTGIT_ARCHIVE_URL override that differs
# from the pinned default while LIS_SMARTGIT_ARCHIVE_SHA256 stays at the default
# pin must be refused before any download (pair rule, fail closed).
# Parameters: none.
# Returns: zero when install_smartgit fails without calling curl.
smartgit_unpaired_url_refused() (
  set -euo pipefail

  local tmpdir
  tmpdir="$(mktemp -d)"
  LIS_SMARTGIT_INSTALL_ROOT="$tmpdir/opt"
  LIS_SMARTGIT_DESKTOP_FILE="$tmpdir/applications/smartgit.desktop"
  LIS_SMARTGIT_LAUNCHER="$tmpdir/bin/smartgit"
  LIS_SMARTGIT_ARCHIVE_URL="https://evil.example/smartgit.tar.gz"
  source "$APP_INSTALLER"
  source "$LIFECYCLE"
  apt_install() { :; }
  msg() { :; }
  LOG_LINES=()
  log() { LOG_LINES+=("$*"); }
  CURL_CALLS=0
  curl() { CURL_CALLS=$((CURL_CALLS + 1)); return 0; }

  if install_smartgit; then
    rm -rf "$tmpdir"
    return 1
  fi
  if [ "$CURL_CALLS" -ne 0 ]; then
    rm -rf "$tmpdir"
    return 1
  fi
  printf '%s\n' "${LOG_LINES[@]}" | grep -q 'requires LIS_SMARTGIT_ARCHIVE_SHA256 set too' || {
    rm -rf "$tmpdir"
    return 1
  }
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

  LIS_ETCHER_VERSION="latest"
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
  # The old fixed /tmp/balena-etcher-install path must never be (re)created.
  [ ! -e /tmp/balena-etcher-install ] || { echo "fixed /tmp etcher dir was used" >&2; exit 1; }
  rm -rf "$tmpdir"
)

# chrome_key_case - Drive install_google_chrome with mocked curl/gpg/apt against
# an isolated LIS_APP_APT_DIR. Mode "good" makes gpg report the pinned
# fingerprint (keyring + signed-by source must be written, apt must run); mode
# "tampered" reports a wrong fingerprint and must fail closed: no keyring, no
# source list, and no apt calls at all.
# Parameters: $1 - mode: "good" or "tampered".
# Returns: zero when the expected install/refusal behavior is observed.
chrome_key_case() (
  set -euo pipefail

  local mode="$1"
  local tmpdir mock_fpr keyring source_list
  tmpdir="$(mktemp -d)"
  export LIS_APP_APT_DIR="$tmpdir/apt"

  APT_CALLS=()
  LOG_LINES=()
  apt() { APT_CALLS+=("$*"); return 0; }
  apt_install() { :; }
  msg() { :; }
  log() { LOG_LINES+=("$1:$2"); }
  need_cmd() { return 1; }
  dpkg() { printf 'amd64\n'; }
  curl() {
    local out=""
    while [ $# -gt 0 ]; do
      if [ "$1" = "-o" ]; then shift; out="$1"; fi
      shift
    done
    if [ -n "$out" ]; then printf 'fake google signing key' >"$out"; fi
    return 0
  }
  gpg() {
    if [ "$1" = "--show-keys" ]; then
      printf 'fpr:::::::::%s:\n' "$mock_fpr"
    else
      cat
    fi
  }

  source "$APP_INSTALLER"
  mock_fpr="$GOOGLE_CHROME_SIGNING_KEY_FINGERPRINT"
  if [ "$mode" = "tampered" ]; then
    mock_fpr="0000000000000000000000000000000000000000"
  fi
  install_google_chrome

  keyring="$LIS_APP_APT_DIR/keyrings/google-chrome.gpg"
  source_list="$LIS_APP_APT_DIR/sources.list.d/google-chrome.list"
  if [ "$mode" = "good" ]; then
    [ -s "$keyring" ] || { echo "missing chrome keyring" >&2; exit 1; }
    [ "$(cat "$keyring")" = "fake google signing key" ] || { echo "keyring was not dearmored from the verified key" >&2; exit 1; }
    [ -f "$source_list" ] || { echo "missing chrome source list" >&2; exit 1; }
    grep -q "signed-by=$keyring" "$source_list" || { echo "chrome source not signed-by scoped" >&2; exit 1; }
    [ "${#APT_CALLS[@]}" -eq 2 ] || { echo "expected update+install, got: ${APT_CALLS[*]:-none}" >&2; exit 1; }
    [ "${APT_CALLS[0]}" = "update -y" ] || { echo "apt update not first: ${APT_CALLS[0]}" >&2; exit 1; }
    [ "${APT_CALLS[1]}" = "install -y google-chrome-stable" ] || { echo "unexpected apt call: ${APT_CALLS[1]}" >&2; exit 1; }
    printf '%s\n' "${LOG_LINES[@]}" | grep -q 'fingerprint verified'
  else
    [ ! -e "$keyring" ] || { echo "untrusted key was installed to the keyring" >&2; exit 1; }
    [ ! -e "$source_list" ] || { echo "source written despite fingerprint mismatch" >&2; exit 1; }
    [ "${#APT_CALLS[@]}" -eq 0 ] || { echo "apt ran despite fingerprint mismatch: ${APT_CALLS[*]:-none}" >&2; exit 1; }
    printf '%s\n' "${LOG_LINES[@]}" | grep -q 'fingerprint mismatch'
    printf '%s\n' "${LOG_LINES[@]}" | grep -q 'refusing to trust the key'
  fi
  rm -rf "$tmpdir"
)

# gh_key_case - Drive install_gh_cli with mocked curl/gpg/apt against an
# isolated LIS_APP_APT_DIR. Mode "good" makes gpg report the pinned
# fingerprint (keyring + signed-by source must be written, apt update and
# install must run); mode "tampered" reports a wrong fingerprint and must fail
# closed: no keyring, no source list, no apt update - only the Ubuntu gh
# fallback install runs.
# Parameters: $1 - mode: "good" or "tampered".
# Returns: zero when the expected install/refusal behavior is observed.
gh_key_case() (
  set -euo pipefail

  local mode="$1"
  local tmpdir mock_fpr keyring source_list
  tmpdir="$(mktemp -d)"
  export LIS_APP_APT_DIR="$tmpdir/apt"

  APT_CALLS=()
  LOG_LINES=()
  apt() { APT_CALLS+=("$*"); return 0; }
  apt_install() { :; }
  msg() { :; }
  log() { LOG_LINES+=("$1:$2"); }
  need_cmd() { return 1; }
  dpkg() { printf 'amd64\n'; }
  curl() {
    local out=""
    while [ $# -gt 0 ]; do
      if [ "$1" = "-o" ]; then shift; out="$1"; fi
      shift
    done
    if [ -n "$out" ]; then printf 'fake gh keyring' >"$out"; fi
    return 0
  }
  gpg() {
    if [ "$1" = "--show-keys" ]; then
      printf 'fpr:::::::::%s:\n' "$mock_fpr"
    else
      cat
    fi
  }

  source "$APP_INSTALLER"
  mock_fpr="$GH_CLI_ARCHIVE_KEY_FINGERPRINT"
  if [ "$mode" = "tampered" ]; then
    mock_fpr="0000000000000000000000000000000000000000"
  fi
  install_gh_cli

  keyring="$LIS_APP_APT_DIR/keyrings/githubcli-archive-keyring.gpg"
  source_list="$LIS_APP_APT_DIR/sources.list.d/github-cli.list"
  if [ "$mode" = "good" ]; then
    [ -s "$keyring" ] || { echo "missing gh keyring" >&2; exit 1; }
    [ "$(cat "$keyring")" = "fake gh keyring" ] || { echo "keyring content mismatch" >&2; exit 1; }
    [ -f "$source_list" ] || { echo "missing gh source list" >&2; exit 1; }
    grep -q "signed-by=$keyring" "$source_list" || { echo "gh source not signed-by scoped" >&2; exit 1; }
    [ "${#APT_CALLS[@]}" -eq 2 ] || { echo "expected update+install, got: ${APT_CALLS[*]:-none}" >&2; exit 1; }
    [ "${APT_CALLS[0]}" = "update -y" ] || { echo "apt update not first: ${APT_CALLS[0]}" >&2; exit 1; }
    [ "${APT_CALLS[1]}" = "install -y gh" ] || { echo "unexpected apt call: ${APT_CALLS[1]}" >&2; exit 1; }
    printf '%s\n' "${LOG_LINES[@]}" | grep -q 'fingerprint verified'
  else
    [ ! -e "$keyring" ] || { echo "untrusted key was installed to the keyring" >&2; exit 1; }
    [ ! -e "$keyring.tmp" ] || { echo "tmp keyring left behind" >&2; exit 1; }
    [ ! -e "$source_list" ] || { echo "source written despite fingerprint mismatch" >&2; exit 1; }
    [ "${#APT_CALLS[@]}" -eq 1 ] || { echo "expected only the Ubuntu fallback install, got: ${APT_CALLS[*]:-none}" >&2; exit 1; }
    [ "${APT_CALLS[0]}" = "install -y gh" ] || { echo "unexpected apt call: ${APT_CALLS[0]}" >&2; exit 1; }
    printf '%s\n' "${LOG_LINES[@]}" | grep -q 'fingerprint mismatch'
    printf '%s\n' "${LOG_LINES[@]}" | grep -q 'refusing to trust the key'
  fi
  rm -rf "$tmpdir"
)

run_tests

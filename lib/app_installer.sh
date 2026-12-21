#!/usr/bin/env bash
# app_installer.sh — Application installers (Chrome, Etcher, SmartGit, GH CLI)
#
# Components:
#   - install_google_chrome(): Download the fingerprint-pinned Google signing
#     key, verify it, and install Chrome stable from the official repo.
#   - install_balena_etcher(): Download, extract, and install Balena Etcher portable.
#   - install_smartgit(): Download and install the pinned official SmartGit archive.
#   - install_gh_cli(): Add the fingerprint-pinned GitHub CLI APT repo and
#     install gh.
#   - lib/albert_installer.sh: Albert repository detection and installation.
#   - lib/snap_installer.sh: Snap application installation.

_APP_INSTALLER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$_APP_INSTALLER_DIR/albert_installer.sh"
source "$_APP_INSTALLER_DIR/snap_installer.sh"
unset _APP_INSTALLER_DIR

# APT configuration root used by the Chrome and GitHub CLI installers below.
# Overridable only so tests can run against an isolated directory tree; the
# signing-key fingerprint pins are plain constants and never overridable.
: "${LIS_APP_APT_DIR:=/etc/apt}"
GH_CLI_APT_KEYRING="${LIS_APP_APT_DIR}/keyrings/githubcli-archive-keyring.gpg"
GH_CLI_APT_SOURCE="${LIS_APP_APT_DIR}/sources.list.d/github-cli.list"
GH_CLI_ARCHIVE_KEYRING_URL="https://cli.github.com/packages/githubcli-archive-keyring.gpg"
# Pinned primary GPG fingerprint of the GitHub CLI archive keyring
# (https://cli.github.com/packages/githubcli-archive-keyring.gpg, verified
# 2026-12-07). Deliberately a plain constant, NOT an env override: the
# fingerprint pin must fail closed and never be silently overridable to empty.
GH_CLI_ARCHIVE_KEY_FINGERPRINT="2C6106201985B60E6C7AC87323F3D4EA75716059"

GOOGLE_CHROME_SIGNING_KEY_URL="https://dl.google.com/linux/linux_signing_key.pub"
# Pinned primary GPG fingerprint of the Google Linux package signing key
# (https://dl.google.com/linux/linux_signing_key.pub, verified 2026-12-07).
# Deliberately a plain constant, NOT an env override: the fingerprint pin must
# fail closed and never be silently overridable to empty.
GOOGLE_CHROME_SIGNING_KEY_FINGERPRINT="EB4C1BFD4F042F6DDDCCEC917721F63BD38B4796"

# gpg_key_file_fingerprint - Print the primary key fingerprint of a key file
# (ASCII-armored or binary keyring), normalized to upper case. Prints an empty
# line when the key cannot be read or parsed so callers fail closed.
# Parameters: $1 - path to the downloaded key file.
# Returns: zero with the fingerprint (possibly empty) on stdout.
gpg_key_file_fingerprint() {
  printf 'parameters=%s\n' "${1:-}" >&2
  local fpr=""
  if [ -n "${1:-}" ] && [ -r "$1" ]; then
    fpr="$(gpg --show-keys --with-colons "$1" 2>/dev/null | awk -F: '$1 == "fpr" { print $10; exit }' || true)"
  fi
  printf '%s\n' "${fpr^^}"
}

# SmartGit is distributed as an official Linux archive rather than an Ubuntu
# repository. Keep the release URL and SHA-256 together so clean installs are
# reproducible and a changed upstream artifact cannot be installed silently.
# Pair rule (fail closed): a LIS_SMARTGIT_ARCHIVE_URL that is set and differs from
# the pinned default requires a matching LIS_SMARTGIT_ARCHIVE_SHA256 override too
# (see install_smartgit); a lone URL override is refused before any download.
SMARTGIT_DEFAULT_ARCHIVE_URL="https://download.smartgit.dev/smartgit/smartgit-26_1_059-linux-amd64.tar.gz"
SMARTGIT_DEFAULT_ARCHIVE_SHA256="ea7c7b7854c2e71385a8fb23814b4ec38fd8f6e63311d76a4d048754c124d50d"
: "${LIS_SMARTGIT_VERSION:=26.1.059}"
: "${LIS_SMARTGIT_ARCHIVE_URL:=$SMARTGIT_DEFAULT_ARCHIVE_URL}"
: "${LIS_SMARTGIT_ARCHIVE_SHA256:=$SMARTGIT_DEFAULT_ARCHIVE_SHA256}"
: "${LIS_SMARTGIT_INSTALL_ROOT:=/opt}"
: "${LIS_SMARTGIT_DESKTOP_FILE:=/usr/share/applications/smartgit.desktop}"
: "${LIS_SMARTGIT_LAUNCHER:=/usr/local/bin/smartgit}"

smartgit_install_dir() {
  printf '%s/smartgit-%s\n' "$LIS_SMARTGIT_INSTALL_ROOT" "$LIS_SMARTGIT_VERSION"
}

smartgit_current_dir() {
  printf '%s/smartgit\n' "$LIS_SMARTGIT_INSTALL_ROOT"
}

smartgit_runtime_package() {
  if apt-cache show libgtk-3-0t64 >/dev/null 2>&1; then
    printf '%s\n' libgtk-3-0t64
  elif apt-cache show libgtk-3-0 >/dev/null 2>&1; then
    printf '%s\n' libgtk-3-0
  else
    return 1
  fi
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

# smartgit_archive_pins_valid - Fail-closed pin guards for the SmartGit archive:
# refuse an empty checksum pin and a lone URL override that still carries the
# default payload pin.
# Parameters: none (reads the SMARTGIT_ARCHIVE_* globals).
# Returns: 0 when the pins are usable; 1 after logging the refusal.
smartgit_archive_pins_valid() {
  # Fail closed: never install an unverified archive. The pin above cannot be
  # silently emptied, but guard explicitly anyway.
  if [ -z "${LIS_SMARTGIT_ARCHIVE_SHA256:-}" ]; then
    log "error" "LIS_SMARTGIT_ARCHIVE_SHA256 is empty; refusing to install an unverified SmartGit archive from $LIS_SMARTGIT_ARCHIVE_URL"
    return 1
  fi

  # Pair rule (fail closed): a LIS_SMARTGIT_ARCHIVE_URL that differs from the pinned
  # default must be paired with a matching LIS_SMARTGIT_ARCHIVE_SHA256 override. A
  # lone URL override (sha256 still at the default pin) is refused before any
  # download, so a redirected URL can never ride on the default payload pin.
  if [ "$LIS_SMARTGIT_ARCHIVE_URL" != "$SMARTGIT_DEFAULT_ARCHIVE_URL" ] \
    && [ "${LIS_SMARTGIT_ARCHIVE_SHA256:-}" = "$SMARTGIT_DEFAULT_ARCHIVE_SHA256" ]; then
    log "error" "LIS_SMARTGIT_ARCHIVE_URL is overridden to $LIS_SMARTGIT_ARCHIVE_URL but LIS_SMARTGIT_ARCHIVE_SHA256 is not set to a matching override; a URL override requires LIS_SMARTGIT_ARCHIVE_SHA256 set too. Refusing to install."
    return 1
  fi
  return 0
}

# smartgit_download_archive - Download the SmartGit archive.
# Parameters: $1 - archive URL; $2 - destination path.
# Returns: 0 on download success; 1 after logging the failure.
smartgit_download_archive() {
  if ! curl -fsSL -o "$2" -- "$1"; then
    log "error" "Failed to download SmartGit archive from $1"
    return 1
  fi
  return 0
}

# smartgit_verify_archive - Check the downloaded archive against the pinned sha256.
# Parameters: $1 - archive path.
# Returns: 0 when the checksum matches; 1 after logging the mismatch.
smartgit_verify_archive() {
  if ! printf '%s  %s\n' "$LIS_SMARTGIT_ARCHIVE_SHA256" "$1" | sha256sum -c - >/dev/null; then
    log "error" "SmartGit archive checksum verification failed; refusing installation."
    return 1
  fi
  return 0
}

# smartgit_extract_archive - Extract the archive and check the expected payload.
# Parameters: $1 - archive path; $2 - extraction directory.
# Returns: 0 when the launcher and icons are present; 1 after logging the failure.
smartgit_extract_archive() {
  if ! tar -xzf "$1" -C "$2"; then
    log "error" "Failed to extract the SmartGit archive."
    return 1
  fi
  if [ ! -x "$2/smartgit/bin/smartgit.sh" ] || \
     [ ! -f "$2/smartgit/bin/smartgit.svg" ] || \
     [ ! -f "$2/smartgit/bin/smartgit-256.png" ]; then
    log "error" "SmartGit archive did not contain the expected launcher and PNG icon."
    return 1
  fi
  return 0
}

# smartgit_write_desktop_entry - Write and validate the SmartGit desktop entry.
# Parameters: $1 - desktop file path to write; $2 - stable install path (current_dir).
# Returns: 0 when the entry is written and valid; 1 after logging the failure.
smartgit_write_desktop_entry() {
  {
    printf '%s\n' '[Desktop Entry]' 'Version=1.0' 'Type=Application' 'Name=SmartGit'
    printf '%s\n' 'Comment=Git client' "Exec=$2/bin/smartgit.sh %U"
    printf '%s\n' "Icon=$2/bin/smartgit-256.png" 'Terminal=false'
    printf '%s\n' 'Categories=Development;RevisionControl;' 'StartupNotify=true'
    printf '%s\n' 'StartupWMClass=SmartGit'
  } >"$1"
  if command -v desktop-file-validate >/dev/null 2>&1 && \
     ! desktop-file-validate "$1"; then
    log "error" "Generated SmartGit desktop entry failed validation."
    return 1
  fi
  return 0
}

# smartgit_deploy - Move the extracted tree into place and wire up the stable
# symlink, launcher, desktop entry, and desktop database.
# Parameters: $1 - tmpdir; $2 - extracted dir; $3 - install_dir; $4 - current_dir; $5 - desktop_file; $6 - launcher.
# Returns: 0 on success; 1 after logging the failing step.
smartgit_deploy() {
  local tmpdir="$1" extracted="$2" install_dir="$3" current_dir="$4" desktop_file="$5" launcher="$6"
  if ! install -m 0755 -d "$LIS_SMARTGIT_INSTALL_ROOT" "$(dirname "$desktop_file")" "$(dirname "$launcher")"; then
    log "error" "Could not create SmartGit installation directories."
    return 1
  fi
  if [ -e "$install_dir" ] || [ -L "$install_dir" ]; then
    rm -rf -- "$install_dir"
  fi
  if ! mv "$extracted" "$install_dir"; then
    log "error" "Could not move SmartGit into $install_dir"
    return 1
  fi
  if ! ln -sfn "$install_dir" "$current_dir" || \
     ! ln -sfn "$current_dir/bin/smartgit.sh" "$launcher" || \
     ! install -m 0644 "$tmpdir/smartgit.desktop" "$desktop_file"; then
    log "error" "Could not finish SmartGit launcher or desktop-entry installation."
    return 1
  fi
  if command -v update-desktop-database >/dev/null 2>&1 && \
     ! update-desktop-database "$(dirname "$desktop_file")" >/dev/null 2>&1; then
    log "warn" "Could not refresh the desktop application database after SmartGit installation."
  fi
  return 0
}

install_smartgit() {
  local install_dir current_dir desktop_file launcher gtk_package
  install_dir="$(smartgit_install_dir)"
  current_dir="$(smartgit_current_dir)"
  desktop_file="$LIS_SMARTGIT_DESKTOP_FILE"
  launcher="$LIS_SMARTGIT_LAUNCHER"

  if smartgit_installation_complete; then
    msg "SmartGit ${LIS_SMARTGIT_VERSION} already installed, skipping"
    return 0
  fi

  smartgit_archive_pins_valid || return 1

  msg "Installing SmartGit ${LIS_SMARTGIT_VERSION} from the official archive"
  if gtk_package="$(smartgit_runtime_package)"; then
    apt_install "$gtk_package"
  else
    log "warn" "No GTK 3 runtime package is available in the current APT cache; continuing with SmartGit archive installation."
  fi

  local tmpdir archive
  tmpdir="$(mktemp -d)" || {
    log "error" "Could not create a temporary directory for SmartGit installation."
    return 1
  }
  archive="$tmpdir/smartgit.tar.gz"
  if ! smartgit_download_archive "$LIS_SMARTGIT_ARCHIVE_URL" "$archive" \
     || ! smartgit_verify_archive "$archive" \
     || ! smartgit_extract_archive "$archive" "$tmpdir"; then
    rm -rf -- "$tmpdir"
    return 1
  fi
  if ! smartgit_write_desktop_entry "$tmpdir/smartgit.desktop" "$current_dir"; then
    rm -rf -- "$tmpdir"
    return 1
  fi
  if ! smartgit_deploy "$tmpdir" "$tmpdir/smartgit" "$install_dir" "$current_dir" "$desktop_file" "$launcher"; then
    rm -rf -- "$tmpdir"
    return 1
  fi
  rm -rf -- "$tmpdir"
  log "info" "SmartGit ${LIS_SMARTGIT_VERSION} installed at $current_dir"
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

# install_google_chrome - Add the official Google Chrome APT repository and
# install google-chrome-stable. The signing key is downloaded, verified against
# the pinned GOOGLE_CHROME_SIGNING_KEY_FINGERPRINT (fail closed on mismatch),
# and only then dearmored into the keyring and scoped via signed-by.
# Parameters: none. LIS_APP_APT_DIR can override the APT configuration root.
# Returns: zero with the result reported in the installer log.
install_google_chrome() {
  if need_cmd google-chrome; then
    msg "Google Chrome already installed, skipping"
    return 0
  fi
  msg "Installing Google Chrome (stable)"
  local apt_dir="$LIS_APP_APT_DIR"
  local keyring="$apt_dir/keyrings/google-chrome.gpg"
  local source_list="$apt_dir/sources.list.d/google-chrome.list"
  local tmp_key tmp_dearmored fpr
  tmp_key="$(mktemp)"
  tmp_dearmored="$(mktemp)"
  if ! install -m 0755 -d "$apt_dir/keyrings" "$apt_dir/sources.list.d"; then
    log "error" "Could not create APT keyring/source directories under $apt_dir; skipping Chrome installation."
    rm -f -- "$tmp_key" "$tmp_dearmored"
    return 0
  fi
  if ! curl -fsSL "$GOOGLE_CHROME_SIGNING_KEY_URL" -o "$tmp_key"; then
    log "error" "Failed to download Google signing key; skipping Chrome installation."
    rm -f -- "$tmp_key" "$tmp_dearmored"
    return 0
  fi
  fpr="$(gpg_key_file_fingerprint "$tmp_key")"
  if [ -z "$fpr" ] || [ "$fpr" != "$GOOGLE_CHROME_SIGNING_KEY_FINGERPRINT" ]; then
    log "error" "Google signing key fingerprint mismatch: expected ${GOOGLE_CHROME_SIGNING_KEY_FINGERPRINT}, got '${fpr:-<unreadable>}'; refusing to trust the key. Skipping Chrome installation."
    rm -f -- "$tmp_key" "$tmp_dearmored"
    return 0
  fi
  log "info" "Google signing key fingerprint verified (${fpr})"
  if ! gpg --dearmor <"$tmp_key" >"$tmp_dearmored"; then
    log "error" "Failed to dearmor the verified Google signing key; skipping Chrome installation."
    rm -f -- "$tmp_key" "$tmp_dearmored"
    return 0
  fi
  chmod 0644 "$tmp_dearmored"
  mv -f "$tmp_dearmored" "$keyring"
  rm -f -- "$tmp_key"
  echo "deb [arch=$(dpkg --print-architecture) signed-by=$keyring] https://dl.google.com/linux/chrome/deb/ stable main" > "$source_list"
  if ! apt update -y; then
    log "error" "apt update failed while adding Google Chrome repository."
    return 0
  fi
  if ! apt install -y google-chrome-stable; then
    log "error" "Failed to install google-chrome-stable package."
    rm -f "$source_list"
    return 0
  fi
}

# etcher_release_api_url - Print the GitHub release API URL for the selected
# LIS_ETCHER_VERSION ('latest' or an explicit version).
# Parameters: none (reads LIS_ETCHER_VERSION).
# Returns: zero, printing the release API URL on stdout.
etcher_release_api_url() {
  if [[ "$LIS_ETCHER_VERSION" == "latest" ]]; then
    printf '%s\n' "https://api.github.com/repos/balena-io/etcher/releases/latest"
  else
    printf '%s\n' "https://api.github.com/repos/balena-io/etcher/releases/tags/v${LIS_ETCHER_VERSION#v}"
  fi
}

# etcher_release_assets - Extract the amd64 .deb name/URL and the SHA256SUMS
# asset URL from a release JSON document.
# Parameters: $1 - release JSON document.
# Returns: zero, printing deb name, deb URL, and sums URL on three lines.
etcher_release_assets() {
  local release_json="$1"
  printf '%s\n' \
    "$(printf '%s' "$release_json" | jq -r '.assets[]? | select(.name | test("_amd64[.]deb$")) | .name' | head -n 1)" \
    "$(printf '%s' "$release_json" | jq -r '.assets[]? | select(.name | test("_amd64[.]deb$")) | .browser_download_url' | head -n 1)" \
    "$(printf '%s' "$release_json" | jq -r '.assets[]? | select(.name == "SHA256SUMS.Linux.x64.txt") | .browser_download_url' | head -n 1)"
}

# etcher_download - Download one release asset into the per-run directory.
# Parameters: $1 - asset URL; $2 - destination path; $3 - asset label for errors.
# Returns: 0 on success; 1 after logging the download failure.
etcher_download() {
  if ! curl -fL "$1" -o "$2"; then
    log "error" "Failed to download $3 from $1"
    return 1
  fi
  return 0
}

# etcher_verify_deb - Verify the downloaded .deb against the same release's
# SHA256SUMS entry; fail closed on a missing entry or a mismatch.
# Parameters: $1 - tmpdir holding balena-etcher.deb and SHA256SUMS.Linux.x64.txt; $2 - deb name; $3 - release tag.
# Returns: 0 (logging the verified sha) when the checksum matches; 1 after logging the refusal.
etcher_verify_deb() {
  local tmpdir="$1" deb_name="$2" tag="$3"
  local expected_sha actual_sha
  expected_sha="$(awk -v f="$deb_name" '$2 == f { print $1; exit }' "$tmpdir/SHA256SUMS.Linux.x64.txt")"
  if [ -z "$expected_sha" ]; then
    log "error" "No SHA256SUMS entry for ${deb_name} in release ${tag:-unknown}; refusing to install."
    return 1
  fi
  actual_sha="$(sha256sum "$tmpdir/balena-etcher.deb" | cut -d' ' -f1)"
  if [ "$actual_sha" != "$expected_sha" ]; then
    log "error" "Etcher .deb sha256 mismatch: expected ${expected_sha}, got ${actual_sha}; refusing to install."
    return 1
  fi
  log "info" "Etcher ${deb_name} sha256 verified (${actual_sha})"
  return 0
}

# install_balena_etcher - Resolve a Balena Etcher release, download the amd64
# .deb together with the release's SHA256SUMS.Linux.x64.txt, verify the .deb
# sha256 against that checksum file, and only then 'apt install' it. Fails
# closed: on any mismatch or missing checksum entry the package is never
# installed. All downloads go to a per-run mktemp -d directory (no fixed /tmp
# path) that is removed by an EXIT trap. The resolved release tag is pinned in
# the installer log.
# Parameters: none. LIS_ETCHER_VERSION selects the release ('latest' or a version).
# Returns: zero with the result reported in the installer log.
install_balena_etcher() {
  printf 'parameters=none\n' >&2
  if need_cmd balena-etcher; then
    msg "balena-etcher already in PATH, skipping"
    printf '0\n' >&2
    return 0
  fi
  msg "Installing Balena Etcher (${LIS_ETCHER_VERSION})"
  apt_install curl jq
  local tmpdir release_api release_json tag deb_name deb_url sums_url
  if ! tmpdir="$(mktemp -d)"; then
    log "error" "Could not create a temporary directory for the Etcher install."
    printf '0\n' >&2
    return 0
  fi
  # Safety net: remove the per-run directory even on an unexpected exit. The
  # previous fixed /tmp/balena-etcher-install path was a predictable name that
  # could be raced with a symlink before rm -rf/mkdir; mktemp -d removes that
  # window. The explicit rm -rf "$tmpdir" calls below still clean up on every
  # normal return path.
  trap '[ -n "${tmpdir:-}" ] && rm -rf -- "$tmpdir"' EXIT
  release_api="$(etcher_release_api_url)"
  if ! release_json="$(curl -fsSL "$release_api")"; then
    log "error" "Failed to query Etcher release API"
    rm -rf "$tmpdir"
    printf '0\n' >&2
    return 0
  fi
  tag="$(printf '%s' "$release_json" | jq -r '.tag_name // empty')"
  # Pin the resolved tag in the log so the installed build is traceable.
  log "info" "Balena Etcher release resolved to tag ${tag:-unknown} (LIS_ETCHER_VERSION=${LIS_ETCHER_VERSION})"
  { read -r deb_name; read -r deb_url; read -r sums_url; } < <(etcher_release_assets "$release_json")
  if [ -z "$deb_url" ] || [ -z "$deb_name" ]; then
    log "error" "No amd64 Debian package found for Balena Etcher ${LIS_ETCHER_VERSION}."
    rm -rf "$tmpdir"
    printf '0\n' >&2
    return 0
  fi
  if [ -z "$sums_url" ]; then
    log "error" "Release ${tag:-unknown} has no SHA256SUMS.Linux.x64.txt asset; refusing to install an unverified package."
    rm -rf "$tmpdir"
    printf '0\n' >&2
    return 0
  fi
  if ! etcher_download "$deb_url" "$tmpdir/balena-etcher.deb" "Etcher package" \
     || ! etcher_download "$sums_url" "$tmpdir/SHA256SUMS.Linux.x64.txt" "Etcher checksums" \
     || ! etcher_verify_deb "$tmpdir" "$deb_name" "$tag"; then
    rm -rf "$tmpdir"
    printf '0\n' >&2
    return 0
  fi
  if ! apt install -y "$tmpdir/balena-etcher.deb"; then
    log "error" "Failed to install balena-etcher .deb package."
    rm -rf "$tmpdir"
    printf '0\n' >&2
    return 0
  fi
  rm -rf "$tmpdir"
  msg "Balena Etcher installed successfully"
  printf '0\n' >&2
  return 0
}

# install_gh_cli - Add the GitHub CLI APT repository and install gh. The
# archive keyring is downloaded, verified against the pinned
# GH_CLI_ARCHIVE_KEY_FINGERPRINT, and only then installed atomically into the
# keyring and scoped via signed-by. A download failure, unreadable key, or
# fingerprint mismatch fails closed: the GitHub CLI repo is never configured
# from an untrusted key and gh falls back to the Ubuntu package.
# Parameters: none. LIS_APP_APT_DIR can override the APT configuration root.
# Returns: zero with the result reported in the installer log.
install_gh_cli() {
  if need_cmd gh && gh_cli_apt_source_has_readable_keyring; then
    msg "GitHub CLI already installed, skipping"
    return 0
  fi
  if need_cmd gh; then
    log "warn" "GitHub CLI binary exists but its apt source keyring is missing or empty; repairing repository configuration."
  fi
  msg "Installing GitHub CLI (gh)"
  apt_install curl apt-transport-https gnupg
  local apt_dir="$LIS_APP_APT_DIR"
  local keyring="$GH_CLI_APT_KEYRING"
  local tmp_keyring="${keyring}.tmp"
  local source_list="$GH_CLI_APT_SOURCE"
  local fpr=""
  install -m 0755 -d "$apt_dir/keyrings" "$apt_dir/sources.list.d"
  log "info" "Downloading GitHub CLI apt keyring to ${keyring}"
  if curl -fsSL "$GH_CLI_ARCHIVE_KEYRING_URL" -o "$tmp_keyring"; then
    fpr="$(gpg_key_file_fingerprint "$tmp_keyring")"
    if [ -z "$fpr" ] || [ "$fpr" != "$GH_CLI_ARCHIVE_KEY_FINGERPRINT" ]; then
      log "error" "GitHub CLI keyring fingerprint mismatch: expected ${GH_CLI_ARCHIVE_KEY_FINGERPRINT}, got '${fpr:-<unreadable>}'; refusing to trust the key. Falling back to the Ubuntu gh package."
      rm -f -- "$tmp_keyring"
    else
      log "info" "GitHub CLI keyring fingerprint verified (${fpr})"
      chmod 0644 "$tmp_keyring"
      mv "$tmp_keyring" "$keyring"
      echo "deb [arch=$(dpkg --print-architecture) signed-by=${keyring}] https://cli.github.com/packages stable main" > "$source_list"
      if ! apt update -y; then
        log "error" "apt update failed after adding GitHub CLI repo; removing that source and falling back to Ubuntu gh package."
        rm -f "$source_list" "$keyring" "$tmp_keyring"
        apt update -y || log "warn" "apt update still failed after removing GitHub CLI repo; attempting gh install from existing package indexes."
      fi
    fi
  else
    log "error" "Failed to download GitHub CLI apt keyring from $GH_CLI_ARCHIVE_KEYRING_URL; falling back to the Ubuntu gh package."
    rm -f -- "$tmp_keyring"
  fi
  apt install -y gh
}

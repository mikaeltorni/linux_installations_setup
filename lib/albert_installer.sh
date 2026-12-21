#!/usr/bin/env bash
# albert_installer.sh — Albert launcher repository detection and installation
#
# Components:
#   - detect_albert_obs_series(): Map the host Ubuntu release to an OBS series.
#   - install_albert(): Install Albert. The OBS Release.key is fingerprint-pinned
#     (ALBERT_OBS_KEY_FINGERPRINT), dearmored into /etc/apt/keyrings, and scoped
#     to the repository via signed-by in the .list file. Login startup is owned
#     by the master [S] selection and linux_configuration_setup. The native
#     Applications provider is enabled here so installed desktop entries are
#     searchable immediately.

detect_albert_obs_series() {
  if [ -n "${LIS_ALBERT_OBS_SERIES:-}" ]; then
    printf '%s\n' "$LIS_ALBERT_OBS_SERIES"
    return 0
  fi
  local codename="" version_id="" os_release=""
  if command -v lsb_release >/dev/null 2>&1; then
    codename="$(lsb_release -cs 2>/dev/null || true)"
    version_id="$(lsb_release -rs 2>/dev/null || true)"
  fi
  if [ -r /etc/os-release ]; then
    os_release="$(cat /etc/os-release)"
    codename="${codename:-$(printf '%s\n' "$os_release" | awk -F= '$1=="VERSION_CODENAME"{gsub(/"/, "", $2); print $2; exit}')}"
    codename="${codename:-$(printf '%s\n' "$os_release" | awk -F= '$1=="UBUNTU_CODENAME"{gsub(/"/, "", $2); print $2; exit}')}"
    version_id="${version_id:-$(printf '%s\n' "$os_release" | awk -F= '$1=="VERSION_ID"{gsub(/"/, "", $2); print $2; exit}')}"
  fi
  case "${codename}:${version_id}" in
    noble:*|*:24.04*) echo "xUbuntu_24.04" ;;
    jammy:*|*:22.04*) echo "xUbuntu_22.04" ;;
    focal:*|*:20.04*) echo "xUbuntu_20.04" ;;
    *) echo "" ;;
  esac
}

configure_albert_applications_plugin() {
  local config="$TARGET_HOME/.config/albert/config"

  msg "Enabling Albert Applications provider"
  if ! run_as_target bash -c '
    set -e
    config="$1"
    install -m 0755 -d "$(dirname "$config")"
    [ -f "$config" ] || : >"$config"

    tmp="$(mktemp "${config}.tmp.XXXXXX")"
    trap '\''rm -f -- "$tmp"'\'' EXIT
    awk '\''
      function add_enabled() {
        if (in_applications && !enabled_seen) {
          print "enabled=true"
          enabled_seen=1
        }
      }
      /^\[/ {
        if ($0 == "[applications]") {
          applications_seen=1
          in_applications=1
          print
          next
        }
        if (in_applications) {
          add_enabled()
          in_applications=0
        }
      }
      in_applications && /^[[:space:]]*enabled[[:space:]]*=/ {
        if (!enabled_seen) {
          print "enabled=true"
          enabled_seen=1
        }
        next
      }
      { print }
      END {
        if (in_applications) add_enabled()
        if (!applications_seen) {
          print ""
          print "[applications]"
          print "enabled=true"
        }
      }
    '\'' "$config" >"$tmp"
    install -m 0644 "$tmp" "$config"
  ' _ "$config"; then
    log "warn" "Could not enable Albert Applications provider in $config."
    return 1
  fi
}

# Pinned primary GPG fingerprint of the OBS home:manuelschneid3r Release.key
# (verified identical across the xUbuntu_20.04/22.04/24.04 series directories:
# the key is per-repository, not per-series). This is deliberately a plain
# constant, NOT an env override: a fingerprint pin must fail closed and must
# never be silently overridable to empty.
ALBERT_OBS_KEY_FINGERPRINT="A4B83CD05FDF5C5178482D4A1488EB46E192A257"
ALBERT_OBS_REPO_BASE="https://download.opensuse.org/repositories/home:/manuelschneid3r"

# albert_obs_key_fingerprint - Print the primary key fingerprint of a
# downloaded Release.key file, normalized to upper case. Prints an empty line
# when the key cannot be read or parsed so callers fail closed.
# Parameters: $1 - path to the downloaded (ASCII-armored) Release.key.
# Returns: zero with the fingerprint (possibly empty) on stdout.
albert_obs_key_fingerprint() {
  printf 'parameters=%s\n' "${1:-}" >&2
  local fpr=""
  if [ -n "${1:-}" ] && [ -r "$1" ]; then
    fpr="$(gpg --show-keys --with-colons "$1" 2>/dev/null | awk -F: '$1 == "fpr" { print $10; exit }' || true)"
  fi
  printf '%s\n' "${fpr^^}"
}

# Install Albert using the Ubuntu OBS repository and configure its Applications provider.
# The repository Release.key is downloaded, verified against the pinned
# ALBERT_OBS_KEY_FINGERPRINT, dearmored into /etc/apt/keyrings (never the legacy
# trusted.gpg.d), and scoped to this repository via signed-by in the .list file.
# Parameters: none. LIS_ALBERT_APT_DIR can override the APT configuration root.
# Returns: zero with the result reported in the installer log.
install_albert() {
  printf 'parameters=none\n' >&2
  local series
  local apt_dir="${LIS_ALBERT_APT_DIR:-/etc/apt}"
  local source_file="$apt_dir/sources.list.d/home:manuelschneid3r.list"
  local key_file="$apt_dir/keyrings/home_manuelschneid3r.gpg"
  local legacy_key_file="$apt_dir/trusted.gpg.d/home_manuelschneid3r.gpg"
  series="$(detect_albert_obs_series)" || true
  if [ -z "$series" ]; then
    log "warn" "Could not detect Ubuntu codename for Albert OBS repo; skipping Albert install."
    printf '0\n' >&2
    return 0
  fi
  msg "Installing Albert launcher from OBS (${series})"
  # Reconfigure when the source list is missing OR the scoped keyring is
  # missing/empty (also repairs legacy trusted.gpg.d-only installs).
  if [ ! -f "$source_file" ] || [ ! -s "$key_file" ]; then
    local tmp_key tmp_dearmored fpr
    tmp_key="$(mktemp)"
    tmp_dearmored="$(mktemp)"
    if ! curl -fsSL "${ALBERT_OBS_REPO_BASE}/${series}/Release.key" -o "$tmp_key"; then
      log "error" "Failed to download the Albert OBS Release.key (${series}); skipping Albert install."
      rm -f -- "$tmp_key" "$tmp_dearmored"
      printf '0\n' >&2
      return 0
    fi
    fpr="$(albert_obs_key_fingerprint "$tmp_key")"
    if [ -z "$fpr" ] || [ "$fpr" != "$ALBERT_OBS_KEY_FINGERPRINT" ]; then
      log "error" "Albert OBS Release.key fingerprint mismatch: expected ${ALBERT_OBS_KEY_FINGERPRINT}, got '${fpr:-<unreadable>}'; refusing to trust the key. Skipping Albert install."
      rm -f -- "$tmp_key" "$tmp_dearmored"
      printf '0\n' >&2
      return 0
    fi
    log "info" "Albert OBS Release.key fingerprint verified (${fpr})"
    if ! install -m 0755 -d "$apt_dir/keyrings" "$apt_dir/sources.list.d"; then
      log "error" "Could not create APT keyring/source directories under ${apt_dir}; skipping Albert install."
      rm -f -- "$tmp_key" "$tmp_dearmored"
      printf '0\n' >&2
      return 0
    fi
    if ! gpg --dearmor <"$tmp_key" >"$tmp_dearmored"; then
      log "error" "Failed to dearmor the verified Albert OBS Release.key; skipping Albert install."
      rm -f -- "$tmp_key" "$tmp_dearmored"
      printf '0\n' >&2
      return 0
    fi
    chmod 0644 "$tmp_dearmored"
    mv -f "$tmp_dearmored" "$key_file"
    rm -f -- "$tmp_key"
    # Scope the key to this repository only via signed-by; never install the
    # key into the legacy trusted.gpg.d (which apt trusts for every repository).
    echo "deb [signed-by=${key_file}] ${ALBERT_OBS_REPO_BASE}/${series}/ /" > "$source_file"
    rm -f -- "$legacy_key_file"
    if ! apt update -y; then
      log "error" "apt update failed while adding Albert OBS repo; skipping Albert install."
      printf '0\n' >&2
      return 0
    fi
  fi
  if ! apt install -y albert; then
    log "error" "Failed to install albert from OBS (${series})."
    rm -f -- "$source_file" "$key_file"
    printf '0\n' >&2
    return 0
  fi
  configure_albert_applications_plugin || true
  msg "Albert launcher installed"
  printf '0\n' >&2
  return 0
}

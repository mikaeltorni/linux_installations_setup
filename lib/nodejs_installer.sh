#!/usr/bin/env bash
# Install and detect the Node.js 22 system runtime from NodeSource.
#
# The NodeSource setup script (setup_22.x) is deliberately NEVER downloaded or
# executed. Instead the signing key is fetched, verified against the pinned
# fingerprint below, dearmored into /etc/apt/keyrings, and the APT source is
# written directly with signed-by scoping.

LIS_NODEJS_MAJOR="${LIS_NODEJS_MAJOR:-22}"
: "${LIS_NODESOURCE_APT_DIR:=/etc/apt}"
NODESOURCE_KEY_URL="https://deb.nodesource.com/gpgkey/nodesource.gpg.key"
# Pinned primary GPG fingerprint of the NodeSource signing key
# (https://deb.nodesource.com/gpgkey/nodesource.gpg.key, verified 2026-12-07).
# Deliberately a plain constant, NOT an env override: the fingerprint pin must
# fail closed and never be silently overridable to empty.
NODESOURCE_GPG_FINGERPRINT="6F71F525282841EEDAF851B42F59B5F99B1BE0B4"

# nodesource_key_fingerprint - Print the primary key fingerprint of a
# downloaded NodeSource key file, normalized to upper case. Prints an empty
# line when the key cannot be read or parsed so callers fail closed.
# Parameters: $1 - path to the downloaded key file.
# Returns: zero with the fingerprint (possibly empty) on stdout.
nodesource_key_fingerprint() {
  printf 'parameters=%s\n' "${1:-}" >&2
  local fpr=""
  if [ -n "${1:-}" ] && [ -r "$1" ]; then
    fpr="$(gpg --show-keys --with-colons "$1" 2>/dev/null | awk -F: '$1 == "fpr" { print $10; exit }' || true)"
  fi
  printf '%s\n' "${fpr^^}"
}

# nodejs_major_version - Print the installed Node.js major version, or 0 when
# Node.js is unavailable or reports an unexpected version string.
nodejs_major_version() {
  if ! need_cmd node; then
    printf '0\n'
    return
  fi

  local version
  version="$(node --version 2>/dev/null || true)"
  if [[ "$version" =~ ^v([0-9]+)([.][0-9]+){2}$ ]]; then
    printf '%s\n' "${BASH_REMATCH[1]}"
  else
    printf '0\n'
  fi
}

# detect_nodejs_22 - Return success only when the active node binary is major
# version 22. This deliberately rejects newer majors because the component
# promises the Node.js 22 LTS release line.
detect_nodejs_22() {
  [[ "$(nodejs_major_version)" == "$LIS_NODEJS_MAJOR" ]]
}

# install_nodejs_22 - Configure NodeSource's signed Node.js 22 APT repository
# WITHOUT executing the downloaded setup script: the signing key is verified
# against NODESOURCE_GPG_FINGERPRINT, dearmored into the keyring, and the
# sources list is written with signed-by scoping. Then install the nodejs
# package, which includes npm. Safe to rerun. Root-gated by the component
# preflight (lis_preflight -> ensure_root), as before.
# Parameters: none.
# Returns: zero when Node.js 22 is present or installed; non-zero when the
# key cannot be verified or the repository/package setup fails.
install_nodejs_22() {
  printf 'parameters=none\n' >&2
  if detect_nodejs_22; then
    msg "Node.js 22 is already installed"
    printf '0\n' >&2
    return 0
  fi

  msg "Installing Node.js 22 and npm from NodeSource"
  apt_install ca-certificates curl gnupg

  local raw_key key_tmp fpr keyring list_file
  local keyring="${LIS_NODESOURCE_APT_DIR}/keyrings/nodesource.gpg"
  local list_file="${LIS_NODESOURCE_APT_DIR}/sources.list.d/nodesource.list"
  raw_key="$(mktemp)"
  key_tmp="$(mktemp)"
  if ! curl -fsSL --max-time 300 "$NODESOURCE_KEY_URL" -o "$raw_key"; then
    rm -f -- "$raw_key" "$key_tmp"
    log "error" "Failed to download the NodeSource signing key from $NODESOURCE_KEY_URL"
    printf '1\n' >&2
    return 1
  fi
  fpr="$(nodesource_key_fingerprint "$raw_key")"
  if [ -z "$fpr" ] || [ "$fpr" != "$NODESOURCE_GPG_FINGERPRINT" ]; then
    log "error" "NodeSource signing key fingerprint mismatch: expected ${NODESOURCE_GPG_FINGERPRINT}, got '${fpr:-<unreadable>}'; refusing to trust the key"
    rm -f -- "$raw_key" "$key_tmp"
    printf '1\n' >&2
    return 1
  fi
  log "info" "NodeSource signing key fingerprint verified (${fpr})"

  if ! install -m 0755 -d "${LIS_NODESOURCE_APT_DIR}/keyrings" "${LIS_NODESOURCE_APT_DIR}/sources.list.d"; then
    rm -f -- "$raw_key" "$key_tmp"
    log "error" "Could not create NodeSource APT directories under ${LIS_NODESOURCE_APT_DIR}"
    printf '1\n' >&2
    return 1
  fi
  if ! gpg --dearmor <"$raw_key" >"$key_tmp"; then
    rm -f -- "$raw_key" "$key_tmp"
    log "error" "Failed to dearmor the verified NodeSource signing key"
    printf '1\n' >&2
    return 1
  fi
  chmod 0644 "$key_tmp"
  mv -f "$key_tmp" "$keyring"
  rm -f -- "$raw_key"
  echo "deb [arch=amd64 signed-by=${keyring}] https://deb.nodesource.com/node_${LIS_NODEJS_MAJOR}.x nodistro main" > "$list_file"

  log "info" "Configuring the NodeSource Node.js ${LIS_NODEJS_MAJOR} APT repository (no setup script executed)"
  if ! apt update -y; then
    log "error" "apt update failed after adding the NodeSource repository"
    rm -f -- "$list_file" "$keyring"
    printf '1\n' >&2
    return 1
  fi

  apt_install nodejs
  if ! detect_nodejs_22; then
    log "error" "Node.js 22 installation completed but the active node major is $(nodejs_major_version)"
    printf '1\n' >&2
    return 1
  fi
  msg "Installed Node.js $(node --version) with npm $(npm --version)"
  printf '0\n' >&2
  return 0
}

#!/usr/bin/env bash
# nodejs_installer.sh — detect and install the Node.js 22 system runtime.

LIS_NODEJS_MAJOR="${LIS_NODEJS_MAJOR:-22}"
: "${LIS_NODESOURCE_APT_DIR:=/etc/apt}"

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
# Parameters: none.
# Returns: zero when the requested Node major and a working npm are active.
detect_nodejs_22() {
  printf 'parameters=none\n' >&2
  local status=1 npm_version
  if [[ "$(nodejs_major_version)" == "$LIS_NODEJS_MAJOR" ]] &&
      npm_version="$(npm --version 2>/dev/null)" &&
      [[ "$npm_version" =~ ^[0-9]+[.][0-9]+[.][0-9]+$ ]]; then
    status=0
  fi
  printf '%s\n' "$status" >&2
  return "$status"
}

# Install Node.js 22 with npm from NodeSource's signed APT repository.
# Parameters: none.
# Returns: zero when Node.js 22 and npm are active; non-zero when the key cannot be
# verified or the repository or package setup fails.
install_nodejs_22() {
  printf 'parameters=none\n' >&2
  if detect_nodejs_22; then
    msg "Node.js 22 is already installed"
    printf '0\n' >&2
    return 0
  fi
  if ! lis_native install-nodejs "$LIS_NODESOURCE_APT_DIR" "$LIS_NODEJS_MAJOR"; then
    printf '1\n' >&2
    return 1
  fi
  hash -r
  if ! detect_nodejs_22; then
    log "error" "Node.js 22 installation completed but verification failed (active node major is $(nodejs_major_version), working npm required)"
    printf '1\n' >&2
    return 1
  fi
  msg "Installed Node.js $(node --version) with npm $(npm --version)"
  printf '0\n' >&2
  return 0
}

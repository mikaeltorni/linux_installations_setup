#!/usr/bin/env bash
# native.sh — build and call lis-tools, the Rust program behind the installers.
#
# Kept in Bash because it runs before the program exists. Detection, package
# groups and removal never need it, so they work without a Rust toolchain.

LIS_NATIVE_BIN="$SCRIPT_DIR/target/release/lis-tools"

# Test whether lis-tools is built from the current sources.
# Parameters: none.
# Returns: zero when the program exists and no source is newer.
lis_native_is_fresh() {
  local newer
  [ -x "$LIS_NATIVE_BIN" ] || return 1
  newer="$(find "$SCRIPT_DIR/src" "$SCRIPT_DIR/Cargo.toml" "$SCRIPT_DIR/Cargo.lock" \
    -type f -newer "$LIS_NATIVE_BIN" -print -quit)" || return 1
  [ -z "$newer" ]
}

# Build lis-tools when it is missing or outdated. The build runs as the desktop
# user, whose rustup toolchain sudo would hide and who owns the checkout. A
# machine without cargo gets Ubuntu's signed cargo package.
# Parameters: none.
# Returns: zero when the program is ready, non-zero after logging the failure.
lis_native_build() {
  printf 'parameters=none\n' >&2
  local -a as_owner=(run_as_target env "PATH=$TARGET_HOME/.cargo/bin:$PATH")
  if lis_native_is_fresh; then
    printf '0\n' >&2
    return 0
  fi
  if ! "${as_owner[@]}" sh -c 'command -v cargo' >/dev/null 2>&1; then
    msg "Installing cargo to build the installer program"
    if ! is_root || ! apt_install cargo; then
      log "error" "cargo is required to build lis-tools and could not be installed"
      printf '1\n' >&2
      return 1
    fi
  fi
  msg "Building the installer program"
  # A root-owned checkout is not writable for the desktop user.
  "${as_owner[@]}" test -w "$SCRIPT_DIR" || as_owner=(env "PATH=$PATH")
  if ! "${as_owner[@]}" cargo build --quiet --release --locked \
      --manifest-path "$SCRIPT_DIR/Cargo.toml" --target-dir "$SCRIPT_DIR/target"; then
    log "error" "Could not build lis-tools"
    printf '1\n' >&2
    return 1
  fi
  printf '0\n' >&2
}

# Run one lis-tools command and take over the state it reports.
# Parameters: $@ - command and operands.
# Returns: the command's status, or one when the program cannot be prepared.
lis_native() {
  printf 'parameters=%s\n' "$*" >&2
  local report kind value status=0
  if ! lis_native_build || ! report="$(mktemp)"; then
    printf '1\n' >&2
    return 1
  fi
  LIS_NATIVE_REPORT="$report" APT_UPDATED="${APT_UPDATED:-0}" \
    LIS_INSTALLER_LOG_LEVEL="${LIS_INSTALLER_LOG_LEVEL:-info}" \
    LIS_INSTALLER_PRODUCTION="${LIS_INSTALLER_PRODUCTION:-0}" \
    "$LIS_NATIVE_BIN" "$@" || status=$?
  while IFS=$'\t' read -r kind value; do
    case "$kind" in
      sudo) note_sudo_required "$value" ;;
      apt-updated) APT_UPDATED=1 ;;
    esac
  done <"$report"
  rm -f -- "$report"
  printf '%s\n' "$status" >&2
  return "$status"
}

#!/usr/bin/env bash
# apt_signing_key.sh — Pinned APT signing-key download, verification and install
#
# Components:
#   - gpg_key_file_fingerprint(): Print a key file's primary fingerprint.
#   - fetch_pinned_apt_key(): Download a key and keep it only when it matches
#     the pinned fingerprint.
#   - install_pinned_apt_key(): Fetch, dearmor and install a scoped keyring.
#
# Repository owners keep their URL, pinned fingerprint, source line and the
# reaction to a failure. Requires log() from the caller.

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

# fetch_pinned_apt_key - Download a signing key and accept it only when its
# primary fingerprint equals the pin. An empty pin never matches.
# Parameters: $1 - key label for messages; $2 - key URL; $3 - pinned
#   fingerprint; $4 - destination file; remaining - extra curl options.
# Returns: 0 with the verified key at the destination; 1 after logging the
#   failure and removing the destination.
fetch_pinned_apt_key() {
  printf 'parameters=%s\n' "$*" >&2
  local label="$1" url="$2" expected="$3" dest="$4" fpr
  shift 4
  if ! curl -fsSL "$@" "$url" -o "$dest"; then
    log "error" "Failed to download the $label from $url"
    rm -f -- "$dest"
    printf '1\n' >&2
    return 1
  fi
  fpr="$(gpg_key_file_fingerprint "$dest")"
  if [ -z "$fpr" ] || [ "$fpr" != "$expected" ]; then
    log "error" "$label fingerprint mismatch: expected ${expected}, got '${fpr:-<unreadable>}'; refusing to trust the key"
    rm -f -- "$dest"
    printf '1\n' >&2
    return 1
  fi
  log "info" "$label fingerprint verified (${fpr})"
  printf '0\n' >&2
  return 0
}

# install_pinned_apt_key - Fetch a pinned signing key, dearmor it and move it
# into the APT keyring directory. Nothing under the APT root changes until the
# key is verified. Also creates sources.list.d for the caller's source line.
# Parameters: $1 - key label for messages; $2 - key URL; $3 - pinned
#   fingerprint; $4 - APT root; $5 - keyring file inside that root's keyrings
#   directory; remaining - extra curl options.
# Returns: 0 when the keyring is installed; 1 after logging the failure.
install_pinned_apt_key() {
  printf 'parameters=%s\n' "$*" >&2
  local label="$1" url="$2" expected="$3" apt_dir="$4" keyring="$5"
  local tmp_key tmp_dearmored status=0
  shift 5
  tmp_key="$(mktemp)"
  tmp_dearmored="$(mktemp)"
  if ! fetch_pinned_apt_key "$label" "$url" "$expected" "$tmp_key" "$@"; then
    status=1
  elif ! install -m 0755 -d "$apt_dir/keyrings" "$apt_dir/sources.list.d"; then
    log "error" "Could not create APT keyring/source directories under $apt_dir"
    status=1
  elif ! gpg --dearmor <"$tmp_key" >"$tmp_dearmored"; then
    log "error" "Failed to dearmor the verified $label"
    status=1
  elif ! chmod 0644 "$tmp_dearmored" || ! mv -f "$tmp_dearmored" "$keyring"; then
    log "error" "Could not install the $label at $keyring"
    status=1
  fi
  rm -f -- "$tmp_key" "$tmp_dearmored"
  printf '%s\n' "$status" >&2
  return "$status"
}

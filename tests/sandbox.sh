#!/usr/bin/env bash
# sandbox.sh — keep tests away from the real system.
#
# Source this first. PATH then holds only test stubs and links to harmless
# tools, so a command without a stub is not found instead of reaching the host.
# HOME is temporary and the desktop session is unreachable.

# Build before cargo leaves PATH; tests never build the real checkout.
_sandbox_project="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cargo build --quiet --release --locked --manifest-path "$_sandbox_project/Cargo.toml" \
  --target-dir "$_sandbox_project/target" || exit 99

SANDBOX_DIR="$(mktemp -d)" || exit 99
STUB_DIR="$SANDBOX_DIR/stubs"
STUB_CALLS="$SANDBOX_DIR/calls"
export STUB_CALLS
trap '/bin/rm -rf -- "$SANDBOX_DIR"' EXIT
mkdir "$STUB_DIR" "$SANDBOX_DIR/tools" "$SANDBOX_DIR/home" || exit 99
: >"$STUB_CALLS"

# Replace one command and record its calls.
# Parameters: $1 - command name; $2 - Bash body.
# Returns: the write status.
stub() {
  printf '#!/bin/bash\nprintf "%%s\\n" "%s $*" >>"$STUB_CALLS"\n%s\n' "$1" "$2" >"$STUB_DIR/$1" &&
    chmod +x "$STUB_DIR/$1"
}

for _sandbox_tool in awk basename bash cat chmod cmp cp cut date desktop-file-validate dirname \
  env find flock grep gzip head hostname install jq ln ls mkdir mktemp mv python3 readlink \
  realpath rm sed sh sha256sum sleep sort stat tail tar tee test touch tr true uname uniq wc; do
  # Optional tools stay missing, which the code under test must handle.
  _sandbox_path="$(type -P "$_sandbox_tool")" || continue
  ln -s "$_sandbox_path" "$SANDBOX_DIR/tools/$_sandbox_tool" || exit 99
done
for _sandbox_tool in apt apt-get apt-cache cargo curl gpg sudo pkexec snap systemctl sysctl dpkg \
  gsettings dconf grub-reboot grub-editenv nvidia-smi ubuntu-drivers update-desktop-database; do
  stub "$_sandbox_tool" 'exit 97' || exit 99
done
# STUB_UID selects the privilege level; every account's home is the sandbox.
cat >"$STUB_DIR/id" <<'EOF' || exit 99
#!/bin/bash
if [ "$*" = "-u" ]; then printf '%s\n' "${STUB_UID:-0}"; else exec /usr/bin/id "$@"; fi
EOF
printf '#!/bin/bash\nprintf "%%s:x:1000:1000::%%s:/bin/bash\\n" "$2" "%s"\n' "$SANDBOX_DIR/home" \
  >"$STUB_DIR/getent" || exit 99
chmod +x "$STUB_DIR/id" "$STUB_DIR/getent" || exit 99

export PATH="$STUB_DIR:$SANDBOX_DIR/tools" HOME="$SANDBOX_DIR/home"
export XDG_STATE_HOME="${XDG_STATE_HOME_FOR_TEST:-$SANDBOX_DIR/state}"
unset DBUS_SESSION_BUS_ADDRESS DISPLAY WAYLAND_DISPLAY XDG_RUNTIME_DIR XDG_CONFIG_HOME SUDO_USER
unset LIS_NVIDIA_DRIVER_PACKAGE "${!LIS_BLUETOOTH_@}" "${!LIS_INOTIFY_@}" "${!LIS_SMARTGIT_@}"
hash -r
unset _sandbox_project _sandbox_tool _sandbox_path

# Refuse to run any test when a host-changing command escapes the sandbox.
for _sandbox_tool in apt sudo pkexec systemctl snap; do
  if [ "$(type -P "$_sandbox_tool")" != "$STUB_DIR/$_sandbox_tool" ]; then
    printf 'sandbox: %s is not stubbed\n' "$_sandbox_tool" >&2
    exit 99
  fi
done
unset _sandbox_tool

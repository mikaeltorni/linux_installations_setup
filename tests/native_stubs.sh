#!/usr/bin/env bash
# native_stubs.sh — PATH stand-ins for the commands lis-tools runs.
#
# lis-tools is a separate process, so shell functions cannot replace its
# commands. Source this after setting PROJECT_DIR. Every command that could
# change the host fails until a test replaces its stub.

STUB_DIR="$(mktemp -d)"
STUB_CALLS="$STUB_DIR/calls"
export STUB_CALLS
: >"$STUB_CALLS"
trap 'rm -rf -- "$STUB_DIR"' EXIT

# Replace one command on PATH and record its calls.
# Parameters: $1 - command name; $2 - Bash body.
# Returns: the write status.
stub() {
  printf '#!/bin/bash\nprintf "%%s\\n" "%s $*" >>"$STUB_CALLS"\n%s\n' "$1" "$2" >"$STUB_DIR/$1"
  chmod +x "$STUB_DIR/$1"
}

for _stub_name in apt apt-get apt-cache curl gpg sudo snap systemctl sysctl dpkg \
  grub-reboot grub-editenv nvidia-smi ubuntu-drivers update-desktop-database; do
  stub "$_stub_name" 'exit 97'
done
unset _stub_name
# lis-tools reads its privilege level from id -u; STUB_UID selects it.
cat >"$STUB_DIR/id" <<'EOF'
#!/bin/bash
if [ "$*" = "-u" ]; then printf '%s\n' "${STUB_UID:-0}"; else exec /usr/bin/id "$@"; fi
EOF
chmod +x "$STUB_DIR/id"
export PATH="$STUB_DIR:$PATH"

# Shell-side helpers the installer normally gets from the framework.
SCRIPT_DIR="$PROJECT_DIR"
TARGET_HOME="${TARGET_HOME:-$HOME}"
is_root() { [ "$(id -u)" -eq 0 ]; }
run_as_target() { "$@"; }
need_cmd() { command -v "$1" >/dev/null 2>&1; }
msg() { printf '\n==> %s\n' "$*"; }
SUDO_NOTES=()
note_sudo_required() { SUDO_NOTES+=("$1"); }
source "$PROJECT_DIR/lib/logging.sh"
source "$PROJECT_DIR/lib/native.sh"

#!/usr/bin/env bash
# native_stubs.sh — sandbox plus the shell helpers the framework normally gives.
#
# lis-tools is a separate process, so shell functions cannot replace its
# commands; use stub. Source this after setting PROJECT_DIR.

source "$PROJECT_DIR/tests/sandbox.sh"
SCRIPT_DIR="$PROJECT_DIR"
TARGET_HOME="$HOME"

# Test for simulated root. Parameters: none. Returns: zero for user zero.
is_root() { [ "$(id -u)" -eq 0 ]; }
# Run a command directly. Parameters: $@ - command. Returns: its status.
run_as_target() { "$@"; }
# Test for a command. Parameters: $1 - name. Returns: zero when it exists.
need_cmd() { command -v "$1" >/dev/null 2>&1; }
# Print a status line. Parameters: $* - message. Returns: zero.
msg() { printf '\n==> %s\n' "$*"; }
SUDO_NOTES=()
# Record a deferred step. Parameters: $1 - step. Returns: zero.
note_sudo_required() { SUDO_NOTES+=("$1"); }
source "$PROJECT_DIR/lib/logging.sh"
source "$PROJECT_DIR/lib/native.sh"

#!/usr/bin/env bash
# test_hardware.sh — Tests for lib/hardware.sh functions
# Run with: bash tests/test_hardware.sh

set -euo pipefail

TEST_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$TEST_SCRIPT_DIR")"

LIS_INSTALLER_LOG_LEVEL=error
source "$TEST_SCRIPT_DIR/native_stubs.sh"
source "$PROJECT_DIR/lib/hardware.sh"
export LIS_NVIDIA_APT_CONFIG_DIR="$STUB_DIR/apt.conf.d"
unset LIS_NVIDIA_DRIVER_PACKAGE

run_tests() {
  local passed=0 failed=0 total=0

  # Install with stubbed commands and print the driver package APT received.
  # Parameters: none; the stubs decide what is available.
  # Returns: zero, printing the package or nothing.
  installed_driver() {
    : >"$STUB_CALLS"
    install_nvidia_drivers >/dev/null 2>&1 || true
    sed -n 's/^apt install -y \(nvidia-driver.*\)/\1/p' "$STUB_CALLS"
  }

  # Compare a value and count the result.
  # Parameters: $1 - description; $2 - actual; $3 - expected.
  # Returns: zero.
  check_equal() {
    ((total++)) || true
    echo -n "  $1... "
    if [ "$2" = "$3" ]; then
      echo "PASS"
      ((passed++)) || true
    else
      echo "FAIL: got '$2', expected '$3'"
      ((failed++)) || true
    fi
  }

  stub apt 'exit 0'
  stub systemctl 'exit 0'
  stub ubuntu-drivers 'echo "driver   : nvidia-driver-580-open - distro non-free recommended"'
  check_equal "selects ubuntu-drivers recommendation" "$(installed_driver)" nvidia-driver-580-open
  check_equal "override wins over the recommendation" \
    "$(export LIS_NVIDIA_DRIVER_PACKAGE=nvidia-driver-1; installed_driver)" nvidia-driver-1
  stub ubuntu-drivers 'exit 1'
  stub apt-cache 'exit 0'
  check_equal "prefers the newest fallback" "$(installed_driver)" nvidia-driver-595-open
  stub apt-cache 'exit 1'
  check_equal "installs no driver when none is known" "$(installed_driver)" ""
  check_equal "tries every fallback, newest first" \
    "$(sed -n 's/^apt-cache show nvidia-driver-//p' "$STUB_CALLS" | tr '\n' ' ')" \
    "595-open 595 590 580 570 "
  check_equal "enables the persistence service" \
    "$(grep -c '^systemctl enable nvidia-persistenced' "$STUB_CALLS")" 1

  ((total++)) || true
  echo -n "  detects NVIDIA hardware through lspci... "
  lspci() { printf '01:00.0 VGA compatible controller: NVIDIA Corporation Device\n'; }
  if nvidia_gpu_detected; then
    echo "PASS"
    ((passed++)) || true
  else
    echo "FAIL"
    ((failed++)) || true
  fi

  echo ""
  echo "Results: $passed passed, $failed failed ($total total)"
  [ "$failed" -eq 0 ]
}

run_tests

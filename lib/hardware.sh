#!/usr/bin/env bash
# hardware.sh — NVIDIA GPU detection and driver installation.

# Test for an NVIDIA GPU.
# Parameters: none.
# Returns: zero when nvidia-smi exists or lspci lists an NVIDIA device.
nvidia_gpu_detected() {
  command -v nvidia-smi >/dev/null 2>&1 ||
    { command -v lspci >/dev/null 2>&1 && lspci -nn | grep -qi 'NVIDIA'; }
}

# Install the update policy, driver, CUDA packages and persistence service.
# Parameters: none.
# Returns: zero, or non-zero when the policy or service setup fails.
install_nvidia_drivers() {
  lis_native install-nvidia "$SCRIPT_DIR/assets/apt/52nvidia-session-safety" \
    "${LIS_NVIDIA_APT_CONFIG_DIR:-/etc/apt/apt.conf.d}/52nvidia-session-safety"
}

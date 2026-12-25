#!/usr/bin/env bash
# inotify_limits.sh — settings, detection and removal of the inotify drop-in.
#
# systemd user logs "Failed to add control inotify watch ... No space left on
# device" when fs.inotify.max_user_instances (default 128) is exhausted. That
# stalls cgroup watches and feels like input lag even when the disk is not full.

INOTIFY_SYSCTL_FILE="${LIS_SYSCTL_D:-/etc/sysctl.d}/99-inotify-desktop.conf"
INOTIFY_MAX_USER_INSTANCES="${LIS_INOTIFY_MAX_USER_INSTANCES:-1024}"

# Write the sysctl drop-in and apply it live; deferred when not root.
# Parameters: none.
# Returns: zero on success or deferral, non-zero when the file is not written.
configure_inotify_limits() {
  lis_native configure-inotify "$INOTIFY_SYSCTL_FILE" "$INOTIFY_MAX_USER_INSTANCES" \
    "${LIS_INOTIFY_MAX_USER_WATCHES:-524288}" "${LIS_INOTIFY_MAX_QUEUED_EVENTS:-65536}"
}

# Test whether the drop-in has the expected instance limit.
# Parameters: none.
# Returns: zero when it does.
inotify_limits_configured() {
  [ -f "$INOTIFY_SYSCTL_FILE" ] && \
    grep -q "fs.inotify.max_user_instances = ${INOTIFY_MAX_USER_INSTANCES}" \
      "$INOTIFY_SYSCTL_FILE"
}

# Delete the drop-in. Live kernel values stay until reboot.
# Parameters: none.
# Returns: the removal status.
remove_inotify_limits() {
  rm -f "$INOTIFY_SYSCTL_FILE"
}

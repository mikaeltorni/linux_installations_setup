# NVIDIA driver updates and GPU troubleshooting

[Back to the Linux Installation Setup README](../README.md)

## NVIDIA driver updates and GPU readings

The `nvidia` component installs
`/etc/apt/apt.conf.d/52nvidia-session-safety` before installing drivers.
It excludes NVIDIA driver packages, `libnvidia-*`, the NVIDIA Xorg driver,
and NVIDIA kernel-module/object/signature packages from unattended upgrades.
Other automatic security updates and existing package exclusions remain enabled.
This uses the upstream
[`Unattended-Upgrade::Package-Blacklist`](https://github.com/mvo5/unattended-upgrades#supported-options)
setting; it does not hold packages or prevent manual APT updates.

NVIDIA updates, including driver security fixes, must now be applied manually
when you can save your work and restart afterward. A manual driver update can
still produce a temporary mismatch until reboot. A full system upgrade or the
graphical updater can update these packages too, so schedule those accordingly.

Install or reconfigure just this component without an automatic reboot:

```bash
sudo INSTALLER_NO_REBOOT=1 bash install.sh --select nvidia
sudo INSTALLER_NO_REBOOT=1 bash install.sh --reconfigure nvidia
```

For an existing installation that only needs the prevention policy, run from
this repository's root:

```bash
sudo install -D -m 0644 assets/apt/52nvidia-session-safety /etc/apt/apt.conf.d/52nvidia-session-safety
apt-config dump | grep 'Unattended-Upgrade::Package-Blacklist'
```

The policy takes effect for the next unattended-upgrade run without a service
restart. Policy deployment failures stop NVIDIA package installation. The
policy helper records an exact sudo command when called without privileges;
the full base-system installer still requires root.

If `nvidia-smi` reports `Driver/library version mismatch`, compare the running
module with the installed one:

```bash
cat /proc/driver/nvidia/version
modinfo -F version nvidia
dkms status
```

When the updated module is installed for the kernel you will boot, save your
work and restart through the desktop. Do not unload the driver used by the
running graphical session. After login, verify `nvidia-smi -L` and taskbar GPU
readings. If they still fail, inspect kernel/DKMS logs; do not repeatedly
reinstall drivers or clear taskbar device settings. The installer reports
NVML failures and gives reboot guidance specifically for a version mismatch.

To restore automatic NVIDIA updates later, remove only
`/etc/apt/apt.conf.d/52nvidia-session-safety`; existing APT configuration is
retained.

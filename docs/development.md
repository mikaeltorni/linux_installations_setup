# Develop and test the Ubuntu package installer

[Back to the Linux Installation Setup README](../README.md)

## Tests

The tests do not install packages. `tests/sandbox.sh` gives installer tests a
temporary home and a `PATH` with only stubs and harmless tools, so a command
without a stub fails instead of reaching the system. Files named `check_*` are
separate checks; some need a disposable live session.

```bash
python3 -m pytest -q tests
cargo test
for test_file in tests/test_*.sh; do
  bash "$test_file"
done
```

For syntax checks:

```bash
bash -n install.sh lib/*.sh tests/*.sh
python3 -m py_compile tests/*.py
```

## Module Layout

The shell files are sourced by the menu, which calls their functions. They hold
settings, detection, removal and package lists. `lis-tools`, the Rust program in
`src/`, does the installation work.

- `lib/native.sh`: builds `lis-tools` when it is missing or older than its
  sources, runs it and collects its deferred steps
- `lib/apt_packages.sh`: APT cache management and selectable package groups,
  including GParted and the opt-in essential hardware support group
- `lib/app_installer.sh`, `src/packages.rs`: Chrome, GitHub CLI and Node.js
- `src/apt_source.rs`: pinned signing keys and repository files
- `src/etcher.rs`, `src/smartgit.rs`: checksum-verified downloads
- `lib/albert_installer.sh`, `src/albert.rs`: Albert OBS series, installation
  and Applications provider
- `lib/snap_installer.sh`: Snap application installation
- `lib/hardware.sh`, `src/nvidia.rs`: NVIDIA detection, driver selection, update
  policy, NVML health reporting and service setup
- `src/system.rs`: messages, commands and temporary files shared by all steps
- `assets/apt/52nvidia-session-safety`: additive unattended-upgrade exclusions
  for NVIDIA drivers, libraries, and versioned kernel-module packages
- `lib/bluetooth.sh`, `src/bluetooth.rs`: GRUB backup and one-time kernel selection for Bluetooth
- `lib/inotify_limits.sh`, `src/inotify.rs`: sysctl drop-in raising inotify instances/watches
- `lib/apt_helpers.sh`: Compatibility entry that sources package and app installers
- `lib/lifecycle.sh`: Detect/uninstall helpers for selectable applications
- `lib/nodejs_installer.sh`: Node.js 22 runtime installation
- `lib/system_services.sh`: GitHub CLI authentication
- `lib/logging.sh`: Centralized Bash installer logging


## Notes

- Package and application installs are designed to be rerunnable.
- APT update failures are logged and installation continues where possible.
- GitHub authentication is skipped in non-interactive runs unless
  `LIS_INSTALLER_REQUIRE_GITHUB_LOGIN=1`.
- NVIDIA service enablement is best-effort because service names vary by
  driver package and Ubuntu release.
- `bluetooth_kernel_fix` is an opt-in workaround for the author's MediaTek
  MT7922 system. It depends on `essential_drivers`, backs up
  `/etc/default/grub` as `/etc/default/grub.backup.<timestamp>`, resolves the
  exact kernel menu ID from `/boot/grub/grub.cfg`, and writes a one-time
  `next_entry` with `grub-reboot`. It does not reboot; use
  `LIS_BLUETOOTH_KERNEL_VERSION` to target a different installed kernel.
  On an Ubuntu live ISO without an installed GRUB menu, the installer skips
  kernel selection and leaves the boot configuration unchanged. Test this
  path on a disposable live session with `bash tests/check_live_bluetooth.sh`.
- Extension `metadata.json` pinning lives in `linux_configuration_setup`
  (`lcs-tools patch-metadata`), not in this repository.


## Repository dependencies

This repository installs and runs **standalone** — it has no hard dependency on
any sibling setup repository.

- **Installer support:** the maintained MIT library is included in
  `.installer-support/`, with its license and verifiable source manifest.
  Framework discovery works offline without a private checkout or credentials.

[Linux Configuration Setup](https://github.com/mikaeltorni/linux_configuration_setup) applies desktop settings after the base packages are in place.

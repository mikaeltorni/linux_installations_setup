# Ubuntu package installer configuration

[Back to the Linux Installation Setup README](../README.md)

## Environment variables

`LIS_` is this repository's sanctioned environment-variable prefix: every
repo-owned configuration knob reads the environment under that prefix. The one
exception is the shared cross-repo installer-framework flag `INSTALLER_NO_REBOOT`
(see below), which keeps its name because it is shared across the installer
family.

The following environment variables are supported (each is read with a default,
so all are optional; the table also lists where each is read):

| Variable | Purpose | Default | Read / written in |
| --- | --- | --- | --- |
| `LIS_ETCHER_VERSION` | Balena Etcher release to install, or `latest` | `latest` | `install.sh`, `app_installer.sh` |
| `LIS_BLUETOOTH_KERNEL_VERSION` | Kernel selected by the opt-in Bluetooth fix | `6.17.0-40-generic` (author system) | `install.sh`, `bluetooth.sh` (also written to the GRUB `next_entry`) |
| `LIS_NVIDIA_DRIVER_PACKAGE` | Override automatic NVIDIA driver selection | Auto-detected | `hardware.sh` |
| `LIS_NVIDIA_APT_CONFIG_DIR` | Override NVIDIA update-policy destination for isolated testing | `/etc/apt/apt.conf.d` | `hardware.sh` (writes `52nvidia-session-safety`) |
| `LIS_ALBERT_OBS_SERIES` | Override the Albert OBS Ubuntu series | Auto-detected | `albert_installer.sh` |
| `LIS_ALBERT_APT_DIR` | Albert APT source and key directory root | `/etc/apt` | `albert_installer.sh` (writes source/key files) |
| `LIS_APP_APT_DIR` | APT config root for the Chrome/gh installers (test isolation) | `/etc/apt` | `app_installer.sh` (writes keyring/source list) |
| `LIS_INSTALLER_REQUIRE_GITHUB_LOGIN` | Force GitHub login even without a TTY | `0` | `system_services.sh` |
| `INSTALLER_NO_REBOOT` | Shared installer-framework flag: skip the final reboot when set to `1` (cross-repo exception to the `LIS_` prefix) | `0` | `install.sh` |
| `LIS_SMARTGIT_VERSION` | SmartGit release directory name | `26.1.059` | `app_installer.sh`, `lifecycle.sh` |
| `LIS_SMARTGIT_ARCHIVE_URL` | SmartGit Linux archive URL | Official pinned archive | `app_installer.sh` |
| `LIS_SMARTGIT_ARCHIVE_SHA256` | Expected SHA-256 for the archive | [Official pinned checksum](https://www.smartgit.dev/download/) | `app_installer.sh` |
| `LIS_SMARTGIT_INSTALL_ROOT` | Root directory for the versioned archive and stable symlink | `/opt` | `app_installer.sh` |
| `LIS_SMARTGIT_DESKTOP_FILE` | SmartGit .desktop file path | `/usr/share/applications/smartgit.desktop` | `app_installer.sh`, `lifecycle.sh` |
| `LIS_SMARTGIT_LAUNCHER` | SmartGit launcher symlink path | `/usr/local/bin/smartgit` | `app_installer.sh`, `lifecycle.sh` |
| `LIS_INSTALLER_LOG_LEVEL` | Minimum log level: `debug`, `info`, `warn`, or `error` | `info` | `logging.sh` |
| `LIS_INSTALLER_PRODUCTION` | Emit JSON log records when set to `1` | `0` | `logging.sh` |
| `LIS_FEATURES` | Legacy comma-separated component-id filter, forwarded to `--select` when no explicit selection is given | empty | `install.sh` |
| `LIS_SYSCTL_D` | Directory for the inotify sysctl drop-in (test isolation) | `/etc/sysctl.d` | `inotify_limits.sh` (writes `99-inotify-desktop.conf`) |
| `LIS_INOTIFY_MAX_USER_INSTANCES` | `fs.inotify.max_user_instances` written to `99-inotify-desktop.conf` | `1024` | `inotify_limits.sh` |
| `LIS_INOTIFY_MAX_USER_WATCHES` | `fs.inotify.max_user_watches` written to the drop-in | `524288` | `inotify_limits.sh` |
| `LIS_INOTIFY_MAX_QUEUED_EVENTS` | `fs.inotify.max_queued_events` written to the drop-in | `65536` | `inotify_limits.sh` |
| `LIS_BLUETOOTH_GRUB_CONFIG` | GRUB defaults file backed up and edited by the Bluetooth fix | `/etc/default/grub` | `bluetooth.sh` |
| `LIS_BLUETOOTH_GRUB_CFG` | GRUB menu file read to resolve the kernel menu ID | `/boot/grub/grub.cfg` | `bluetooth.sh` |
| `LIS_BLUETOOTH_GRUB_ENV` | GRUB environment file written with the one-time `next_entry` | `/boot/grub/grubenv` | `bluetooth.sh` |
| `LIS_BLUETOOTH_GRUB_BACKUP_DIR` | Where the timestamped GRUB backup is stored | directory of `LIS_BLUETOOTH_GRUB_CONFIG` | `bluetooth.sh` |
| `LIS_NODEJS_MAJOR` | NodeSource major version to install | `22` | `nodejs_installer.sh` (writes the APT source) |
| `LIS_NODESOURCE_APT_DIR` | APT root for the NodeSource keyring and list (test isolation) | `/etc/apt` | `nodejs_installer.sh` (writes keyring/source list) |
| `NODESOURCE_GPG_FINGERPRINT` | Expected fingerprint of the NodeSource signing key (deliberately a pinned constant, not an env override) | `6F71F525282841EEDAF851B42F59B5F99B1BE0B4` | `nodejs_installer.sh` |

Before applying or writing these values, `install.sh` checks whether each
variable already exists in the system (current environment, `~/.bashrc`,
`~/.profile`, `~/.zshrc`, `/etc/environment`, `systemctl --user show-environment`,
and `~/.config/environment.d/*.conf`) and prints a
`Notice: <VAR> already exists in <where> (current value: …) - the installer will
overwrite/keep it` line via the framework's `isc_env_var_notice` helper (with a
local fallback until the vendored `.installer-support` package is regenerated).

Named selections live in `installation_configs/` and are loaded with
`--config NAME`: `default` selects every default-on component,
`empty` selects none. Each entry records per-component `on`, `favorite`,
`startup`, `sticky`, `uninstall`, `workspace`, and `config_value` flags.

# Ubuntu package installer configuration

[Back to the Linux Installation Setup README](../README.md)

## Environment variables

All variables are optional. Set them after `sudo` for a single run:

```bash
sudo LIS_ETCHER_VERSION=latest INSTALLER_NO_REBOOT=1 bash install.sh --select etcher
```

The last column names the script that reads the value, or the file it ends up in.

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

The NodeSource signing key fingerprint is fixed in `lib/nodejs_installer.sh` and cannot be changed with a variable.

### Shared installer settings

These come from the included installer framework. Most people never need them.

| Variable | Purpose | Default |
| --- | --- | --- |
| `ISC_LOG_LEVEL` | Detail level of the component log | `debug` |
| `ISC_LOG_DIR` | Folder for the component log | `.log/` in the checkout |
| `ISC_LOG_NAME` | File name of the component log | `installer_components.log` |
| `ISC_RECEIPT_DIR` | Folder recording which components were installed | `/var/lib/mt-stack/receipts` when run as root, otherwise under `~/.local/state/isc/receipts/` |
| `XDG_STATE_HOME` | Base folder for those records when `ISC_RECEIPT_DIR` is unset | `~/.local/state` |
| `SAFE_SYSTEM_ACTION_BEEP_FILE` | Sound file played during the restart countdown | A sound from a neighbouring project if present, otherwise the terminal bell |

### Notices about existing variables

Before installing, the installer checks whether each variable is already set in
your environment, `~/.bashrc`, `~/.profile`, `~/.zshrc`, `/etc/environment`,
the `systemctl --user` environment or `~/.config/environment.d/*.conf`. If so, it
prints a `Notice: <VAR> already exists in <where>` line. This is information
only; check the value shown if you did not expect it.

## Saved selections

A saved selection is a JSON file in `installation_configs/`. Use its full file
name, including `.json`:

```bash
sudo bash install.sh --config default.json
```

In a terminal this opens the menu with that selection loaded. Without a terminal
it installs the selection directly. If the file name is not found, the installer
logs a warning and uses the normal defaults, so check the spelling.

| File | Selection |
| --- | --- |
| `default.json` | Every component that is on by default |
| `empty.json` | Nothing extra; components already installed stay selected |

To make your own, change the selection in the menu and choose a new file name
when asked to save. To check a file first, run
`bash install.sh --config NAME.json --export-selection`.

Each component in the file has these settings:

| Setting | Meaning |
| --- | --- |
| `on` | `1` selects the component |
| `uninstall` | `1` removes it |
| `favorite`, `startup`, `sticky`, `workspace` | Desktop choices used by the MT Stack menu: dock favourite, start at login, show on all workspaces, workspace number |
| `config_value` | Extra value for components that have a settings screen |

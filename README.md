# Linux Installation Setup — Ubuntu GNOME package installer

This repository is part of [Mt_stack](https://github.com/mikaeltorni/mt_stack), a collection of independent Linux setup projects.

Linux Installation Setup is an Ubuntu GNOME package installer for workstation users who want selectable base utilities, desktop apps, and hardware support.

Pick the software you want from one terminal menu, or name it on the command line. The installer adds the needed package sources and installs everything in one run. It suits people setting up a new Ubuntu desktop or repeating the same setup on several machines.

[![Last commit](https://img.shields.io/github/last-commit/mikaeltorni/linux_installations_setup)](https://github.com/mikaeltorni/linux_installations_setup/commits/master)
[![Commit activity](https://img.shields.io/github/commit-activity/m/mikaeltorni/linux_installations_setup)](https://github.com/mikaeltorni/linux_installations_setup/graphs/commit-activity)
[![Issues](https://img.shields.io/github/issues/mikaeltorni/linux_installations_setup)](https://github.com/mikaeltorni/linux_installations_setup/issues)

[Quick start](#quick-start) · [Packages](#what-the-ubuntu-package-installer-can-install) · [Requirements](#requirements) · [Usage](#use-the-ubuntu-package-installer) · [Configuration](#environment-variables) · [FAQ](#ubuntu-gnome-package-installer-faq) · [MIT License](LICENSE.md)

> **Before you run it:** a successful install restarts the computer after a 10-second countdown. Save your work, press Ctrl+C during the countdown to stop it, or set `INSTALLER_NO_REBOOT=1`.

## What the Ubuntu package installer can install

- **Command-line tools:** Git, curl, GnuPG, jq, 7-Zip, tmux, Node.js 22 and GitHub CLI.
- **Development and system packages:** build tools, Python libraries, GNOME tools, X11 utilities and audio packages.
- **Desktop applications:** Kitty, VLC, OBS Studio, EasyEffects, Remmina, Baobab, GParted, Chrome, balenaEtcher, GitKraken, Spotify, Discord, Albert and virt-manager with KVM.
- **NVIDIA drivers**, only when an NVIDIA GPU is found. Unattended driver updates are held back so they do not break a running desktop session.
- **Opt-in items:** Linux firmware with Bluetooth packages and a kernel workaround for one MediaTek MT7922 system.

Everything except the opt-in items is selected by default. The [component reference](docs/components.md) lists every ID and package. This project installs software; it does not change GNOME settings or keyboard shortcuts.

## Requirements

- **Tested on:** Ubuntu 24.04.5 LTS (x86_64) with GNOME Shell 46 on X11, with two full installs on a virtual machine.
- **Declared support:** Ubuntu 20.04, 22.04 or 24.04 with GNOME.
- `sudo` access and an internet connection.
- A terminal opened inside the graphical session of the user you are installing for.
- Python 3, which the menu uses.
- Rust's `cargo`, used to build the installer program. If it is missing, the first
  component that needs it installs Ubuntu's `cargo` package.
- A GitHub account only if you want the GitHub CLI login step.

## Quick start

See what is available, then install one component without restarting:

```bash
git clone https://github.com/mikaeltorni/linux_installations_setup.git
cd linux_installations_setup
bash install.sh --list-components
sudo INSTALLER_NO_REBOOT=1 bash install.sh --select git
git --version
```

You can also install through [MT Stack](https://github.com/mikaeltorni/mt_stack), which uses this repository to supply packages such as tmux and Kitty when another tool needs them.

## Use the Ubuntu package installer

| Task | Command |
| --- | --- |
| Choose from a menu | `sudo bash install.sh` |
| Install the defaults | `sudo bash install.sh --default` |
| Install every component | `sudo bash install.sh --all` |
| Install named components | `sudo bash install.sh --select git,vlc,chrome` |
| Check what is installed | `bash install.sh --detect` |
| Apply components again | `sudo bash install.sh --reconfigure vlc` |
| Uninstall components | `sudo bash install.sh --uninstall vlc` |
| Preview the selection as JSON | `bash install.sh --export-selection` |
| Show all options | `bash install.sh --help` |

| Open the menu with a saved selection | `sudo bash install.sh --config default.json` |

In the menu, use the arrow keys to move, Space to toggle, Enter to apply and `q` to cancel.

Listing and previewing do not need `sudo`. Installing does, and stops with a message if you leave it out.

`--all` also selects the opt-in hardware items. The `bluetooth_kernel_fix` item edits the GRUB boot configuration and picks a specific kernel for the next boot, so do not use `--all` unless you want that.

### After installing

A successful install restarts the computer after a 10-second countdown unless you set `INSTALLER_NO_REBOOT=1`. If you skip it, restart yourself after installing NVIDIA drivers or the Bluetooth kernel workaround. Removing components does not restart the computer.

### Update

Run `git pull`, then run the installer again with the components you want. Installs are designed to be repeatable.

### Uninstall

`--uninstall` removes Chrome, balenaEtcher, VLC, OBS Studio, EasyEffects, GitHub CLI, Albert, the snap apps and the inotify settings. For the other components it only clears the installer's own record and leaves the packages in place; remove those with `sudo apt remove PACKAGE`, using the names in the [package list](docs/components.md#package-contents-per-component). Restart afterwards to return the file-watch limits to their system defaults.

The [component reference](docs/components.md#installer-lifecycle) covers the remaining options, such as saved selections and the lists used by other installers.

## Environment variables

All variables are optional and apply to one run. Put them after `sudo`, because `sudo` normally drops variables set before it:

```bash
sudo LIS_NODEJS_MAJOR=22 INSTALLER_NO_REBOOT=1 bash install.sh --select nodejs
```

The `nodejs` component reuses the requested Node.js major version only when `npm --version` also succeeds and prints a version number. If npm is missing or broken, selecting `nodejs` reinstalls the NodeSource package and checks both commands again.

These are the ones you are most likely to change:

| Variable | Default | What it does |
| --- | --- | --- |
| `INSTALLER_NO_REBOOT` | `0` | `1` skips the restart after a successful install |
| `LIS_NODEJS_MAJOR` | `22` | Node.js major version |
| `LIS_ETCHER_VERSION` | `latest` | balenaEtcher release |
| `LIS_NVIDIA_DRIVER_PACKAGE` | detected | Install this NVIDIA driver package instead |
| `LIS_ALBERT_OBS_SERIES` | detected | Ubuntu series used for the Albert package source |
| `LIS_INSTALLER_REQUIRE_GITHUB_LOGIN` | `0` | `1` asks for GitHub login even without a terminal |
| `LIS_INOTIFY_MAX_USER_INSTANCES` | `1024` | Limit on file-watch instances per user |
| `LIS_INOTIFY_MAX_USER_WATCHES` | `524288` | Limit on watched files per user |
| `LIS_INOTIFY_MAX_QUEUED_EVENTS` | `65536` | Limit on file-watch events waiting to be read |
| `LIS_BLUETOOTH_KERNEL_VERSION` | `6.17.0-40-generic` | Kernel chosen by the opt-in Bluetooth workaround |
| `LIS_INSTALLER_LOG_LEVEL` | `info` | `debug`, `info`, `warn` or `error` |

The [configuration reference](docs/configuration.md) lists every variable and explains saved selections.

## Ubuntu GNOME package installer FAQ

### Why does it say "No user session bus"?

You are not in the graphical session of the user you are installing for, for example because you connected over SSH. Log in to the desktop, open a terminal there and run the command again.

### How do I list the available Ubuntu packages and tools?

Run `bash install.sh --list-components`. It prints each component ID, its label and whether it is on by default. It does not need `sudo`.

### Can I install only the Git tooling?

Yes. Run `sudo INSTALLER_NO_REBOOT=1 bash install.sh --select git`, then check it with `git --version`.

### Why does package installation need sudo?

APT packages change the whole system. Run the command from the target user's own graphical session, because some steps also configure that user's applications.

### How can I confirm what the installer selected?

Run `bash install.sh --export-selection` to see the selection as JSON. Run `bash install.sh --detect` to see what is installed now.

### Where are package installer logs saved?

Each run writes a timestamped file to `.log/` inside the checkout. Open the newest one if a package fails.

### Why does nvidia-smi report a driver/library version mismatch?

The driver files were updated while the old driver was still running. Save your work and restart. The [NVIDIA driver guide](docs/nvidia.md) explains how to check versions and how driver updates are handled.

### Why was the GitHub login skipped?

The login needs a terminal and the GitHub CLI. Install both with `sudo bash install.sh --select gh_cli,github_login` from a terminal, or run `gh auth login` yourself later.

## Related Linux setup projects

This installer needs none of these projects. MT Stack uses it to install tmux and Kitty for tools that need them, such as [Linux Task Workspaces](https://github.com/mikaeltorni/linux_task_workspaces) (tmux) and [Linux Kitty Terminal Description](https://github.com/mikaeltorni/linux_kitty_terminal_description) (Kitty).

- [MT Stack](https://github.com/mikaeltorni/mt_stack) installs this and the related projects from one menu. Optional.
- [Linux Configuration Setup](https://github.com/mikaeltorni/linux_configuration_setup) applies GNOME desktop settings after packages are installed.
- [Linux Programming Setup](https://github.com/mikaeltorni/linux_programming_setup) installs the Cursor editor and its extensions.
- [Linux Installation Scripts Functions](https://github.com/mikaeltorni/linux_installation_scripts_functions) is the shared installer framework. A copy is already included here, so you do not need to download it.

To change this project, see [development and tests](docs/development.md).

## License

Released under the [MIT License](LICENSE.md). The software comes without warranty; read the [disclaimer](DISCLAIMER.md) before relying on it.

# Ubuntu package installer components and commands

[Back to the Linux Installation Setup README](../README.md)

This page lists every component, what it installs, and how the installer behaves.

## Component selection

This repository's `install.sh` participates in the shared installer
component menu (see the `installation_scripts`
master installer). Run standalone, it offers an interactive submenu on a
terminal; the master installer drives it non-interactively.

```bash
bash install.sh                 # interactive component selection (TTY), else defaults
bash install.sh --config NAME.json   # load installation_configs/NAME.json
bash install.sh --default       # install all default-on components, no prompts
bash install.sh --all           # install every component, no prompts
bash install.sh --select a,b    # install exactly these component ids
bash install.sh --auth          # allow authenticated Git clone/pull in components
bash install.sh --list-components  # print component ids, labels, defaults, and sections
bash install.sh --list-configurable-components
                                # list components with nested detail screens
bash install.sh --list-select-configure-components
                                # list components that configure on selection
bash install.sh --list-component-config-values
                                # list editable component values
bash install.sh --configure-component ID
                                # open one component's nested detail screen
bash install.sh --export-selection  # export resolved selection as JSON
bash install.sh --help          # show all installer options
bash install.sh --list-favorite-components
                                # print app components that can be dock favourites
bash install.sh --list-startup-components
                                # print app startup metadata and defaults
```

SmartGit is off for `--default` installs and remains available through
`--select smartgit`. Changing this default does not uninstall an existing copy.

Install the Snap apps through `--select snap_gitkraken,snap_spotify,snap_discord`.
The installer attempts all selected apps and returns a nonzero status if any
Snap installation fails.

In the interactive menu, **space** toggles a component, `a`/`n` select all
or none, and **Enter** installs the selection. GParted is enabled by default.
To select only it in a future installer run, use
`sudo bash install.sh --select gparted`. Components:

When run through the master installer, app components that can become GNOME dock
favourites expose their `.desktop` ids through `--list-favorite-components`. The
master menu lets you toggle those with **f** and forwards the selected list to
`linux_configuration_setup`.
Baobab is selected as a dock favorite by default.
Spotify and Discord remain installed and startup-enabled by default, but are
not selected as dock favorites; choose **f** in the master menu to pin either.

VLC, OBS, and EasyEffects now have separate components and expose individual
startup launcher candidates through
`--list-startup-components`. In the master menu, **s** toggles launch at desktop
login; rows selected for favourite and startup display `FS`. Existing default
startup behavior is preserved for Spotify, GitKraken, SmartGit, EasyEffects, and Albert.

The same listing's fourth column carries each application's default display
monitor for the master menu's **m** action (0 = unpinned). Spotify and Discord
default to monitor 1; the master installer forwards the chosen numbers to
`linux_workspaces_setup`, which writes the per-application placement rules.
Both listings derive from one metadata table, `LIS_DESKTOP_APPS` in
`installer/components.sh`, whose rows use the format
`id|desktop candidates|startup default|favorite default|monitor default`
(`&` separates alternative `.desktop` filenames for the same app).

The core command-line tools are also independent components (`git`, `curl`,
`gpg`, `jq`, and `p7zip`). Compatibility union arrays remain available to the
legacy aggregate installation helper, but the menu no longer couples their
selection.

Every feature is its own independently selectable component. Most components
are default-on so a clean install reproduces the full setup; essential hardware
support and the author-system Bluetooth kernel fix are intentionally opt-in.
Ubuntu Desktop commonly already ships the firmware and Bluetooth stack.
The submenu groups rows into **Core CLI utilities**, **System dependencies**,
**Desktop applications**, and **Drivers & hardware**. Every row in Desktop
applications supports the master menu's `[S]` startup action.

| Component id | Description | Default |
|---|---|---|
| `git` | Git version-control CLI | on |
| `curl` | curl data-transfer CLI | on |
| `gpg` | GnuPG encryption/signing CLI | on |
| `jq` | jq JSON-processing CLI | on |
| `p7zip` | 7-Zip archive CLI | on |
| `gnome_tooling` | GNOME Shell extension & tweak tooling | on |
| `build_tools` | Build toolchain & development headers | on |
| `nodejs` | Node.js 22 runtime with npm (NodeSource) | on |
| `terminal` | Kitty terminal emulator | on |
| `python_runtime` | Python runtime & configuration libraries (includes Secret Service support) | on |
| `desktop_utils` | X11 & desktop utilities (xdotool, screenshot) | on |
| `inotify_limits` | Raise inotify instances/watches (desktop agents/tmux) | on |
| `audio_speech` | Audio stack & speech synthesis | on |
| `vlc` | VLC media player | on |
| `obs` | OBS Studio | on |
| `easyeffects` | EasyEffects audio effects | on |
| `remote_desktop` | Remmina remote desktop client | on |
| `baobab` | Baobab disk usage analyzer | on |
| `gparted` | GParted partition editor | on |
| `tmux` | tmux terminal multiplexer | on |
| `virtualization` | KVM/libvirt virtualization stack | on |
| `chrome` | Google Chrome | on |
| `etcher` | balenaEtcher | on |
| `smartgit` | SmartGit (official Linux archive) | off (opt-in) |
| `snap_gitkraken` | GitKraken (snap) | on |
| `snap_spotify` | Spotify (snap) | on |
| `snap_discord` | Discord (snap) | on |
| `gh_cli` | GitHub CLI | on |
| `github_login` | GitHub login (gh auth) | on |
| `albert` | Albert launcher | on |
| `essential_drivers` | Essential hardware drivers (Linux firmware + Bluetooth) | off |
| `bluetooth_kernel_fix` | Bluetooth MT7922 kernel fix (author's system; selects 6.17.0-40) | off |
| `nvidia` | NVIDIA drivers (if a GPU is detected) | on |

### Package contents per component

Each APT component installs exactly one package group (declared as an
`APT_*` array in `install.sh`); app components use vendor archives or Snap
instead. Knowing the exact packages helps you audit what a component changes:

| Component id | Installs |
| --- | --- |
| `git` | `git` |
| `curl` | `curl` |
| `gpg` | `gpg` |
| `jq` | `jq` |
| `p7zip` | `p7zip-full` |
| `nodejs` | Node.js major 22 via the NodeSource repository (`nodejs`) |
| `tmux` | `tmux` |
| `gh_cli` | GitHub CLI from the official APT repository (`gh`) |
| `gnome_tooling` | `gnome-shell-extension-manager`, `chrome-gnome-shell`, `gnome-tweaks`, `gnome-shell-extension-prefs`, `dconf-cli`, `dconf-service` |
| `build_tools` | `make`, `cmake`, `gettext`, `build-essential`, `pkg-config`, `libssl-dev`, `libx11-dev`, `libxi-dev`, `libev-dev` |
| `python_runtime` | `python3`, `python3-evdev`, `python3-pil`, `python3-gi`, `gnome-keyring`, `gir1.2-secret-1`, `dbus-daemon` |
| `desktop_utils` | `xbindkeys`, `gnome-screenshot`, `x11-xserver-utils`, `x11-apps`, `xdotool`, `desktop-file-utils` |
| `inotify_limits` | sysctl drop-in `/etc/sysctl.d/99-inotify-desktop.conf` (no packages) |
| `audio_speech` | `pulseaudio-utils`, `pipewire-audio`, `speech-dispatcher`, `espeak-ng`, `sound-theme-freedesktop` |
| `terminal` | `kitty` |
| `vlc` | `vlc` |
| `obs` | `obs-studio` |
| `easyeffects` | `easyeffects` |
| `remote_desktop` | `remmina`, `remmina-plugin-rdp`, `remmina-plugin-secret` |
| `baobab` | `baobab` |
| `gparted` | `gparted` |
| `virtualization` | `virtinst`, `virt-manager`, `libvirt-daemon-system`, `libvirt-clients`, `bridge-utils` |
| `chrome` | Google Chrome `.deb` from the official Google repository |
| `etcher` | balenaEtcher release (`LIS_ETCHER_VERSION`, default `latest`) |
| `smartgit` | SmartGit pinned archive (`LIS_SMARTGIT_VERSION`) under `/opt` |
| `snap_gitkraken` | `snap install gitkraken --classic` |
| `snap_spotify` | `snap install spotify` |
| `snap_discord` | `snap install discord` |
| `albert` | Albert from the OBS repository for the detected Ubuntu series |
| `essential_drivers` | `linux-firmware`, `bluez` |
| `bluetooth_kernel_fix` | GRUB configuration only (no packages; requires `essential_drivers`) |
| `nvidia` | Auto-detected `nvidia-driver-*` plus the `/etc/apt/apt.conf.d/52nvidia-session-safety` policy (see [NVIDIA driver updates](nvidia.md)) |
| `github_login` | No packages; runs `gh auth login` interactively when a TTY is present |

This repository installs the dconf tooling (`dconf-cli`, `dconf-service`) but
sets **no gsettings keys** and owns **no keyboard shortcuts** itself —
desktop settings and hotkeys belong to the configuration repositories.


## Detect, reconfigure, and uninstall

This installer tracks what it has installed and can re-apply or remove it, so you
can refresh configuration after a repo update or cleanly back a feature out.

```bash
bash install.sh --detect            # show each component as installed|absent
bash install.sh --reconfigure a,b   # re-apply (idempotent) these component ids
bash install.sh --uninstall a,b     # uninstall these component ids
```

In the interactive menu (run `sudo bash install.sh` on a terminal, or via the master
installer), already-installed components show a green `✓`. Select one with
**space** to **reconfigure** it (`~`), press **`u`** to mark it for **uninstall**
(`✗`), or press **`r`** to reconfigure every installed component at once. Detection
uses a live check where deterministic and otherwise an install receipt under
`/var/lib/mt-stack/receipts/` (or `~/.local/state/isc/receipts/` when run without
`sudo`); a component without a reversal
step simply clears that receipt on uninstall.


## Installer lifecycle

Run these commands from this checkout. The component IDs printed by discovery
are the same IDs used by the terminal menu and programmatic actions.

| Command | Behavior |
| --- | --- |
| `bash install.sh` | Open component selection on a terminal; use the default/config selection otherwise. |
| `bash install.sh --help` | Show accepted options (`-h` is equivalent). |
| `bash install.sh --list-components` | Print component IDs, labels and defaults. |
| `bash install.sh --default` | Apply default-on components. |
| `bash install.sh --all` | Apply every component. |
| `bash install.sh --select ID,...` | Apply exactly the named components. |
| `bash install.sh --reconfigure ID,...` | Reapply those components through the same install operations. |
| `bash install.sh --uninstall ID,...` | Run the selected removal operations. |
| `bash install.sh --detect` | Print `ID<TAB>installed` or `ID<TAB>absent`. |
| `bash install.sh --export-selection` | Print selection JSON without applying it. |

The shared interface also accepts `--config NAME.json` (an installation JSON name
or path) and `--auth` (explicit permission for authenticated component actions).
`--config=NAME`, `--select=ID,...`, `--reconfigure=ID,...`,
`--uninstall=ID,...` and `--configure-component=ID` are equivalent forms.
Advanced discovery is available through `--list-configurable-components`,
`--list-select-configure-components` and `--list-component-config-values`;
`--configure-component ID` opens an available nested screen. Atomic owners
return empty advanced listings and reject unavailable nested configuration.

Explicit `--select ""` selects no optional components; a defined mandatory core
or installation preflight still runs. `--uninstall ""` is a no-op. Unknown or
duplicate IDs, missing operands and conflicting modes reject before component
installation/removal. Help, discovery, detection and export perform no installation.
Cancelling the component menu performs no install/removal. Configuration screens
may save their own settings when explicitly accepted.

The shared terminal screen uses arrows to move, Space to toggle, Enter to
apply and `q`/Escape to cancel; installed components support `u` for removal.
A right-arrow detail action appears where the owner provides configuration.
Removal-only selections skip core installation.

The licensed `.installer-support/` package is generated by
`linux_installation_scripts_functions`; `manifest.json` records provenance and
SHA-256 hashes, and `LICENSE.md` retains the MIT grant. It is a shared library
subset, not an application checkout. The default bootstrap requires no private
download or sibling repository. Explicit `ISC_COMPONENT_LIB_DIR` /
`ISC_FUNCTIONS_DIR` overrides remain available for development and the old setup
chain. Regenerate support from its owner rather than editing copies. Bash and
Python 3 are needed for this library; project build/runtime requirements above
still apply.

Components without a reversible uninstall callback clear their installation
receipt only; they do not undo installed packages, downloaded models or settings.
Live detection can therefore continue to report an installed resource afterward.
This applies to: `git`, `curl`, `gpg`, `jq`, `p7zip`, `nodejs`, `tmux`, `github_login`, `gnome_tooling`, `build_tools`, `python_runtime`, `desktop_utils`, `audio_speech`, `terminal`, `remote_desktop`, `baobab`, `gparted`, `virtualization`, `essential_drivers`, `bluetooth_kernel_fix`, `nvidia`, `vlc`, `obs`, `easyeffects`, `chrome`, `etcher`, `smartgit`, `snap_gitkraken`, `snap_spotify`, `snap_discord`, `albert`.

Base-system installation requires root (`sudo bash install.sh`); discovery
and help do not. Successful installation retains the guarded reboot request;
`INSTALLER_NO_REBOOT=1` suppresses it. Menu cancellation and removal-only plans
do not request reboot. Selection takes place before output is piped to the log.

For example, inspect IDs first, then use the same ID with either interface:

```bash
bash install.sh --list-components
sudo bash install.sh --select git
bash install.sh --detect
sudo bash install.sh --uninstall git
```

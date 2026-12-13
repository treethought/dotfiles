# Fedora host

Fedora KDE Plasma on the Framework 13. Everything root-owned lives here rather than in
Home Manager: drivers, codecs, system services, the PipeWire engine, and the package baseline.
Hardware specifics (including the internal mic gain quirk) are in `hardware.md`.

## Installing a new Fedora host

A new machine is brought up in two layers: dnf does the host, then Nix does the user
environment. This section covers the first, because nothing in the repository installs it.

`README.md` has the Nix half (`bin/bootstrap-nix.sh`). Do the dnf half **first**: the Nix
bootstrap expects a working `git`, and the agent tools need `gcc` to build `lnx`.

### 1. Install Fedora KDE, with the Btrfs layout

Fedora KDE Plasma, with a single Btrfs pool holding `root` and `home`, plus a **separate
`/nix` subvolume** so the Nix store stays out of snapshots. The `/nix` subvolume is easiest
to create at install time with custom partitioning; on an installed system:

```sh
sudo btrfs subvolume create /nix
```

The installer creates `/nix` itself if the subvolume is absent, but then the store lands inside
`root` and every snapshot carries it.

A **generic desktop** uses the `workstation` target. The Framework 13's chassis workarounds live
in `nix/hardware/framework13.nix` and are the **only** difference between the two targets, so a
new desktop does not want them:

```sh
./bin/bootstrap-nix.sh --switch                      # workstation
./bin/bootstrap-nix.sh --switch --target laptop      # Framework 13 only
```

### 2. The host layer

`fedora/install-host.sh` does the whole dnf side: third-party repositories, then the
packages. Run it as root on the new machine.

```sh
sudo ./fedora/install-host.sh --dry-run    # print what it would do
sudo ./fedora/install-host.sh
```

What it adds, and why each thing is dnf's rather than Nix's:

| Group | Why |
| --- | --- |
| RPM Fusion | Codecs, `ffmpeg`, and the Intel media drivers live there, not in Fedora's own repos. |
| `ghostty` | Not packaged in Fedora; comes from the `scottames/ghostty` COPR. Nix supplies only its terminfo entry, because you SSH *from* Ghostty. |
| `tailscale` | From Tailscale's own repository, for the version reason in [Tailscale](#tailscale). |
| `zsh` | Installed here and then set as the invoking user's login shell by the final step. The install alone is not enough: Fedora KDE leaves the account on bash, and every session then skips `nix/zsh.nix`, so PATH, the session variables, and the aliases never load. The system zsh is used rather than the Nix one because a login shell in `/nix` cannot log the account in if the store is ever unmounted. |
| `git`, `curl`, `gcc`, `make` | Needed before Nix exists. `gcc` also compiles the cgo parts of the `go install` tools; a Nix gcc would carry a libc that does not match the system's. |
| `pipewire-jack-audio-connection-kit` | Lets JACK clients connect. PipeWire, its PulseAudio and ALSA layers, and WirePlumber already ship with Fedora KDE. |
| `tuned`, `tuned-ppd` | Power management. `tuned` is Fedora's adaptive tuning daemon; `tuned-ppd` is the compatibility layer that keeps `power-profiles-daemon` clients working, which is what the desktop's power UI talks to. |
| `snapper`, `btrfs-assistant` | Snapshots for `root` and `home`. |
| `niri`, `DankMaterialShell` | The session and its shell, both packaged in Fedora 45. Only their configuration lives in this repository (`niri/`, `dms/`). |
| `flatpak` | Fedora KDE ships it, but `nix/flatpak.nix` drives the `flatpak` binary on switch, so it has to exist. Installing it is a no-op when it already does. |

Anything you launch (Slack, Discord, Obsidian, Spotify, Signal) is **not** here. Those are Flatpak,
from `nix/flatpak.nix`, installed by the Nix layer in step 3.

### 3. Then the user layer

```sh
git clone git@github.com:treethought/dotfiles.git "$HOME/dotfiles"
cd "$HOME/dotfiles"
./bin/bootstrap-nix.sh --switch           # adds: ./bin/bootstrap-nix.sh --target laptop
./install.sh                              # plain config links
./bin/install-tools.sh                    # polytoken, and the go-built CLIs
```

Record the result, so the baseline keeps up with the new machine:

```sh
dnf repoquery --userinstalled > fedora/baseline.txt
```

Firmware and the machine-specific steps below are last. `fedora/baseline.txt` is a snapshot, not
an install script: it drifts as machines change, and it is regenerated rather than read.

## System prerequisites

These are the same items step 2 installs; the list stays because it is the reference for
*what* belongs to the host rather than to Nix.

- Fedora KDE on a single Btrfs pool: `root` and `home` subvolumes, plus a separate `/nix`
  subvolume so the Nix store does not land in snapshots.
- RPM Fusion, codecs, `ffmpeg`, and the Intel media drivers.
- zsh; Ghostty from the `scottames/ghostty` COPR; Tailscale from its own repository, not
  Fedora's, for the reason in [Tailscale](#tailscale).
- Snapper and Btrfs Assistant covering root and home.
- The audio stack. PipeWire, its PulseAudio and ALSA layers, and WirePlumber ship with Fedora
  KDE; only `pipewire-jack-audio-connection-kit`, which lets JACK clients connect, is added.
  `rtkit` comes in with the desktop and provides realtime scheduling for audio clients.
- `tuned` / `tuned-ppd` for power management.
- Linuxbrew prerequisites, if Homebrew is used at all: the `development-tools` group plus
  `procps-ng`, `curl`, and `file`. Most portable CLI tools stay in Nix.
- `gcc`, for the `go install` tools. Some of lnx's dependency tree uses cgo, which
  needs a C compiler on the host, and installing gcc from Nix instead would give it a
  libc that does not match the system's. `install-host.sh` and the devbox bootstrap both
  install it; on the laptop it was the one manual step.

## Tools with their own installer

`bin/install-tools.sh` installs the tools that sit outside Nix and dnf. By
default it only fills gaps, so a re-run is cheap; pass `--update` to reinstall
the Go-built tools at their latest release. The dev VM bootstrap runs it as part
of provisioning; on the laptop run it after a fresh install, and rerun it with
`--update` to pull new releases.

```sh
./bin/install-tools.sh
```

## Tailscale

Tailscale is root-owned: it needs `tailscaled`, a TUN device, and a package the system boots
before anyone logs in. It therefore comes from dnf rather than Nix, which is why `nix/packages.nix`
has no `tailscale` entry. Installing the CLI from Nix would put a `tailscale` on `PATH` that
cannot talk to a daemon, which looks like success and is not.

Use Tailscale's own repository, not Fedora's. Fedora does package it, but Fedora 45 ships
1.98.8 while the work tailnet refuses infrastructure connections below client version 1.98.10,
so a Fedora package joins the tailnet and then cannot reach the hosts that matter. The official
repository tracks current stable (1.106.x at the time of writing).

Install it with Tailscale's own script, which is the command their Fedora download page gives:

```sh
curl -fsSL https://tailscale.com/install.sh | sh
```

`fedora/install-host.sh` runs that, and skips it when the package is already present.
`proxmox/bootstrap-devbox.sh` runs it too, so hosts and guests install the same way.

The script is a short wrapper over the commands below. They are worth knowing because they are
what you fall back to when an install goes wrong:

```sh
sudo dnf install -y 'dnf-command(config-manager)'
sudo dnf config-manager addrepo --overwrite \
  --from-repofile=https://pkgs.tailscale.com/stable/fedora/tailscale.repo
sudo dnf install -y --disablerepo='fedora*' --repo=tailscale-stable tailscale
sudo systemctl daemon-reload
sudo systemctl enable --now tailscaled
```

The quotes around `dnf-command(config-manager)` are required: unquoted, the parentheses are a bash
syntax error, so a copy-paste of the bare form fails before dnf is reached.

The `.repo` file carries its own signing key, so no separate import step is needed. Details that
differ from the obvious spelling:

- Fedora 41 and newer ship dnf5, whose form is `addrepo --from-repofile=`; the older
  `config-manager --add-repo=` does not exist there. `config-manager` is itself a plugin
  (`dnf-command(config-manager)`), which a minimal Cloud Base image does not have, hence the
  first line.
- `--overwrite` makes a re-run safe when the repo file is already present.
- `--disablerepo='fedora*' --repo=tailscale-stable` forces the vendor build. Without it, a machine
  that already has the distro package *unupdates* instead: dnf sees the installed 1.98.8 as newer
  than some vendor builds and leaves it in place, or silently picks whichever has the higher
  version. This is the step that actually replaces a distro install.
- `daemon-reload` before `enable`: right after install or replace, the manager can still hold the
  previous unit set, and `enable --now` fails with `Unit tailscaled.service not found` even though
  the file is on disk.

Then make the account the daemon's operator, so switching tailnets does not need root:

```sh
sudo tailscale up --operator="$USER"
sudo tailscale set --operator="$USER"    # instead, on a host already joined
```

The workstation is the machine that switches between the personal and work tailnets, so it needs
this; a guest that only ever sits on one tailnet does not. The split is by access, not by
convenience: reads are open to any local user, writes are not.

| Call | Kind | Operates as non-root user? |
| --- | --- | --- |
| `tailscale status` | read | yes |
| `tailscale switch --list` (`tsl`) | read | yes |
| `tailscale switch <name>` (`tsme`/`tswork`) | write | only as operator |

Without the flag, `tsl` still lists the tailnets and `tsme`/`tswork` fail, and
`sudo tailscale switch <name>` is the fallback. Reads being open is also why the proxmox scripts
can grep `tailscale status` without `sudo`.

**The operator is stored per tailnet, so on a machine with two, set it twice.** `--operator` is a
`set` flag, and under Fast User Switching `tailscale set` applies only to the currently connected
tailnet. The setting lives in that profile's preferences, so joining a second tailnet starts from an
empty operator and the switch back is refused:

```
$ sudo tailscale set --operator=$USER     # while "me" is active
$ tswork                                  # succeeds: you are still operator of "me"
$ tsme                                    # Failed to switch to account: Access denied: profiles access denied
```

That message is `errProfileAccessDenied` from `ipn/ipnlocal/profiles.go`, returned when the calling
user owns none of the target profile. Reads stay open, so `tsl` and `tailscale status` keep working
and the daemon looks healthy; only writes fail. Repeat the command with the other tailnet active:

```sh
sudo tailscale set --operator=$USER       # once per tailnet
```

Prefer doing this when each tailnet is joined rather than after the fact. `sudo tailscale switch
<name>` always works because sudo confers write access, which is why the two failures look
inconsistent: `tsme` fails as your user while the sudo form succeeds.

`loginctl enable-linger` is not needed **for Tailscale**: `tailscaled` is a system service, so it runs
whether or not anyone is logged in. This is Tailscale-only reasoning. A user service is the opposite
case, because logind takes the whole user manager down at logout — Rex is one, and it does need
lingering on a machine that hosts a server. See "Manual steps that need root" below.

The tray indicator is a separate matter. DMS already provides a StatusNotifier host as its
`systemTray` widget, so an icon would appear there, but the official Tailscale client build does
not include the systray app: `tailscale systray` answers "not available in this client build".
Fedora's package is the one that ships a `tailscale-systray.service` user unit. To have an
indicator on the official package, build `cmd/systray` from the Tailscale source, or skip it —
`tsl` and `tailscale status` in a terminal cover the same information.

`fedora/install-host.sh` and `proxmox/bootstrap-devbox.sh` both run `tailscale.com/install.sh`, so
hosts and guests agree on a version. Record the result with
`dnf repoquery --userinstalled > fedora/baseline.txt` once the install is done.

## Updates

System packages belong to dnf, so they are not part of a Home Manager switch. The kernel and drivers
only change here, and a reboot picks them up:

```sh
sudo dnf upgrade --refresh        # packages, kernel, drivers
sudo dnf autoremove               # after a kernel or two
fwupdmgr refresh --force && fwupdmgr update
```

Nix packages are separate: `nix flake update` then a switch, which is what `README.md` covers.
Flatpak applications update weekly by themselves (`nix/flatpak.nix`). A guest is updated from the
workstation with `proxmox/update-devbox.sh`, and the Fedora packages inside it with `dnf` over ssh.

## Manual steps that need root

- `/etc/bluetooth/main.conf`: `DeviceID = bluetooth:004C:0000:0000` under `[General]`. Then
  restart `bluetooth` and the PipeWire stack, and remove and re-pair the AirPods:

  ```sh
  systemctl restart bluetooth
  systemctl --user restart pipewire pipewire-pulse wireplumber
  ```

- GPU setup for Nix-built GUI apps: run the `non-nixos-gpu-setup` command Home Manager prints
  when a switch warns that the user is "not yet set up to use the GPU".

- Lingering for the Rex server, on a machine that hosts one. `rex.service` is a user unit, and
  logind tears the user manager down at logout, which ends every session and makes the server
  unreachable. `nix/rex.nix` warns about this on switch but cannot fix it, because it needs root.
  It applies to every user unit, not only Rex, so check `systemctl --user --failed` after a reboot:

  ```sh
  sudo loginctl enable-linger "$USER"
  loginctl show-user "$USER" --property=Linger   # expect Linger=yes
  ```

- The internal mic preamp boost, if the reset unit from `nix/audio.nix` is ever removed:

  ```sh
  amixer -c PCH cset numid=9 0
  ```

## Audio ownership

The engine is dnf's business and the configuration is Nix's. `nix/audio.nix` owns
`~/.config/pipewire/pipewire.conf.d/` (sample rate, allowed rates, quantum) and the
internal-mic reset unit. Low-latency work relies on `rtkit`, which Fedora enables by default,
plus `pipewire-jack` so JACK clients can connect.

Hosts and plugins install with dnf rather than Nix so a plugin host and its plugins share one
glibc: Carla, Bitwig, SuperCollider, and the plugin set. Nix may still own their config files,
for example SuperCollider's `startup.scd`.

## Desktop shell

The session is niri with DMS, both from the distro; only the configuration lives in this repo.
Appearance is split between `niri/config.kdl` (hand-written), `niri/local-overrides.kdl` (wins
over DMS output), and `dms/niri/*.kdl` (generated from the DMS settings UI and tracked). DMS
draws the wallpaper, so `swaybg` is only a fallback for when the shell is not running.

Screen colour temperature is `gammastep` from Nix, run by a user service. f.lux is not usable
here: it only ships `xflux`, which drives X11/XRandR and does nothing under Wayland. niri
exposes `zwlr-gamma-control`, which gammastep uses, and the location is auto-detected so the
temperature follows local sunset.

## Sleep and suspend

`fedora/sleep-deep.sh` switches the kernel from `s2idle` to `deep` (suspend-to-RAM / S3) and
records the choice on the kernel cmdline. Only the kernel knows about this: DMS, KDE and niri
have no setting for the sleep state, and DMS's Suspend entry simply calls logind.

Why we use it: a long `s2idle` session leaves this machine's embedded controller latched at
400 MHz on every core, and reboots do not clear it, only an EC power cycle does
(`framework-tool --reboot-ec reboot`). `s2idle` keeps the SoC powered in S0, so a suspended
laptop keeps making heat with the fan off, which is the suspected trigger. S3 powers the SoC
down and leaves only RAM refreshing. The full investigation, including the EC flash dumps, is
in the vault note "Framework laptop stuck at 400 MHz".

```sh
sudo ./fedora/sleep-deep.sh
cat /sys/power/mem_sleep   # expect [deep] s2idle
```

Hibernate stays unavailable: `/sys/power/disk` is `[disabled]` and the only swap is 8 GB of
zram, so DMS hides its Hibernate entry and the "Suspend then hibernate" option. Adding a disk
swapfile large enough for 62 GB of RAM is what that would take.

## Baseline

`fedora/baseline.txt` records the installed package baseline from
`dnf repoquery --userinstalled`. Refresh it when the baseline intentionally changes, and note
significant changes to this file first.

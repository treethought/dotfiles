# Dotfiles

Personal cross-platform shell, editor, terminal, and development configuration. Shared settings live alongside specific per-platform modules and package sources.

## Start here

- `AGENTS.md`: repository conventions, configuration ownership, workflows, and machine context.
- `docs/`: host setup for the Linux machines, Proxmox guest provisioning, and hardware notes, including the PipeWire configuration used for audio work.
- `flake.nix`: Home Manager targets.
- `nix/`: Nix packages and platform modules.
- `install.sh`: links plain configuration files into their runtime locations.
- `Brewfile`: GUI application reference for the Mac target.

## Setup

Three layers: **Btrfs subvolumes, then dnf, then Nix.** Each has its own script,
and running them yourself in this order keeps every step visible. On a brand-new
Fedora machine:

### 1. The `/nix` subvolume, before anything else

The Nix store must not land in the `root` subvolume, or every snapshot carries a
copy of it. Create the subvolume first:

```sh
sudo btrfs subvolume create /nix
```

`bin/bootstrap-nix.sh` refuses to run when `/` is Btrfs and `/nix` is not a
subvolume, rather than letting the store fill a snapshot, so skipping this stops
the script instead of quietly doing the wrong thing. It is much easier to get
right at install time with custom partitioning. `docs/fedora.md` has the detail.

### 2. The host layer

```sh
git clone git@github.com:treethought/dotfiles.git "$HOME/dotfiles"
cd "$HOME/dotfiles"
sudo ./fedora/install-host.sh          # repositories and host packages
```

That script adds RPM Fusion, Ghostty, Tailscale, the audio and session packages,
and the build tools. It comes first because the Nix bootstrap needs `git` and the
agent tools need `gcc`. `docs/fedora.md` ("Installing a new Fedora host")
explains each group. On a Mac there is no such layer; `Brewfile` is the reference.

### 3. The Nix layer

```sh
./bin/bootstrap-nix.sh --switch
```

That installs Nix and a `home-manager` from this flake's own locked inputs, then
applies the target and links the configuration files. `--switch` picks
`workstation` on Linux and `mac` on macOS. The Framework laptop is the one
exception, because it imports chassis-specific workarounds:

```sh
./bin/bootstrap-nix.sh --switch --target laptop
```

Then check the shell before anything else. `fedora/install-host.sh` installs zsh and makes it the
login shell, but a session that started before that change — or a machine where the host script
never ran — is still on bash, and bash does not read `nix/zsh.nix`. The symptom is `go` being
"missing" right after a switch installed it:

```sh
awk -F: -v u="$USER" '$1 == u { print $7 }' /etc/passwd   # want /usr/bin/zsh
chsh -s /usr/bin/zsh                                      # only if it is not
```

Then recreate the ignored private files. They never travel with a clone, so each
machine needs its own copy before the agent tools can reach a provider:

```sh
ls private/          # secrets.zsh, aws/, repos.txt  (see "Secrets" below)
```

`bin/bootstrap-nix.sh` prints what is missing. A clone with no `private/` still
switches and links; it just has no provider URLs, and `install.sh` skips the
links whose sources are absent.

Two steps live outside the Nix layer and on Fedora are needed before
`install-tools.sh` can build `lnx`:

```sh
sudo dnf install -y gcc     # cgo dependency; a Nix gcc would carry the wrong libc
./bin/install-tools.sh      # polytoken, and the go-built CLIs
```

## Targets

| Target | Machine |
| --- | --- |
| `workstation` | A Fedora desktop |
| `laptop` | The Framework 13: a workstation plus its chassis workarounds |
| `mac` | The work Mac |
| `devbox` | A headless Fedora VM on the Proxmox host |

Apply one directly when it is already set up:

```sh
home-manager switch --flake ~/dotfiles#workstation
home-manager switch --flake ~/dotfiles#laptop
home-manager switch --flake ~/dotfiles#mac
home-manager switch --flake ~/dotfiles#devbox
```

## Updating

Each layer owns a different thing and they are applied in this order.

### Repository changes

On the machine where you edit, the files are already in place. Anywhere else, pull first.

```sh
git pull --ff-only                      # on a machine that is not where you edit
home-manager switch --flake ~/dotfiles#laptop
./install.sh                            # only when the set of linked paths changed
bin/install-tools.sh                    # polytoken, and the go-built CLIs
bin/install-tools.sh --update           # same, pulling new releases
```

Linked files (nvim, zellij, git, crush) take effect as soon as the checkout changes, because they are
symlinks into it; only Nix changes need the switch. `home-manager generations` lists the previous
generations and `home-manager --rollback` returns to the last one.

### Nix packages

`bin/update.sh` moves the pinned inputs, switches the generation, and reinstalls the tools built
with Go. `flake.lock` records the result, so commit it and every other machine builds the same
versions.

```sh
bin/update.sh                  # every layer this repo owns
bin/update.sh --system         # also the host: dnf and firmware, or softwareupdate on macOS
```

Pass `--system` only when you want the host's own packages touched: it needs sudo and can ask for a
reboot.

Update the flake inputs together, never one at a time. `nixpkgs` and `home-manager` both follow
`nixpkgs-unstable` and are versioned by release line, so moving `nixpkgs` alone can leave
`home-manager` a release behind and it then warns on every build. `bin/update.sh` updates them in
one call and checks the pair afterwards.

To do it by hand, and then commit the lock:

```sh
nix flake update
home-manager switch --flake ~/dotfiles#laptop
git add flake.lock && git commit -m "update flake inputs"
```

### The Fedora host

Root-owned packages are dnf's business, not Home Manager's:

```sh
sudo dnf upgrade --refresh
fwupdmgr refresh --force && fwupdmgr update      # Framework firmware
```

Flatpak applications update weekly by themselves (`nix/flatpak.nix`). `docs/fedora.md` has the
host-side detail, including when a reboot is needed.

### Guests

One command pulls, switches, relinks, and installs tools:

```sh
./proxmox/update-devbox.sh devbox          # --git/--repos/--agents/--secrets as needed
./proxmox/update-devbox.sh devbox --dnf    # also upgrade the guest's Fedora packages
```

A guest's kernel only changes with `--dnf`, and a new kernel needs a reboot before it is running.
`proxmox/README.md` has the rest.

## Configuration ownership

| Area | Location |
| --- | --- |
| Portable user packages and shell integrations | `nix/packages.nix`, `nix/zsh.nix` |
| Shared and platform-specific Home Manager settings | `nix/common.nix`, `nix/fedora.nix`, `nix/darwin.nix` |
| Cross-platform graphical applications | `nix/apps.nix` |
| Fedora desktop modules | `nix/desktop.nix`, `nix/fonts.nix`, `nix/audio.nix` |
| Linux desktop applications | `nix/flatpak.nix` (Slack, Discord, Obsidian, Spotify, Signal) |
| PipeWire / WirePlumber configuration | `nix/audio.nix` |
| Niri compositor and DMS desktop appearance | `niri/`, `dms/`, `install.sh` |
| Plain editor, terminal, multiplexer, Git, and tool configuration | Individual directories and `install.sh` |
| Mac GUI application reference | `Brewfile` |
| Secrets and machine-specific overrides | Ignored `private/` and `*.private` files |

See `AGENTS.md` for the detailed operating context and maintenance patterns.

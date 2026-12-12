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

Two layers: **dnf does the host, Nix does the user environment.** On a brand-new
Fedora machine the dnf layer comes first, because the Nix bootstrap needs `git`
and the agent tools need `gcc`:

```sh
git clone git@github.com:treethought/dotfiles.git "$HOME/dotfiles"
cd "$HOME/dotfiles"
sudo ./fedora/install-host.sh          # repositories and host packages
```

That script adds RPM Fusion, Ghostty, Tailscale, the audio and session packages,
and the build tools. `docs/fedora.md` ("Installing a new Fedora host") explains
each group and the order to do things in. On a Mac there is no such layer;
`Brewfile` is the reference.

Then the Nix layer, in three commands. `bin/bootstrap-nix.sh` installs Nix and a
`home-manager` from this flake's own locked inputs, then applies the target and
links the configuration files.

```sh
git clone git@github.com:treethought/dotfiles.git "$HOME/dotfiles"
cd "$HOME/dotfiles"
./bin/bootstrap-nix.sh --switch
```

`--switch` picks `workstation` on Linux and `mac` on macOS. The Framework laptop
is the one exception, because it imports chassis-specific workarounds:

```sh
./bin/bootstrap-nix.sh --switch --target laptop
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
./bin/install-tools.sh      # polytoken, lnx, diderot, roast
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
bin/install-tools.sh                    # polytoken, lnx, diderot, roast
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

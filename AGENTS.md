# Dotfiles agent guide

## Purpose

This repository is a cross-platform personal environment with shared configuration and specific per-platform modules. Keep shared configuration portable, keep secrets out of Git, and follow the package ownership documented below.

## Secrets and identifying details

This repository is public.

- Secrets never go in Git: API keys, tokens, passwords, private keys, cookies, session IDs.
  Tools read them from the environment; values that have to exist live in `private/`,
  `*.private`, or the local `handoff.md`. The same rule covers anything naming private
  repositories, such as `private/repos.txt`.
- Identifying details need permission before they are added: IPs, MAC addresses, host names,
  domains, tailnet names, usernames, email addresses, serials, machine IDs. That is per value
  and per file.
- Hardware is described where the configuration depends on it, such as sleep states, audio
  codecs, or NIC behaviour, and not merely to name the machine.
- Host-specific facts belong in `handoff.md`; documentation refers to them with placeholders.
  Check the diff for these patterns before staging.

## First steps

Read `README.md`, `docs/fedora.md`, `docs/proxmox.md`, and `docs/hardware.md` for repository and machine context, and any local `handoff.md` (gitignored, not tracked) for current status. Inspect the relevant module and its callers before editing. Check `git status` first, since unrelated uncommitted work may be present.

On Fedora, the primary Home Manager target is:

```sh
home-manager switch --flake ~/dotfiles#laptop
```

Build without activating:

```sh
home-manager build --flake ~/dotfiles#laptop
```

On the Mac, the intended target is `#mac`, but the Mac migration is not complete.

## Installation

### Applying the configuration

Clone the repository, recreate ignored private files for the machine, apply the relevant Home Manager target, and run `install.sh` for plain configuration links. The targets are `laptop` (the Framework 13, which adds its chassis workarounds), `workstation` (any other Fedora desktop), `mac`, and `devbox` (a headless Fedora VM on the Proxmox host).

The installer backs up an existing destination with a timestamp before creating a symlink. It manages tmux, Starship, Neovim, Ranger, Git, Ghostty, Zellij, Crush, and PolyToken. Home Manager, not `install.sh`, manages `~/.zshrc`.

### Provisioning a guest

`proxmox/README.md` covers the headless Fedora guests. `create-devbox.sh` builds one on the Proxmox node, `update-devbox.sh` re-applies the flake and relinks an existing one, `destroy-devbox.sh` removes it, and `bootstrap-devbox.sh` is the guest-side script the first two run. `private/repos.txt` lists repositories to clone on a guest, one `owner/name` per line, with a `dir <path>` line setting the directory for the lines below it.

### Fedora system prerequisites

The repo does not manage root-owned system state. The Fedora host setup includes:

- Fedora KDE and Framework firmware updates.
- RPM Fusion, codecs, `ffmpeg`, and Intel media drivers.
- zsh, Ghostty from the `scottames/ghostty` COPR, and Tailscale. `fedora/install-host.sh` installs
  zsh *and* makes it the invoking user's login shell; the install alone is not enough, because Fedora
  KDE leaves the account on bash and every session then skips `nix/zsh.nix`. Tailscale's operator is
  stored **per tailnet**, so on the workstation (two tailnets) `--operator` must be set once for
  each; otherwise switching back fails with "profiles access denied". `docs/fedora.md` has the
  details.
- Snapper and Btrfs Assistant for root and home snapshots.
- A separate `/nix` Btrfs subvolume.
- PipeWire, Bluetooth, hardware, SELinux, system services, and Homebrew's Fedora build prerequisites.

See `docs/fedora.md` and `docs/hardware.md` for machine-specific details. Power management is provided by Fedora's `tuned`/`tuned-ppd` setup.

## Package ownership

Use the smallest appropriate ownership boundary:

| Software | Source | File or command |
| --- | --- | --- |
| Shared CLI tools, languages, fonts, shell integrations | Nix/Home Manager | `nix/packages.nix`, `nix/zsh.nix` |
| Applications you launch | Nix/Home Manager | `nix/apps.nix` |
| NUR packages | Nix/Home Manager | `nix/packages.nix`, currently Crush |
| A package shipped by its own flake | that flake, via an overlay | `nix/inputs.nix` (+ an input in `flake.nix`) |
| A Home Manager module shipped by its own flake | that flake | `nix/modules.nix` (+ an input in `flake.nix`, and the target's `modules` list) |
| Rex CLI and personal server, on the workstation and the devbox | Rex Nix flake / Home Manager | `nix/rex.nix` (+ the `rex` module from `nix/modules.nix`) |
| Flatpak desktop apps | Flathub through nix-flatpak | `nix/flatpak.nix` |
| PipeWire / WirePlumber configuration | Nix/Home Manager | `nix/audio.nix` |
| Ollama and local model serving, on the Framework Desktop only | Nix/Home Manager | `nix/hardware/framework-desktop.nix` |
| Fedora drivers, codecs, system services, audio engines, terminal, and native build toolchain | dnf or vendor/COPR repo | manual Fedora setup |
| Tailscale | Tailscale's installer, which uses its own repo; never Nix | `fedora/install-host.sh` |
| macOS GUI apps | Homebrew | `Brewfile` |
| Secrets and per-machine overrides | ignored local files | `private/`, `*.private` |
| Tools installed outside Nix and dnf that self-update | their installer, via `bin/install-tools.sh` | polytoken |
| gcx | Nix/Home Manager | `nix/packages.nix` |
| lnx | `go install` from the private bluesky-social repo | `bin/install-tools.sh` |
| roast | `go install` | `bin/install-tools.sh` |
| diderot | `go install` | `bin/install-tools.sh` |
| gas, nbx | `go install` from the internal bluesky-social/platform module | `bin/install-tools.sh` |
| slagctl | `go install` from the public bluesky-social/slagworks module | `bin/install-tools.sh` |
| skipper | `go install` from the internal bluesky-social/skipper module | `bin/install-tools.sh` |

Rex's server is a **user** unit, so it dies at logout unless the account lingers. `nix/rex.nix` warns
on switch but cannot enable it without root, and `docs/fedora.md` has the command. A machine that
hosts a server other machines reach needs `loginctl enable-linger` done once.

### Adding software from a URL

Given a project URL or install instructions, answer these in order and stop at the
first match. `nix/README.md` has the same table with more detail.

1. **In nixpkgs?** `nix search nixpkgs <name>`, or `nix eval --impure --expr 'let
   p = import (builtins.getFlake "nixpkgs") { system = "x86_64-linux"; }; in p ?
   <name>'`. If yes → `nix/packages.nix` (CLI tool) or `nix/apps.nix` (an app you
   launch). **No flake input, no `flake.nix` change.**
2. **A Flathub app?** → `nix/flatpak.nix`.
3. **Its own flake?** Run `nix flake show <url>` and branch on what it exports:
   - `packages.<system>.*` → add the `.url` input in `flake.nix`, add the name to
     `pkgFlakes` in `nix/inputs.nix`, then name `pkgs.<name>` in `packages.nix` or
     `apps.nix`. `flake.nix` needs nothing else — the overlay receives the whole
     `inputs` set, so no argument list and no target changes.
   - `homeManagerModules.*` → add the input, re-export it in `nix/modules.nix`,
     then add that attribute to the `modules` list of each target that needs it.
   - **Both** → prefer the package; the module is only needed for configuration.
4. **`go install`, a curl-pipe installer, or self-updating?** →
   `bin/install-tools.sh`.
5. **Root-owned** — a driver, a COPR, a system service? → dnf, and record it in
   `docs/fedora.md`.

The distinguishing question for step 3 is **"is it a derivation?"** A package is,
so it can be an overlay attribute and no target learns about it. A module declares
`programs.*` / `services.*` options, so targets must import it.

`flake.nix`'s `inputs` block is the one place a flake URL must be written per
flake: the flake schema has no way to declare inputs from a list. Everything after
that is list-driven — `pkgFlakes` in `nix/inputs.nix` — so adding a package never
touches `outputs` or `homeConfigurations`.

Never add a package to `nix/packages.nix` or `nix/apps.nix` that nixpkgs does not
provide. Never thread a new app through `flake.nix`'s `homeConfigurations` unless
step 3 says it is a module.

The agent tools read their endpoint URLs from the environment (private/secrets.zsh), so a new
machine needs `private/secrets.zsh` before crush, opencode, polytoken, or roast can reach a
provider.

### Private Go modules

The `bluesky-social` Go modules are mostly public; `lnx` is private. Installing it
needs two things:

- `home.sessionVariables.GOPRIVATE = "github.com/bluesky-social/*"` in `nix/common.nix`
  keeps the toolchain off the public checksum database and proxy, which do not have
  the private modules. Go derives `GONOPROXY` and `GONOSUMDB` from it. The pattern is
  broader than necessary on purpose, so a new private module does not silently break.
- The `gh` credential helper in `git/gitconfig` supplies a token over HTTPS. Run
  `gh auth login` on a new machine before installing `lnx`, or it fails with a 404
  from `sum.golang.org` that reads like a missing repository rather than an
  unauthenticated request.

No `git config url.*.insteadOf` rewrite is needed; HTTPS plus the helper is enough.

The package boundaries are intentional: terminal and host-integrated tools use Nix or the system package manager, while desktop applications use Flatpak where appropriate. Keep a plugin host and its plugins from the same package ecosystem when ABI compatibility matters.

### Adding Nix packages

Add a package to `nix/packages.nix`, then use the normal build and switch workflow. Small custom binary packages can be defined in a local `let` there with pinned versions and hashes.

`librepods` and the pinned `ntn` Notion CLI are currently managed this way.

### Adding Flatpaks

Add the exact Flathub application ID to `nix/flatpak.nix`, then switch. Refresh KDE's application cache if an installed icon does not appear:

```sh
kbuildsycoca6 --noincremental
```

### System packages

Root-owned system software is maintained separately from Home Manager. `fedora/install-host.sh` installs the packages on a new Fedora host; record significant changes in `docs/fedora.md`, `docs/proxmox.md`, or `docs/hardware.md`, and update `fedora/baseline.txt` when the installed baseline changes.

### Homebrew

`Brewfile` is the reference for the Mac target only. Homebrew is not used on Fedora, and nothing on
Linux should depend on it. The Bluesky CLIs that used to come from the shared tap as casks — `gas`,
`nbx`, `slagctl`, and `skipper` — are now installed with `go install` by `bin/install-tools.sh`,
which is the only path that works on both platforms. `pup` was removed because it is no longer used.

What remains in `Brewfile` is Mac-only: GUI applications, and CLI tools whose only home is Homebrew.
Do not run `brew bundle` on Fedora.

## Updating a machine

`bin/update.sh` is the one command for the layers this repository owns. It updates every flake
input, switches the Home Manager generation, reinstalls the tools built with Go, and on macOS runs
`brew bundle` and `brew upgrade`.

```sh
bin/update.sh              # repo-owned layers, no sudo
bin/update.sh --system     # also the host: dnf and firmware, or softwareupdate on macOS
```

Update the flake inputs together, never one at a time. `nixpkgs` and `home-manager` both follow
`nixpkgs-unstable`, so they are versioned by release line; moving `nixpkgs` alone can leave
`home-manager` a release behind, and it then warns on every build that the two disagree.
`bin/update.sh` updates them in one call and checks the pair afterwards.

`--system` is opt-in because it needs sudo and can require a reboot. On Fedora it is
`dnf upgrade --refresh` plus `fwupdmgr`; on macOS it is `softwareupdate`, which also carries firmware.

## Nix and Home Manager rules

- `flake.nix` defines `laptop` and `workstation` for `x86_64-linux` (one shared definition, differing only in whether a `hardware/` module is added: `framework13.nix` for the laptop, `framework-desktop.nix` for the workstation), `mac` for `aarch64-darwin`, and `devbox` for the headless Fedora VM on the Proxmox host.
- `nix/common.nix` imports shared packages and zsh behavior.
- `nix/fedora.nix` contains Fedora integration: home directory, terminfo and locale fixes for Nix programs, XDG paths for the session.
- `nix/desktop.nix` contains everything that needs a display, and imports `nix/audio.nix`, `nix/flatpak.nix`, and `nix/fonts.nix`. A headless host simply does not import it.
- `nix/README.md` explains the module layout and where a new package belongs.
- `nix/darwin.nix` contains Mac-only settings.
- `nix/flatpak.nix` manages Flathub apps on Linux.
- `nix/audio.nix` manages the PipeWire config files and the internal-mic reset unit. It does not install the engine.
- `flake.lock` pins inputs and should change when inputs are intentionally updated.
- A new file referenced by a flake must be staged or intent-to-added before evaluation because flakes only see Git-tracked files.
- `home.stateVersion` records the module compatibility baseline and is changed deliberately.
- `~/.zshrc` is generated and read-only. Put shell behavior in `nix/zsh.nix`, not by appending to the generated file.
- Credentials, API keys, private paths, and machine-specific identity belong in ignored local files rather than the Nix store or repository.

After changing Nix code, run the narrowest build first, then the switch. If a build fails, fix the first failure before making unrelated edits. Build logs are useful with:

```sh
nix log /nix/store/<derivation>.drv
```

## Configuration links

`install.sh` creates links for:

- `tmux/tmux.conf` -> `~/.tmux.conf`
- `starship/starship.toml` -> `~/.config/starship.toml`
- `niri/config.kdl`, `niri/local-overrides.kdl`, and the DMS directory below
- Neovim, Ranger, Ghostty, Zellij, Git, Crush, and PolyToken config paths

When adding a managed file, update `install.sh` and test it on a non-conflicting path. Preserve the backup behavior.

## Terminal: zellij

`install.sh` links the whole of `zellij/` to `~/.config/zellij`, so anything written there from inside
zellij lands in the repo. Caches and plugins live in `~/.cache/zellij` and `~/.local/share/zellij`, so
normal use writes nothing here; `config.kdl.bak`, if zellij ever rotates the file, is worth ignoring.

Zellij is the local workspace, and it is also the way long-running work survives on a guest.
`zj <host> [session] [command]` in `nix/zsh.nix` is the whole interface: the session defaults to
`main`, is created when missing, and a trailing command starts inside it (`zj devbox poly polytoken
continue`). The session lives on the guest, so a sleep or a dropped connection only detaches the
client. Nothing is created at login: a session exists because someone started it.

Opening the guest's session manager on arrival was tried and dropped. Zellij has no option for it:
the `welcome-screen` alias has no effect on a new session, and `default_layout` pointing at a
manager-only layout would also apply to sessions the manager creates, so it needs a layout plus a
wrapper, and leaves that session running in the guest's list forever. Inside any session the manager
is one keybind away: session mode, then `w` for the plugin or `s` for the fzf picker. To restore it,
add `zellij/layouts/manager.kdl` and a no-session branch in `zj` running
`zellij attach manager || zellij -s manager -n manager`.

## Desktop: niri and DMS

The session is niri with DMS, a Quickshell-based shell that draws the bar and also generates
niri configuration. Both binaries come from the distro, not Nix; the config below is linked by
`install.sh`.

| Path | Owner | Notes |
| --- | --- | --- |
| `niri/config.kdl` | hand-edited | Stock niri config; local changes are marked `LOCAL:` |
| `niri/local-overrides.kdl` | hand-edited | Included last, so it wins over everything DMS generates |
| `dms/niri/*.kdl` | DMS | Generated from the DMS settings UI, tracked so a checkout reproduces the look |
| `dms/settings.json` | DMS | UI state, linked to `~/.config/dms/settings.json` |

`dms/niri` is linked as a whole directory, so any file DMS starts generating lands in the repo.
DMS writes through the symlink: a change in its UI edits the tracked file.

Rules:

- Change gaps, colours, corner radius, and focus-ring width in the DMS UI. Editing `dms/niri/*.kdl`
  by hand is pointless because DMS rewrites those files.
- Put anything that must survive regeneration in `niri/local-overrides.kdl`, never in `config.kdl`
  after the includes.
- Includes apply in file order and later values win. Only one `layout` node is allowed per file,
  which is why overrides live in a separate included file rather than a trailing block.
- Enabling a DMS feature is two steps: let DMS create its file (UI or `dms setup <component>`),
  then add `include "dms/<name>.kdl"` to `config.kdl`. `dms setup` never edits includes, and an
  include pointing at a missing file fails the whole config.
- `dms/niri/input.kdl` overrides touchpad and mouse settings from `config.kdl`.

## Audio

PipeWire configuration for Linux audio production and live coding is split by ownership: Nix
writes the config, dnf installs the engine. `nix/audio.nix` owns
`~/.config/pipewire/pipewire.conf.d/` and a systemd user unit, while PipeWire, WirePlumber,
`rtkit`, `pipewire-jack`, and any DAW or plugin come from dnf. Keep it that way: a plugin host
and its plugins must share one glibc, and the engine needs root-owned realtime setup.

The internal mic has a known +30 dB preamp boost that sits outside WirePlumber's volume
model and clips the ADC, so input level runs hot and distorted no matter what the desktop
slider says. `nix/audio.nix` zeroes that control at login. `docs/hardware.md` has the control
numbers and how to measure the real signal with `pw-record` and `ffmpeg astats`. Do not
diagnose input gain from a mixer GUI alone; those sliders do not show every gain stage.

Hardware notes: the USB interface is a Universal Audio Volt 2 (card `V2`, 44.1-192 kHz). It
has no software mixer, so input gain is the physical knob, and with nothing plugged into an
input it still appears as a source reading about `-76 dBFS`, silence that is easy to mistake
for a working device. Always confirm the default source is the input actually in use and that
a connected interface has something attached.

## Local models (Framework Desktop)

`workstation` is the Framework Desktop (Ryzen AI Max+ 395, ROCm target `gfx1151`), the only
machine here with the memory to serve models locally. `nix/hardware/framework-desktop.nix`
enables `services.ollama` as a **user** service with `acceleration = "rocm"`, and
`docs/hardware.md` has the measurements. The numbers that decide what fits:

| Fact | Value | Why it matters |
| --- | --- | --- |
| Memory | 62 GiB, unified with the iGPU | weights come out of system RAM, not a VRAM budget |
| Default GPU memory | 512 MiB VRAM carve-out plus ~31 GiB GTT | room for roughly a 30B q4 model, less the KV cache |
| CPU | 16 cores / 32 threads | the slow path; a model that spills to CPU crawls |
| ROCm | 7.2.4, with `gfx1151` in the pinned target list | the accelerated build is a download, not a compile |

- Size models honestly: a q4 quant is about 0.6 GB per billion parameters, plus KV cache. A 70B
  q4 needs a larger GTT, and GTT comes from the kernel cmdline (`amdgpu.gttsize`,
  `ttm.pages_limit`), which is host-owned like the sleep state — `docs/hardware.md` has the
  commands, and neither belongs in Nix.
- Do not install Ollama from the vendor script. It targets root, `/usr/local`, and self-updates
  outside any generation, while the nixpkgs ROCm build is cached and already covers this APU.
- Model weights live in `~/.ollama/models` (`OLLAMA_MODELS` in the module). If home snapshots are
  ever enabled, move them to a subvolume outside them.

## AirPods and Bluetooth

The current repo installs `librepods` through Nix as an AirPods utility. Hailey's MagicPods fork remains a possible future option, but it is not part of the current configuration.

Bluetooth and PipeWire are system/session concerns, not ordinary Nix packages. Diagnose them with:

```sh
bluetoothctl show
bluetoothctl devices
bluetoothctl info <MAC>
pactl list short cards
systemctl --user status pipewire pipewire-pulse wireplumber
```

Avoid changing `/etc/bluetooth/main.conf` or system services automatically. Such changes require explicit manual documentation and should be reversible.

## Git and documentation

Keep documentation synchronized with actual files, especially package lists and installation commands. Make repository changes without committing or pushing unless explicitly requested.

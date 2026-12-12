# Nix modules

Each file is one capability; machines are composed from them in `flake.nix`.

## Where does this package go?

Answer in order and stop at the first match. This is the whole rule; the sections
below only add detail.

| # | The software is… | Put it in | Needs a flake input? |
| --- | --- | --- | --- |
| 1 | in nixpkgs, used from a shell | `nix/packages.nix` | no |
| 2 | in nixpkgs, an app you launch | `nix/apps.nix` | no |
| 3 | a Flatpak | `nix/flatpak.nix` | no (already have `nix-flatpak`) |
| 4 | shipped by its own flake **as a package** | `nix/inputs.nix` + the list in 1 or 2 | **yes**, see below |
| 5 | shipped by its own flake **as a HM module** | `nix/modules.nix` + the target's `modules` list | **yes**, see below |
| 6 | needing a display, Wayland, or Fedora integration | `nix/desktop.nix` | no |
| 7 | built by `go install` or self-updating | `bin/install-tools.sh` | no |
| 8 | root-owned: a driver, COPR, system service | dnf, documented in `docs/fedora.md` | no |
| 9 | a workaround for one chassis | `nix/hardware/<machine>.nix` | no |

Rows 1-3, 6-9 never touch `flake.nix`. Only rows 4 and 5 do, and the question
that separates them is **"is it a derivation?"**:

- **A package is a derivation.** It can be an overlay attribute, so modules
  write `pkgs.<name>` and no target has to know about it. → `inputs.nix`
- **A module is not.** It declares options (`programs.*`, `services.*`), so the
  targets that need those options must import it. → `modules.nix`

Check which one you have:

```sh
nix flake show <flake-url> | grep -E 'packages|homeManagerModules'
```

## Modules

| File | Adds | Imported by |
| --- | --- | --- |
| `common.nix` | username, state version, session variables, and the two modules below | every target |
| `packages.nix` | CLI, language, and agent tooling | `common.nix` |
| `inputs.nix` | flake-provided **packages**, exposed as `pkgs` attributes (overlay) | `flake.nix` (overlay) |
| `modules.nix` | flake-provided **Home Manager modules**, re-exported for targets | `flake.nix` (the `modules` lists) |
| `zsh.nix` | shell behaviour, generates `~/.zshrc` | `common.nix` |
| `fedora.nix` | Fedora integration: home directory, terminfo/locale fixes, XDG paths | `laptop`, `workstation`, `devbox` |
| `darwin.nix` | macOS integration: home directory, Ghostty CLI path, fonts | `mac` |
| `apps.nix` | launchable applications, as opposed to the CLI tools in `packages.nix` | `laptop`, `workstation`, `mac` |
| `desktop.nix` | Fedora desktop integration: Wayland tools, browser and AirPods helpers, colour temperature | `laptop`, `workstation` |
| `audio.nix` | PipeWire config files | `desktop.nix` |
| `flatpak.nix` | Flathub applications | `desktop.nix` |
| `fonts.nix` | font packages | `desktop.nix` |
| `ops.nix` | cloud and cluster tooling (argocd, pulumi, awscli2, kubectl, k9s, kubernetes-helm); heavy, and argocd is not cached for the current pin | `laptop`, `workstation` |
| `rex.nix` | Rex: the CLI, the personal server, and its own Tailscale node. Needs `modules.nix`'s `rex` module imported alongside it | `workstation`, `devbox` |
| `headless.nix` | headless-only tools and services, currently Obsidian Sync | `devbox` |
| `hardware/framework13.nix` | workarounds for the Framework 13's chassis, such as the internal-mic preamp reset | `laptop` |

## Targets

```
workstation = common + fedora + apps + desktop + ops   (plus Rex and the nix-flatpak module)
laptop      = workstation + hardware/framework13, minus Rex
devbox      = common + fedora + rex + headless
mac         = common + darwin + apps
```

`laptop` and `workstation` are one definition in `flake.nix` (`mkFedoraDesktop`)
that takes the hardware modules and a set of host-role modules as its arguments.
A new Fedora desktop is `workstation`; a machine with chassis quirks gets its own
`hardware/<machine>.nix` and is added alongside `laptop` as one line, not as a
copy of the whole list. A host role that only some machines carry, such as Rex,
goes in the second argument so the shared definition stays shared.

## Where a new package goes

- Usable from a terminal anywhere (CLI tools, languages, `mosh`, `rsync`): `packages.nix`
- An application you launch, shared by Linux and macOS: `apps.nix`
- Needs the Fedora display, sound, or Wayland session: `desktop.nix`
- Needs root, a distro path, or distro integration: `fedora.nix`, `darwin.nix`, or dnf/Homebrew
- Heavy tooling only one machine needs: `ops.nix` (or another role module), not `packages.nix`
- A GUI application that ships as Flatpak: `flatpak.nix`
- A workaround for one machine's chassis, such as a codec quirk: `hardware/<machine>.nix`

## Flake-provided software

Two files hold the inputs that are neither nixpkgs nor Flatpak, split by what the
upstream flake provides.

**`inputs.nix` — packages.** An overlay, so the package becomes `pkgs.<name>` and
modules name it like any nixpkgs package. `colibri` is the current example.

Adding one is **two lines**, and only the first is unavoidable:

```nix
# flake.nix — the flake schema requires an input per flake; this cannot be a list
colibri.url = "github:colibri-social/colibri.social";

# nix/inputs.nix — the list every package flake goes in
pkgFlakes = [ "colibri" ];
```

Then name `pkgs.<name>` in `packages.nix` or `apps.nix`. The overlay receives the
whole `inputs` set, so `flake.nix` never grows an argument or a `homeConfigurations`
edit per package, and `inputs.nix` stays a list of names rather than a set of
`name = value` assignments.

**`modules.nix` — Home Manager modules.** Re-exported under short names, because
a module cannot be an overlay attribute. `rex` and `nix-flatpak` are the current
examples. Same two-step cost, except the second line is an attribute rather than
a list entry, and the module still has to be named per target:

```nix
# nix/modules.nix
{ rex, nix-flatpak, ... }: { rex = rex.homeManagerModules.default; ... }

# flake.nix — only the targets that need its options
"workstation" = mkFedoraDesktop "x86_64-linux" [ ] [ moduleFlakes.rex ./nix/rex.nix ];
```

A module takes effect only in the targets that import it, so unlike a package it
is deliberately listed per target.

**When the upstream flake offers both**, as colibri does (`packages.default` and
a `homeManagerModules.default` that installs it), prefer the package: it needs no
per-target wiring. Use the module only when it configures something, as rex's
does.

## Adding a target

Add an entry under `homeConfigurations` in `flake.nix` and list the modules it sums.

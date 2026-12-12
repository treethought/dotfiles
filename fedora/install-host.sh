#!/usr/bin/env bash
# Install the root-owned packages this repository expects on a Fedora host.
#
#   sudo ./fedora/install-host.sh              # repositories, then packages
#   sudo ./fedora/install-host.sh --dry-run    # print the commands only
#
# This is the dnf half of a new machine; the Nix half is bin/bootstrap-nix.sh.
# Run it first, because the Nix bootstrap needs git and the agent tools need gcc.
#
# It is deliberately narrow. Fedora KDE already ships PipeWire, its PulseAudio
# and ALSA layers, WirePlumber, and Flatpak, so those are not reinstalled here;
# the script asks dnf for the pieces that are genuinely additions or that the
# desktop does not bring (the JACK layer, the GUI terminal, the session).
#
# Everything it installs is idempotent: dnf treats an installed package as a
# no-op, and each repository is checked before it is added.
set -uo pipefail

dry_run=0
for arg in "$@"; do
    case $arg in
        --dry-run) dry_run=1 ;;
        -h | --help)
            sed -n '2,14p' "$0"
            exit 0
            ;;
        *)
            echo "install-host.sh: unknown argument: $arg" >&2
            exit 2
            ;;
    esac
done

if [ "$(id -u)" -ne 0 ]; then
    echo "install-host.sh: run as root (sudo $0)" >&2
    exit 1
fi

run() {
    if [ "$dry_run" = "1" ]; then
        printf '  would run: %s\n' "$*"
    else
        "$@"
    fi
}

step() { printf '\n==> %s\n' "$*"; }

# Fedora's release number, used to pick the matching RPM Fusion builds.
fedora=$(rpm -E %fedora)

step "RPM Fusion (codecs, ffmpeg, media drivers)"
# The free repository carries the codecs; nonfree carries the rest of the media
# stack. Both are needed before ffmpeg and the Intel media drivers resolve.
if rpm -q rpmfusion-free-release >/dev/null 2>&1; then
    echo "  already enabled"
elif [ "$dry_run" = "1" ]; then
    printf '  would run: dnf install -y rpmfusion-free-release-%s rpmfusion-nonfree-release-%s\n' "$fedora" "$fedora"
else
    dnf install -y \
        "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${fedora}.noarch.rpm" \
        "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${fedora}.noarch.rpm"
fi

step "Ghostty (scottames/ghostty COPR)"
# Not packaged in Fedora at all. Nix supplies only its terminfo entry, because
# you SSH from Ghostty; the binary itself is the COPR's.
if rpm -q ghostty >/dev/null 2>&1; then
    echo "  already installed"
else
    run dnf install -y 'dnf-command(copr)'
    run dnf copr enable -y scottames/ghostty
fi

step "Tailscale (own repository, not Fedora's)"
# Fedora 45 ships 1.98.8, and the work tailnet refuses infrastructure
# connections below client 1.98.10, so the distro build joins the tailnet and
# then cannot reach the hosts that matter. The vendor repository tracks current
# stable. See docs/fedora.md for the full explanation.
#
# A Fedora build already installed from the distro repository has to be
# replaced, not just skipped: it is the wrong version and the reason this
# section exists. Installing from the vendor repo with the fedora repos
# disabled is what does the swap, while leaving the vendor repo as the source
# for every later upgrade.
tailscale_repo=tailscale-stable
if rpm -q --qf '%{VERSION}' tailscale 2>/dev/null |
    awk -F. '{ exit !($1 > 1 || ($1 == 1 && ($2 > 98 || ($2 == 98 && $3 >= 10)))) }'; then
    echo "  already installed at a usable version"
else
    run dnf install -y 'dnf-command(config-manager)'
    run dnf config-manager addrepo --overwrite \
        --from-repofile=https://pkgs.tailscale.com/stable/fedora/tailscale.repo
    run dnf install -y \
        --disablerepo='fedora*' \
        --repo="$tailscale_repo" tailscale
fi

# The vendor package's %post only runs `systemd_post`, which enables a unit on
# a fresh install but does not reload the manager. Starting it here fails with
# "Unit tailscaled.service not found" while the manager still has the old unit
# set cached, which is the symptom to expect on a machine that just installed
# or replaced the package.

step "Host packages"
# Grouped so a failure names the part that broke.
#
#   zsh                 the login shell; must live outside /nix so the account
#                       still logs in if the store is unmounted
#   git curl gcc make   needed before Nix exists; gcc is also the cgo compiler
#                       for the `go install` tools, and a Nix gcc would carry a
#                       libc that does not match the system's
#   ghostty             the terminal, and the entry point for everything else
#   pipewire-jack-...   lets JACK clients connect; PipeWire itself ships with KDE
#   tuned tuned-ppd     power management; tuned-ppd is the compatibility daemon
#                       that keeps power-profiles-daemon clients working
#   snapper btrfs-...   snapshots for root and home
#   niri DankMaterial.. the session and its shell, both packaged in Fedora 45;
#                       only their configuration lives in this repository
#
# Flatpak is included for safety rather than need: Fedora KDE ships it, but
# nix/flatpak.nix drives the `flatpak` binary on switch, so it has to exist.
run dnf install -y \
    zsh git curl gcc make \
    ghostty \
    pipewire-jack-audio-connection-kit \
    tuned tuned-ppd \
    snapper btrfs-assistant \
    niri DankMaterialShell \
    flatpak

step "Enabling Tailscale"
# daemon-reload first: on a machine that just installed or replaced the package
# the manager may still hold the previous unit set, and `enable --now` then
# fails with "Unit tailscaled.service not found" even though the file is on
# disk. It is also why an error here does not abort the script.
run systemctl daemon-reload
if ! run systemctl enable --now tailscaled; then
    echo "  could not start tailscaled; run 'systemctl daemon-reload && systemctl enable --now tailscaled'" >&2
fi

step "Done"
cat <<'EOF'

Next, in order:

  1. Join the tailnet, making this account the daemon's operator so that
     switching tailnets works without sudo (`tsme`/`tswork`):

       sudo tailscale up --operator="$USER"

  2. Chassis workarounds, only on hardware that needs them:

       sudo ./fedora/sleep-deep.sh        # Framework 13 suspend fix

  3. The user layer, which docs/fedora.md and README.md cover:

       ./bin/bootstrap-nix.sh --switch    # --target laptop on a Framework 13
       ./install.sh
       ./bin/install-tools.sh

  4. Record the result, since fedora/baseline.txt is a snapshot:

       dnf repoquery --userinstalled > fedora/baseline.txt
EOF

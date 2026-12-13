#!/usr/bin/env bash
# Install what a fresh clone needs before Home Manager can run.
#
#   ./bin/bootstrap-nix.sh              # install Nix and home-manager
#   ./bin/bootstrap-nix.sh --switch     # then apply this machine's target
#
# This covers only the Nix layer: Nix itself and a home-manager built from the
# flake's own locked input, so its release line matches the pinned nixpkgs. It
# deliberately does not touch dnf, Flatpak, or the ignored private/ files, which
# are separate decisions documented in docs/fedora.md and README.md.
set -uo pipefail

target=
do_switch=0
while [ $# -gt 0 ]; do
  case $1 in
    --target)
      target=${2:-}
      shift
      [ -n "$target" ] || { echo "bootstrap-nix.sh: --target needs a name" >&2; exit 2; }
      ;;
    --switch) do_switch=1 ;;
    -h | --help)
      sed -n '2,9p' "$0"
      exit 0
      ;;
    *)
      echo "bootstrap-nix.sh: unknown argument: $1" >&2
      exit 2
      ;;
  esac
  shift
done

die() { echo "error: $*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }
step() { printf '\n== %s\n' "$*"; }

DOTFILES=$(cd "$(dirname "$0")/.." && pwd)

# The installer wants a user account, not root: it creates /nix as root itself
# and enables a system daemon. Running this through sudo would build the
# profiles under root and leave the user without a home-manager.
[ "$(id -u)" -ne 0 ] || die "run this as your user, not with sudo"

# The Fedora laptop imports hardware/framework13.nix for its chassis quirks, so
# it has to be named with --target laptop rather than guessed from uname.
# Anything else on Linux gets the plain workstation target: the same
# capabilities without one chassis's workarounds.
case $(uname -s) in
  Linux) os=linux; default_target=workstation ;;
  Darwin) os=macos; default_target=mac ;;
  *) die "unsupported platform $(uname -s)" ;;
esac
target=${target:-$default_target}

# A flake only sees files Git tracks, so a clone with a dirty or missing index
# evaluates to something different from what the switch expects.
if [ -d "$DOTFILES/.git" ]; then
  if [ -n "$(git -C "$DOTFILES" status --porcelain 2>/dev/null)" ]; then
    printf 'note: %s has uncommitted changes; the switch will use the working tree\n' "$DOTFILES" >&2
  fi
else
  printf 'note: %s is not a Git repository, so flakes will ignore untracked files\n' "$DOTFILES" >&2
fi

# docs/fedora.md asks for a separate /nix subvolume so the store stays out of
# root snapshots. Putting it in the root subvolume instead is easy to do by
# accident and expensive to undo once packages are installed, so refuse rather
# than silently fill a snapshot.
check_nix_subvolume() {
  [ "$os" = linux ] || return 0
  have findmnt || return 0
  [ "$(findmnt -no FSTYPE / 2>/dev/null)" = btrfs ] || return 0
  # The path itself being a subvolume is what matters, whether or not it is a
  # separate mount: a nested subvolume is also excluded from root snapshots.
  if [ -e /nix ] && have btrfs && btrfs subvolume show /nix >/dev/null 2>&1; then
    return 0
  fi
  if [ ! -e /nix ] && have btrfs; then
    cat >&2 <<EOF
error: / is btrfs but /nix is not a separate subvolume.

The Nix store has to stay out of root snapshots; docs/fedora.md sets it up that
way. Create the subvolume first, then re-run:

  sudo btrfs subvolume create /nix
  sudo chown "\$(id -u):\$(id -g)" /nix

If /nix already exists as a subvolume under another name, or you have decided
the store belongs in the root snapshot on this machine, re-run with
NIX_SUBVOLUME_CHECK=0 to skip this check.
EOF
    return 1
  fi
  return 0
}
if [ "${NIX_SUBVOLUME_CHECK:-1}" != "0" ]; then
  check_nix_subvolume || exit 1
fi

step "Nix"
if [ -e /nix/var/nix/profiles/default ]; then
  echo "Nix is already installed at /nix"
  # A login that predates the install has no profile on PATH yet.
  if ! have nix && [ -r /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh ]; then
    # shellcheck disable=SC1091
    . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
  fi
else
  echo "installing Nix with the Determinate installer"
  # The upstream installer refuses to run on SELinux, which Fedora enforces, so
  # this uses the same Determinate installer the laptop and the guests use.
  # --no-confirm keeps it non-interactive; it asks nothing that a policy would
  # change, and the answer it would give here is the one already documented.
  curl --proto '=https' --tlsv1.2 -sSf -L https://install.determinate.systems/nix |
    sh -s -- install --no-confirm || die "the Nix installer failed"
  if [ -r /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh ]; then
    # shellcheck disable=SC1091
    . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
  fi
fi
have nix || die "nix is installed but not on PATH; log out and back in, then re-run"

# Flakes and the nix CLI are needed for everything below. The Determinate
# installer enables both, so this only reports a gap rather than editing a
# config file the installer owns.
if ! nix --version 2>/dev/null | grep -q 'nix'; then
  die "nix is on PATH but does not answer --version"
fi

step "home-manager"
# Run home-manager from this flake's locked input rather than from a floating
# ref, so its release line matches the pinned nixpkgs. bin/update.sh warns when
# those two disagree, and installing them separately is how that mismatch
# happens.
#
# It is run, not installed. A `nix profile install` here leaves an entry in the
# profile that Home Manager's own cleanup never removes: that cleanup looks for
# entries ending in `home-manager-path` (the package set it writes), while an
# install of `#home-manager` ends in just `home-manager`. Both then provide
# bin/home-manager, and the first switch fails with "An existing package
# already provides the following file". Running it keeps the command out of the
# profile entirely, so there is nothing to collide with.
hm_run() {
  # The command comes from the home-manager input itself; this flake does not
  # export it. --impure lets a plain checkout resolve as a flake.
  nix run --impure "$hm_path#home-manager" -- "$@"
}
hm_path=$(nix eval --raw --impure \
  --expr "(builtins.getFlake \"$DOTFILES\").inputs.home-manager.outPath" 2>/dev/null) ||
  die "cannot read the home-manager input from $DOTFILES/flake.lock"

# Extra steps this script does not do, because each is a system or per-machine
# decision that docs/fedora.md and README.md describe in context.
missing=
[ -f "$DOTFILES/private/secrets.zsh" ] || missing="$missing private/secrets.zsh"
[ -d "$DOTFILES/private/aws" ] || missing="$missing private/aws"
[ -f "$DOTFILES/private/repos.txt" ] || missing="$missing private/repos.txt"
[ -f "$DOTFILES/git/gitconfig.local.private" ] || missing="$missing git/gitconfig.local.private"
if [ -n "$missing" ]; then
  step "Private files this clone does not have"
  # They are gitignored and never travel with a clone, so they have to be
  # recreated per machine. install.sh skips what is absent instead of failing.
  for f in $missing; do echo "  $f"; done
  echo
  echo "These are ignored by Git and must be recreated here. Until then the agent"
  echo "tools have no provider URLs and install.sh skips their links."
fi

if [ "$os" = linux ] && ! have gcc; then
  step "C compiler"
  # Some of lnx's dependency tree uses cgo, and a Nix gcc would carry a libc
  # that does not match the system's, so this one has to come from dnf.
  echo "install-tools.sh needs a system C compiler:"
  echo "  sudo dnf install -y gcc"
fi

if [ "$do_switch" -eq 1 ]; then
  step "Applying $target"
  hm_run switch --flake "$DOTFILES#$target" ||
    die "the switch failed; see the build log above"
  # The Nix profile is new here, so links into it were never made.
  [ -x "$DOTFILES/install.sh" ] && "$DOTFILES/install.sh"
  echo
  echo "applied $target. Next:"
  echo "  ./bin/install-tools.sh    # polytoken, and the go-built CLIs"
else
  echo
  echo "Nix and home-manager are ready. Apply this machine with:"
  echo "  ./bin/bootstrap-nix.sh --switch --target $target"
  echo "  ./install.sh"
  echo "  ./bin/install-tools.sh"
fi

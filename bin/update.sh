#!/usr/bin/env bash
# Update this machine: pinned Nix inputs, the Home Manager generation, and the
# tools installed outside Nix and dnf. Pass --system to also upgrade the host's
# own packages and firmware, which need sudo and can call for a reboot.
set -uo pipefail

system=0
target=
for arg in "$@"; do
  case $arg in
    --system) system=1 ;;
    --target)
      target=${2:-}
      shift
      [ -n "$target" ] || { echo "update.sh: --target needs a name" >&2; exit 2; }
      ;;
    -h | --help)
      sed -n '2,4p' "$0"
      exit 0
      ;;
    *)
      echo "update.sh: unknown argument: $arg" >&2
      exit 2
      ;;
  esac
done

have() { command -v "$1" >/dev/null 2>&1; }

case $(uname -s) in
  Darwin) os=macos; target=${target:-mac} ;;
  Linux) os=linux; target=${target:-workstation} ;;
  *) os=other; target=${target:-} ;;
esac

DOTFILES=$(cd "$(dirname "$0")/.." && pwd)
failed=

fail() {
  echo "$1 failed" >&2
  failed="$failed $1"
}

# Release line from a version like "27.05-pre" or "26.11pre1075288".
major_minor() {
  printf '%s' "$1" | sed -n 's/^\([0-9]\+\)\.\([0-9]\+\).*/\1.\2/p'
}

echo "== Nix inputs"
# Update every input in one command. Updating nixpkgs alone can cross a release
# boundary while home-manager stays on the previous one, and Home Manager then
# warns on every build that the two disagree.
nix flake update --flake "$DOTFILES" || fail "nix flake update"

echo "== Home Manager ($target)"
# Run it from the flake's locked input for the same reason bootstrap does; see
# bin/bootstrap-nix.sh. It also means the version check below compares the
# release line of the command that just ran.
hm_run() {
  # The command comes from the home-manager input itself; this flake does not
  # export it. --impure lets a plain checkout resolve as a flake.
  nix run --impure "$hm_path#home-manager" -- "$@"
}
hm_path=$(nix eval --raw --impure \
  --expr "(builtins.getFlake \"$DOTFILES\").inputs.home-manager.outPath" 2>/dev/null) ||
  fail "cannot read the home-manager input from $DOTFILES/flake.lock"
if hm_run switch --flake "$DOTFILES#$target"; then
  # Guard the pair that caused that warning: both inputs follow
  # nixpkgs-unstable, so they are versioned by release line and have to match.
  hm=$(hm_run --version 2>/dev/null)
  np=$(nix eval --raw --impure \
    --expr "(builtins.getFlake \"$DOTFILES\").inputs.nixpkgs.lib.version" 2>/dev/null)
  hm_line=$(major_minor "$hm")
  np_line=$(major_minor "$np")
  if [ -n "$hm_line" ] && [ -n "$np_line" ] && [ "$hm_line" != "$np_line" ]; then
    echo "warning: home-manager is $hm and nixpkgs is $np;" >&2
    echo "         these are different release lines and Home Manager will complain." >&2
    echo "         run 'nix flake update' and switch again." >&2
    failed="$failed home-manager/nixpkgs mismatch"
  fi
else
  fail "home-manager switch"
fi

echo "== Tools outside Nix and dnf"
"$DOTFILES/bin/install-tools.sh" --update || fail "install-tools.sh --update"

if [ "$os" = macos ] && have brew; then
  echo "== Homebrew"
  # The Brewfile is the Mac reference. Linux boxen keep Linuxbrew only for ad-hoc
  # use, so this never runs on Fedora: the entries include Mac-only casks.
  brew bundle --file "$DOTFILES/Brewfile" || fail "brew bundle"
  brew upgrade || fail "brew upgrade"
fi

if [ "$system" -eq 1 ]; then
  if [ "$os" = macos ]; then
    echo "== macOS system updates"
    # Firmware ships inside the OS on Apple hardware, so softwareupdate is the
    # whole system layer here; list first so a large update is not a surprise.
    softwareupdate --list || fail "softwareupdate --list"
    # -i -a installs everything offered. A macOS upgrade needs a restart, which
    # is prompted by the OS rather than forced from here.
    softwareupdate --install --all || fail "softwareupdate --install"
    if softwareupdate --list 2>&1 | grep -qi 'restart'; then
      echo "note: a restart is needed before the new OS version or tools take effect"
    fi
  elif [ "$os" = linux ]; then
    echo "== Fedora packages"
    # A kernel or driver upgrade needs a reboot before it is running, so report
    # that rather than rebooting underneath whatever is open.
    sudo dnf upgrade --refresh --assumeyes || fail "dnf upgrade"
    echo "== Firmware"
    if have fwupdmgr; then
      fwupdmgr refresh --force || fail "fwupdmgr refresh"
      fwupdmgr update --assume-yes || fail "fwupdmgr update"
    fi
    if have needs-restarting && ! needs-restarting -r >/dev/null 2>&1; then
      echo "note: a reboot is needed before the new kernel or drivers take effect"
    fi
  else
    echo "== System packages: no handler for $(uname -s)" >&2
  fi
fi

if [ -n "$failed" ]; then
  echo "update.sh: failed:$failed" >&2
  exit 1
fi

echo "== done"

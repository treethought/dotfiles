#!/usr/bin/env bash
# Install tools that live outside Nix and dnf.
# Polytoken installs only when missing; pass --update to refresh it. Everything
# built with Go always installs the newest tag, so a plain run keeps those current.
set -uo pipefail

update=0
for arg in "$@"; do
  case $arg in
    -u | --update) update=1 ;;
    -h | --help)
      sed -n '2,4p' "$0"
      exit 0
      ;;
    *)
      echo "install-tools.sh: unknown argument: $arg" >&2
      exit 2
      ;;
  esac
done

have() { command -v "$1" >/dev/null 2>&1; }

# Go binaries land in the user's bin directory, which home.sessionPath puts on
# PATH on every target. Pin it rather than defaulting, because go install honors
# an inherited GOBIN: one stray value in the environment would put a binary
# somewhere off PATH while this script still reported success. GOROOT is a
# read-only Nix store path, so $HOME/go/bin is the only place a tool can land.
GOBIN=$HOME/go/bin
export GOBIN

# lnx is private and platform and skipper are internal, so those need a
# credential. The rest of the bluesky-social modules used here (roast, diderot,
# slagworks) are public. bin/install-tools.sh inherits GOPRIVATE from the session,
# but set it here too so the script works when invoked from a context that never
# sourced the session environment. The pattern is broader than necessary on
# purpose, so a new private or internal module does not silently break.
: "${GOPRIVATE:=github.com/bluesky-social/*}"
export GOPRIVATE

failed=

# go_tool <name> <module-path>
# Always installs @latest, with no "already present" skip. That skip was the
# reason a stale build could survive a run: it checked PATH, so a binary from
# Homebrew or an old install counted as up to date and the new build was never
# made. @latest also resolves the newest tag without an API call, which matters
# because some of these modules are private or internal and an unauthenticated
# releases lookup returns 404.
go_tool() {
  local name=$1 module=$2 out rc
  echo "$name: installing latest with go"
  out=$(go install "$module@latest" 2>&1)
  rc=$?
  [ -n "$out" ] && printf '%s\n' "$out" >&2
  if [ "$rc" -ne 0 ]; then
    # cgo failures name the compiler rather than the missing package, and the
    # tool that needs one is not obvious from a wall of download lines.
    if printf '%s' "$out" | grep -qi 'cgo\|C compiler'; then
      if [ "$(uname -s)" = Darwin ]; then
        echo "$name: needs a C compiler; install the Xcode command line tools" >&2
      else
        echo "$name: needs a C compiler; sudo dnf install -y gcc" >&2
      fi
    fi
    echo "$name: install failed" >&2
    failed="$failed $name"
    return 0
  fi
}

if [ "${SKIP_POLYTOKEN:-0}" != "1" ]; then
  if ! have polytoken || [ "$update" -eq 1 ]; then
    echo "polytoken: installing ${PT_VERSION:-latest}"
    curl -fsS https://get.polytoken.dev |
      env PT_VERSION="${PT_VERSION:-latest}" PT_INSTALL_DIR="$HOME/.local/bin" bash ||
      { echo "polytoken: install failed" >&2; failed="$failed polytoken"; }
  else
    echo "polytoken: $(polytoken --version 2>/dev/null || echo present)"
  fi
fi

# Every Go-built tool, as "<name> <module-path>". Entry points differ: diderot's
# main package sits at its module root, so it has no /cmd segment.
#
# These are all installed with go rather than from Homebrew. The published casks
# work, but a cask is macOS-only and Linux has no Homebrew here, so go is the one
# path that is identical on both. Some then report "dev" instead of a version,
# because they are stamped with -X at release build time; that is expected and
# does not change which code is running, since @latest resolves the newest tag.
# roast and diderot read their version from module build info and stay accurate.
go_tools="
lnx github.com/bluesky-social/lnx/cmd/lnx
diderot github.com/bluesky-social/diderot
roast github.com/bluesky-social/roast/cmd/roast
gas github.com/bluesky-social/platform/cmd/gas
nbx github.com/bluesky-social/platform/cmd/nbx
slagctl github.com/bluesky-social/slagworks/cmd/slagctl
skipper github.com/bluesky-social/skipper/cmd/skipper
"

if have go; then
  # A here-string, not a pipe: a pipeline would run this loop in a subshell and
  # the `failed` list go_tool appends to would never reach the exit check below.
  while read -r name module; do
    [ -n "$name" ] || continue
    go_tool "$name" "$module"
  done <<< "$go_tools"
else
  echo "go-based tools skipped, needs go" >&2
fi

if [ -n "$failed" ]; then
  echo "install-tools.sh: failed:$failed" >&2
  exit 1
fi

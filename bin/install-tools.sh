#!/usr/bin/env bash
# Install tools that live outside Nix and dnf.
# Default: install only; anything already present is left alone, so a re-run is
# cheap. Pass --update to reinstall Go-built tools at their latest release.
# Either way, a *_VERSION variable pins that tool to a specific tag.
set -uo pipefail

update=0
for arg in "$@"; do
  case $arg in
    -u | --update) update=1 ;;
    -h | --help)
      sed -n '2,5p' "$0"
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

# Only lnx is private; the rest of the bluesky-social modules are public.
# bin/install-tools.sh inherits GOPRIVATE from the session, but set it here too so
# the script works when invoked from a context that never sourced the session
# environment. The pattern is broader than necessary on purpose, so a new private
# module does not silently break.
: "${GOPRIVATE:=github.com/bluesky-social/*}"
export GOPRIVATE

failed=

# go_tool <name> <module-path>
# @latest resolves the newest tag without an API call, which matters because the
# repos are private and an unauthenticated releases lookup returns 404.
go_tool() {
  local name=$1 module=$2 want=latest out rc
  [ -n "${3:-}" ] && want=$3
  if have "$name" && [ "$update" -eq 0 ] && [ "$want" = latest ]; then
    echo "$name: $("$name" --version 2>/dev/null | head -1 || echo present)"
    return 0
  fi
  echo "$name: installing ${want} with go"
  out=$(go install "$module@$want" 2>&1)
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

# lnx and diderot are Go releases. The internal brew tap lnx used to come from is
# not published, so a cask path would only fail.
if [ "${SKIP_LNX:-0}" != "1" ]; then
  if have go; then
    go_tool lnx github.com/bluesky-social/lnx/cmd/lnx "${LNX_VERSION:-}"
  else
    echo "lnx: skipped, needs go" >&2
  fi
fi

if [ "${SKIP_DIDEROT:-0}" != "1" ]; then
  if have go; then
    # No /cmd path: main.go sits at the module root.
    go_tool diderot github.com/bluesky-social/diderot "${DIDEROT_VERSION:-}"
  else
    echo "diderot: skipped, needs go" >&2
  fi
fi

# roast is a Go release like lnx and diderot, so this script owns installing and
# updating it on every platform instead of splitting between brew and go.
if [ "${SKIP_ROAST:-0}" != "1" ]; then
  if have go; then
    go_tool roast github.com/bluesky-social/roast/cmd/roast "${ROAST_VERSION:-}"
  else
    echo "roast: skipped, needs go" >&2
  fi
fi

if [ -n "$failed" ]; then
  echo "install-tools.sh: failed:$failed" >&2
  exit 1
fi

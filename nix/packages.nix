# Everything installed by Nix. Add a name, then: home-manager switch --flake ~/dotfiles#laptop
# Find names with: nix search nixpkgs <name>
# fzf, starship and zoxide are installed via nix/zsh.nix (programs.*).
{pkgs, ...}: let
  ntnVersion = "0.23.28";
  ntn = pkgs.stdenvNoCC.mkDerivation {
    pname = "ntn";
    version = ntnVersion;
    src = pkgs.fetchurl {
      url = "https://ntn.dev/releases/v${ntnVersion}/ntn-${
        if pkgs.stdenv.isDarwin
        then
          if pkgs.stdenv.isAarch64
          then "aarch64-apple-darwin"
          else "x86_64-apple-darwin"
        else "x86_64-unknown-linux-musl"
      }.tar.gz";
      hash =
        if pkgs.stdenv.isDarwin
        then
          if pkgs.stdenv.isAarch64
          then "sha256-l1XK+f6qqiYrANqE2U0FcaHn3VVMjFMZLAw5454MZkM="
          else "sha256-Ed6euf0o4El9sNBenDWMQ8z8PZCVk65WV10yi7gPVHE="
        else "sha256-y73AMRe3hsMeHJJE+I1TWL7y+QkW/s2cLgYDre8C+2Q=";
    };
    sourceRoot = "ntn-${
      if pkgs.stdenv.isDarwin
      then
        if pkgs.stdenv.isAarch64
        then "aarch64-apple-darwin"
        else "x86_64-apple-darwin"
      else "x86_64-unknown-linux-musl"
    }";
    installPhase = ''
      install -Dm755 ntn $out/bin/ntn
    '';
    meta.mainProgram = "ntn";
  };

  # Go 1.27.5. nixpkgs still packages 1.27.4, and roast needs .5, so the source
  # is overridden to the upstream tarball until nixpkgs catches up. Delete this
  # once `nix eval` reports go_1_27 at 1.27.5 or newer; it is a patch bump, and
  # the only thing that changes is the version string and the tarball hash.
  #
  # The hash is the platform-independent .src.tar.gz, which is what the nixpkgs
  # derivation fetches too, so one hash covers every platform. Refetch it if the
  # version above changes: nix store prefetch-file --json --hash-type sha256 \
  #   https://go.dev/dl/go1.27.5.src.tar.gz
  go_1_27_5 = pkgs.go_1_27.overrideAttrs (_: {
    version = "1.27.5";
    src = pkgs.fetchurl {
      url = "https://go.dev/dl/go1.27.5.src.tar.gz";
      hash = "sha256-cri6xmlmaxpycG8HA7q/iTbzFhg6/UzcR5rbKlmzR3k=";
    };
  });
in {
  home.packages = with pkgs; [
    # core CLI
    bat
    btop
    curl
    dust
    fastfetch
    gh
    git
    git-lfs
    glow
    gcx # Grafana Cloud CLI
    jq
    just
    lazygit
    lnav
    neovim
    pv
    ranger
    rclone
    ripgrep
    _7zz
    tmux
    websocat
    wget
    zellij

    # languages / dev
    go_1_27_5 # Go 1.27.5; nixpkgs has 1.27.4, see the override above
    pipx
    uv # Python package and project manager
    postgresql # psql (replaces brew libpq/postgresql@18)
    fnm # Node version manager (nvm replacement, reads .nvmrc), set up in zsh.nix
    bun
    ntn

    # harnesses / agents
    codex
    # opencode # not in use; config kept in opencode/
    nur.repos.charmbracelet.crush # Charm's recommended NUR Nix source
    tuicr # TUI code review
    herdr # terminal runtime for coding agents
    worktrunk # wt: git worktrees
    gcx

    # cloud / k8s: kubectl and friends live in ops.nix

    # remote shells
    mosh
    rsync

  ];
}

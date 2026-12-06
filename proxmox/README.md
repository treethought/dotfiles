# Proxmox

Three scripts: one builds the VM on the node, one configures the guest inside, one re-applies the
committed config to a guest that already exists.

| Script | Runs on | Does |
| --- | --- | --- |
| `create-devbox.sh` | the node, as root | downloads the Fedora cloud image, checks it, creates the VM, imports the disk, attaches cloud-init, starts it, then pipes the bootstrap into the guest over SSH |
| `bootstrap-devbox.sh` | inside the guest, as your user | installs Nix, clones the repo, applies the Home Manager target, links the configs, joins the tailnet |
| `update-devbox.sh` | anywhere with ssh to the guest | answers the first-run questions "no" and re-runs the bootstrap, so a change lands without going through the prompts |
| `destroy-devbox.sh` | anywhere with ssh to the node | logs the guest out of the tailnet, optionally deletes its key from GitHub, then destroys the VM and its disks |

## Whole flow

```sh
./proxmox/create-devbox.sh [name] [vmid]
```

The name defaults to `devbox` and the vmid to the next one above the highest in use. `NODE`
names a host with root SSH access and defaults to `root@pve`, so this works from the laptop; on a
node it is ignored and everything runs locally. The script streams itself to that node, reads the
guest address back from it, then runs `bootstrap-devbox.sh` against the guest through the node as
an SSH jump host. Only the node needs to be reachable from where you start; the questions are still
asked locally, and the guest can join Tailscale during bootstrap.

When it finishes it prints how to reach the guest:

```
connect:
  ssh -J root@pve treethought@192.168.86.53
  ssh treethought@devbox3
```

The tailnet form appears only once MagicDNS resolves it, so a run with `SETUP_TAILSCALE=0` shows
the address alone.

## Rex on a guest

The guest runs a Rex server, and that server carries **its own** Tailscale node on top of the
host's. The two are independent: Rex's node lives inside the server process, needs no `tailscaled`
or `tailscale0` interface, and authenticates with a saved login of its own. So the Mac reaches Rex
over the tailnet even when both the Mac and the guest are signed in to a different Tailscale
account than the one that enrolled Rex's node.

The node is named `<guest>-rex` (`devbox-rex`), the same convention Rex.app uses for its own node,
so several guests each get a distinct name instead of colliding on the default `rex`. `nix/headless.nix`
writes `hostname = "%H-rex"`, and systemd expands `%H` to the guest's short hostname, so the name
follows whatever `create-devbox.sh` names the guest.

Enrollment needs no key and no pre-approval. Bootstrap runs it at the end of the run: on an
unenrolled guest it calls `rex server tailscale login` and prints the sign-in link, which comes back
over the same connection, so nothing needs a second ssh. It asks nothing, because `--remote` streams
the script with `bash -s` and the guest has no terminal; the command only requests a link and returns
at once, and a re-run prints a fresh one if the first expired. Enrollment happens once, because the
node keeps its identity. The address is `https://<guest>-rex.<tailnet>.ts.net`, added in Rex.app
through **Add Remote Host…** or with `rex hosts add`.

Do not check that name from the guest itself. A node cannot resolve its own MagicDNS name when it
is served in userspace: `getent hosts <guest>-rex.<tailnet>.ts.net` fails on the guest that serves
it, while `tailscale ping <guest>-rex` succeeds and the HTTPS endpoint answers. Use another machine
on the tailnet, or an IP-pinned request, to test it.

## Updating a guest

```sh
./proxmox/update-devbox.sh                    # the guest named devbox
./proxmox/update-devbox.sh devbox2
./proxmox/update-devbox.sh devbox2 --agents --secrets
```

It runs the bootstrap with every first-run step answered "no", so nothing is asked and only the
steps that are always needed run: pull, `home-manager switch`, `install.sh`, `bin/install-tools.sh`.

The guest can be named three ways:

| Form | Example | How it is found |
| --- | --- | --- |
| tailnet name | `devbox` | MagicDNS, so it resolves from anywhere on the tailnet |
| LAN address | `192.168.86.53` | used as given |
| VM id | `101` | `qm list` on `NODE`, then the address from the guest agent |

A name that does not resolve, or a guest that never joined the tailnet, is looked up on `NODE`
(`root@pve` by default) and its address read from the guest agent there. A bare number is always
read as a VM id, since `getent` would otherwise treat it as the address `0.0.0.<n>`. The updater
tries the guest directly first and falls back to `NODE` as an SSH jump host, so LAN-only guests can
still be updated from elsewhere on the tailnet.

Before touching the guest it checks that ssh works, and warns when this checkout has commits that
are not pushed or files that are not committed: the guest pulls from GitHub, so neither would
arrive. `--push` pushes this branch first, which is the one-command version of that.

The flags turn individual first-run steps back on: `--key`, `--gh` (needs `--key`), `--tailnet`,
`--secrets`, `--agents`, `--repos`, `--git`, `--dnf`, `--obsidian`. `TARGET` picks the Home Manager
target (default `devbox`).

What runs, in order: wait for cloud-init, ensure git/curl/Nix, `git clone` or `git pull --ff-only`,
`home-manager switch --flake .#devbox`, `./install.sh`, `bin/install-tools.sh`, then the optional
steps.

The guest's Fedora packages are separate, and only move with `--dnf` (or `SETUP_DNF=1`), which runs
`dnf upgrade --refresh --assumeyes` inside the guest and reports whether a reboot is wanted. Without
it, provisioning never touches the package set, which is why the image is created with
`CIUPGRADE=0`: no upgrade on first boot, no dnf lock to wait on. To do it by hand instead:

```sh
ssh devbox 'sudo dnf upgrade --refresh'
```

## Running them separately

```sh
BOOTSTRAP=0 ./proxmox/create-devbox.sh             # VM only
./proxmox/bootstrap-devbox.sh --remote <guest-ip> # configure an existing guest
```

Re-running the bootstrap is also how a guest is updated, but it asks the first-run questions
again; `update-devbox.sh` is the same path with those answers supplied. `--remote` takes anything
ssh can reach, so a tailnet name works as well as an address. Set `JUMP_HOST=root@pve` when the
address is only reachable from the node; `update-devbox.sh` discovers that fallback automatically.

## Destroying a guest

```sh
./proxmox/destroy-devbox.sh devbox2
./proxmox/destroy-devbox.sh 202
```

The cleanup runs before the VM goes away, because it needs the guest alive: `tailscale logout`,
`rex server tailscale logout` and `ob sync-unlink` inside the guest, then `qm destroy --purge`, which
also drops the VM from backup jobs and replication. The cleanup steps run without asking;
`SETUP_TAILSCALE=0` and `SETUP_OBSIDIAN=0` skip them. Unlinking only matters if the disks survive (a
stopped VM, or a backup taken first), and the device stays in Obsidian's version history either way.

Both tailnet devices need removing from the admin console afterwards. `tailscale logout` and
`rex server tailscale logout` revoke the node keys, but a device stays registered as offline and the
CLI has no verb to delete it, so the name is only free once it is removed there. `create-devbox.sh`
checks both `<guest>` and `<guest>-rex` and refuses to reuse a name while either is still present.

The guest's entry is also dropped from `~/.ssh/known_hosts` on the machine that runs the script: the
address is handed out again, and a rebuilt guest has a new host key, so the old entry only produces
a mismatch warning. `ssh-keygen` keeps the previous file as `known_hosts.old`.

The one question is whether to delete the guest's SSH key from GitHub, which defaults to no because
it reaches into the account rather than the guest. `SETUP_GH=1` deletes it without asking,
`SETUP_GH=0` skips it, and `YES=1` confirms both the destroy and the key deletion.

Deleting the GitHub key needs the public-key scope, which `gh auth login` does not request by
default: `gh auth refresh -s admin:public_key`. Without it the script says so and leaves the key
alone, so you can remove it in the web UI.

## Options

`create-devbox.sh`: `VMID` (201), `NAME` (devbox), `IP` (default DHCP), `MEMORY` (8192),
`CORES` (4), `DISK` (48G), `STORE` (local-lvm), `BRIDGE` (vmbr0), `RELEASE`/`BUILD` (Fedora
version), `CIUSER`, `SSHKEYS`, `BOOTSTRAP` (0 to stop after the VM).

`bootstrap-devbox.sh`: `TARGET` (devbox), `REPO`, `DIR`, `JUMP_HOST` (optional SSH jump host),
`TS_AUTHKEY` (skip the browser login),
`SSH_KEY` (path on the machine running the script to an existing private key, also offered
as the prompt's default; its public half is derived or copied alongside), and `SETUP_KEY`,
`SETUP_TAILSCALE`, `SETUP_GH`, `SETUP_SECRETS`, `SETUP_AWS`, `SETUP_AGENTS`, `SETUP_REPOS`,
`SETUP_GIT`, `SETUP_OBSIDIAN`, each `1` or `0` to answer a question without asking, plus
`SECRETS_FILE`, `AWS_DIR`, `AGENTS_DIR`, `AGENTS_MD`, `REPOS_FILE`, `REPO_HOME`, `GIT_NAME`, `GIT_EMAIL`, and
`GIT_LOCAL_FILE` to point at different paths or values.

The optional steps are questions: SSH private key (a path, with Tab completion when run from a
terminal; empty generates one; `skip` for none), install Tailscale and join the tailnet
(default yes), copy `private/secrets.zsh` to the guest (default no), copy `private/aws` to
`~/.aws` (default no, asked only when the directory exists), clone the repositories listed in
`private/repos.txt` (default yes, asked only when the file has entries), set the git
author (default yes, taken from the private git config), register the key with GitHub via gh
(default no). They are asked before any work starts, on whichever machine
runs the script, and the answers are handed to the guest as variables, so `--remote` needs no
terminal there. Without a terminal the defaults apply.

Subnet and gateway come from the node itself, so nothing here carries a site-specific address.

## AWS configuration

`private/aws` is the ignored source for a guest's `~/.aws` directory. Keeping it there makes the
copy explicit and keeps credentials out of Git. A first bootstrap asks before copying it; for an
existing guest, run `update-devbox.sh devbox --aws`. The copy merges config and credentials into
`~/.aws` with private permissions, excludes machine-bound CLI and SSO caches, and does not delete
files that only exist on the guest. Run `aws sso login` on the guest when a profile needs SSO.

## Extra repositories

`private/repos.txt` is an ignored file listing repositories to clone on a guest, one
`owner/name` per line; blank lines and `#` comments are ignored. A `dir <path>` line sets the
directory for the lines below it, and a repository without one goes to `REPO_HOME/<name>`, which
defaults to `~/projects`.

```
dir ~/bsky
bluesky-social/indigo

dir ~/projects
treethought/dotfiles
```

A line may still name its own directory, which wins over the group: `owner/name ~/somewhere`.

It lives in `private/` because it names private repositories, and the public repo should not
carry that. The bootstrap copies it to the guest when it answers the question yes, and
`update-devbox.sh --repos` clones anything missing. An existing checkout is never pulled or
modified, and a repository that will not clone is reported without stopping the run. Cloning
tries `gh` first, so `gh auth login` on the guest is what makes a private repository work;
otherwise it falls back to https and ssh.

## Git over SSH from a guest

GitHub does not allow anonymous SSH, so the bootstrap clones over https and then sorts out a key:
it copies `SSH_KEY` if you set one, otherwise generates an Ed25519 key on the guest. Registering
that key is opt-in, since `gh` needs an authenticated account; with `SETUP_GH=1` (or answering
yes) it runs `gh ssh-key add` and, on success, points the remote at SSH. Registration needs an
interactive `gh auth login` on the guest; without it the script prints the key and the command
to add it:

```sh
git -C ~/dotfiles remote set-url origin git@github.com:treethought/dotfiles.git
```

The URL rewrite that sends https GitHub URLs over SSH is machine-local (in
`git/gitconfig.local.private`), so a guest without a key cannot be broken by it.

Details, host facts, and the backup/open items live in `docs/proxmox.md`.

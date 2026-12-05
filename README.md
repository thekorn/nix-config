# config using nix and flake

This is the multi-machine configuration for my Darwin (macOS) and Linux systems, managed via Nix Flakes, nix-darwin, and home-manager.

## Prerequisites

- **Git**: Required to clone this repository.
- **Homebrew** (Darwin only): Used for managing some macOS applications.

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

- **Nix**: Install [Lix](https://lix.systems), which enables flakes. nix-darwin manages it after the first switch.

```bash
curl -sSf -L https://install.lix.systems/lix | sh -s -- install
```

## Setup

1. Clone this repository into `~/.config/nix`:

```bash
git clone https://github.com/thekorn/nix-config.git ~/.config/nix
cd ~/.config/nix
```

2. Apply the configuration for your host:

### Darwin (macOS)

For a first-time installation:

```bash
nix run nix-darwin -- switch --flake .#<hostname>
```

For subsequent updates:

```bash
darwin-rebuild switch --flake .#<hostname>
```

### Linux (NixOS)

```bash
sudo nixos-rebuild switch --flake .#<hostname>
```

To deploy a Linux host remotely from another machine on the network:

```bash
nix run .#deploy-thekorn-server
nix run .#deploy-thekorn-vm
nix run .#deploy-thekorn-vm-desktop
```

This connects to the matching `thekorn@<hostname>`, builds on the target, and activates the matching NixOS configuration there.

## Available Hosts

### Darwin

- `thekorn-macbook` (Personal MacBook)
- `thekorn-studio` (Personal Mac Studio)
- `M-G19X71XW4W` (Work Laptop, user: `d438477`)

### Linux

- `thekorn-server` (Main server)
- `thekorn-vm` (VM)
- `thekorn-vm-desktop` (Desktop VM)

### Runner VM on thekorn-server

The server runs GitHub Actions jobs in a NixOS QEMU/KVM guest managed with
`microvm.nix`:

| VM / host systemd unit | Runner | SSH port on host loopback |
| --- | --- | --- |
| `microvm@github-runner` | GitHub Actions: `thekorn-server-bunte-app` | 2221 |

The guest has 4 vCPUs, 8 GiB RAM and a persistent 64 GiB root disk at
`/srv/ci/microvms/github-runner/root.img`, on the dedicated CI drive. Resource
defaults live in `hosts/linux/shared/runner-vms/base.nix`; changing the
configured disk size does not resize an existing disk.

Import `hosts/linux/shared/runner-vms.nix` to enable the runner VM:

```nix
custom.runnerVMs.github = {
  enable = true;
  hostName = "my-github-runner";
  sshPort = 2221; # Optional.
};
```

Configure GitHub registrations through
`microvm.vms.github-runner.config.services.github-runners`, as shown in
`hosts/linux/configurations/thekorn-server/runner-vms.nix`. Guest overrides such
as `microvm.vms.github-runner.config.microvm.mem = lib.mkForce 16384` use the
standard microVM options. Nested KVM settings remain host-specific.

The guest uses outbound QEMU user-mode NAT, key-only SSH and the same authorized
key as the host. There are no host filesystem shares, and the guest has its own
writable Nix store. The guest user `thekorn` has passwordless sudo **inside the
guest only**. NAT is not an outbound security policy: jobs can still reach the
host and LAN.

Connect through the server from your workstation:

```bash
ssh -J thekorn@thekorn-server.home -p 2221 thekorn@127.0.0.1
```

Install a fresh registration token for `thekorn/bunte-app` (tokens expire after
one hour) in the guest; the runner service is skipped until the file exists:

```bash
ssh -J thekorn@thekorn-server.home -p 2221 thekorn@127.0.0.1 \
  'sudo install -d -m 0700 /var/lib/github-runner-secrets && sudo sh -c "umask 077; cat > /var/lib/github-runner-secrets/bunte-app.token"' \
  < /path/to/fresh-registration-token
```

#### Operations and verification

Host rebuilds update the guest system and restart the guest when its
configuration changed. Drain jobs first: this is not a job-aware restart. The
root disk survives rebuilds, restarts and host reboots.

On the host, inspect `systemctl status microvm@github-runner` and
`journalctl -u microvm@github-runner`. In the guest, inspect
`systemctl status github-runner-bunte-app`, check that `/dev/kvm` exists, then
run a real Android emulator workflow to verify nested acceleration. Verify
`cat /sys/module/kvm_amd/parameters/nested` reports `1` or `Y` on the host.
Neither VM boot nor nested KVM can be tested in an Amp orb without `/dev/kvm`.

## Global Flutter toolbox

Home Manager provides `~/.config/devenvs/flutter` on every user profile. From
any Flutter app directory, run:

```zsh
dv-flutter                 # Enter an interactive Zsh with Flutter, Dart and FVM
dv-flutter flutter doctor  # Or run one command without staying in the shell
exit                       # Leave the interactive toolbox
```

Both Oh My Posh themes show `devenv:flutter` while the toolbox is active.
There is no auto-activation and no need for app-local devenv configuration.
The shortcut keeps `.devenv/` and `devenv.lock` under
`~/.local/state/devenvs/flutter` (Home Manager's `xdg.stateHome`) and returns to
the app directory inside the activated environment. No devenv files are created
in the app directory. `DEVENV_ROOT` points to the global state directory, so
this toolbox is intended for packages, not project-relative tasks or services.
Flutter includes its matching Dart SDK; use `fvm flutter` / `fvm dart` for an
app's FVM-selected SDK. Existing SDKs in `~/.local/state/fvm` are preserved.
Android Studio, Xcode and their platform SDKs remain separately configured.

Edit `home/shared/devenvs/definitions/flutter.nix` to change the toolbox.
Its nixpkgs revision follows this repository's `flake.lock`. Rebuild the host
after configuration changes. To omit the environment and shortcut on a host,
set `custom.flutterDevenv.enable = false` in its Home Manager configuration.
Flutter, FVM and CocoaPods are also installed in the normal macOS user profile, while the
`dv-flutter` toolbox remains available for an isolated development shell.

## Global CTF toolbox

Run `dv-ctf` from any project directory to enter the CTF environment, or use
`dv-ctf <command>` to run a single command. It includes fnm, mongosh, the Docker
CLI, Node.js, awscli2, mkcert, mongodb-tools, jq, `@microsoft/rush@5.166.0`,
`pnpm@10.27.0`, and pm2. Docker requires an existing daemon (for example,
Docker Desktop on macOS).

Like the Flutter toolbox, it keeps devenv state outside the project, under
`~/.local/state/devenvs/ctf`. The Node tools are installed there on first entry
(requiring npm registry access) and reused on subsequent entries. pm2 is
unpinned and resolves to the current version at installation time. fnm is
initialized for manual Node version selection with `fnm use`.

Edit `home/shared/devenvs/definitions/ctf.nix` to change the toolbox and rebuild
the host to activate it. Set `custom.ctfDevenv.enable = false` in a host's Home
Manager configuration to omit it.

## Maintenance

- **Format code**: `nix fmt .`
- **Update inputs**: `nix flake update`

## Reference

- [nix-darwin manual](https://daiderd.com/nix-darwin/manual/index.html)
- [home-manager options](https://nix-community.github.io/home-manager/options.html)
- [Architecture details](./docs/architecture.md)

## TODO:

- Idea: move git commit hooks handling to lefthook https://lefthook.dev

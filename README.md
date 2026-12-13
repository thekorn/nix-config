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
nix run .#deploy-thekorn-server-2
nix run .#deploy-thekorn-vm
nix run .#deploy-thekorn-vm-desktop
nix run .#deploy-thekorn-mini
```

This connects to the matching `thekorn@<hostname>`, builds on the target, and activates the matching NixOS configuration there.

## Available Hosts

### Darwin

- `thekorn-macbook` (Personal MacBook)
- `thekorn-studio` (Personal Mac Studio)
- `thekorn-mini` (Mac mini, iOS build host of the homelab)
- `M-G19X71XW4W` (Work Laptop, user: `d438477`)

### Linux

- `thekorn-server` (Main server)
- `thekorn-server-2` (Runner server with opening hours; not installed yet)
- `thekorn-vm` (VM)
- `thekorn-vm-desktop` (Desktop VM)

### Secrets on thekorn-server

opnix reads the server's secrets from the 1Password vault `thekorn-server` with
a read-only service account that sees only that vault. Its token goes to
`/etc/opnix-token` (root-only), passed once to nixos-anywhere with
`--extra-files`. The vault needs these items:

| Item / field | Used by |
| --- | --- |
| `tailscale-oauth/credential` | System Tailscale node and Caddy's nodes (OAuth client secret allowed to use `tag:server` and `tag:web`) |
| `rex-tailscale-auth-key/credential` | rex's own node, `thekorn-server-rex` |
| `github-runner-pat-<repo>/credential` | Runner registration, one PAT per repository |
| `atticd/jwt-secret-base64` | Attic's token signing key (`openssl genrsa -traditional 4096 \| base64 -w0`) |
| `grafana/secret-key` | Grafana's secret key |
| `healthchecks-thekorn-server/ping-url` | The 5-minute healthchecks.io heartbeat |
| `pushover/user-key`, `pushover/app-token` | Alertmanager's Pushover notifications |
| `grafana-github-token/credential` | Grafana's GitHub data source and Glance's GitHub Actions widget (fine-grained, read-only: Actions and Metadata on the app repositories) |
| `glance-tailscale-api-key/credential` | Glance's Tailscale widget (API key; expires after 90 days at most) |
| `glance-synology/username`, `glance-synology/password` | Glance's NAS widget (a DSM account; no `"` or `\` in the password, Glance pastes it into its YAML) |
| `glance-unifi/host`, `glance-unifi/credential` | Glance's UniFi widget (console IP and local API key from Control Plane → Integrations) |
| `glance-healthchecks/credential` | Glance's healthchecks.io widget (read-only API key of the project) |

Rotate a secret in 1Password, then redeploy or run
`systemctl restart opnix-secrets` on the server.

The service account token itself lives in the personal vault, at
`op://Personal/thekorn-server service account/credential`. To reinstall the
server from scratch (this wipes all three drives; root needs your SSH key):

```bash
tmp=$(mktemp -d) && install -d -m 755 "$tmp/etc"
op read "op://Personal/thekorn-server service account/credential" > "$tmp/etc/opnix-token"
chmod 600 "$tmp/etc/opnix-token"
nix run github:nix-community/nixos-anywhere -- \
  --flake github:thekorn/nix-config#thekorn-server \
  --extra-files "$tmp" --chown /etc/opnix-token 0:0 \
  --build-on remote --target-host root@thekorn-server.home
```

### Web services on thekorn-server

Everything is reachable only on the tailnet (`tail07da8f.ts.net`):

| URL | What |
| --- | --- |
| `https://lab.tail07da8f.ts.net` | Glance landing page: services, both hosts, server stats |
| `https://grafana.tail07da8f.ts.net` | Grafana, signed in with your Tailscale identity: host, CI and Attic dashboards |
| `https://thekorn-server.tail07da8f.ts.net` | Attic binary cache (`home`, `ci`), via `tailscale serve` |

After a reinstall, create the Attic caches on the server and put the `home`
cache's new public key into `hosts/shared/attic-cache.nix`. Attic accepts only
the tailnet name, not `127.0.0.1`. Both caches are public: Attic is reachable
only on the tailnet and from the runner VM, and Nix substitutes through the
daemon without a token. Pushing still needs one.

```bash
admin=$(sudo atticd-atticadm make-token --sub thekorn-admin --validity '10y' \
  --pull '*' --push '*' --create-cache '*' --configure-cache '*' \
  --configure-cache-retention '*' --destroy-cache '*' --delete '*')
attic login local https://thekorn-server.tail07da8f.ts.net "$admin"
attic cache create local:home && attic cache configure local:home --public
attic cache create local:ci && attic cache configure local:ci --public --retention-period '14 days'
attic cache info local:home
```

Caddy with the caddy-tailscale plugin runs one tailnet node per web service
(`tag:web`), enrolled with the same OAuth client secret as the system node.
Add a service in `hosts/linux/configurations/thekorn-server/web.nix`; it gets a
Caddy site and a landing page tile. Turn on MagicDNS and HTTPS certificates in
the tailnet.

The OAuth client needs the `auth_keys` scope with the tags `tag:server` and
`tag:web`. An OAuth client acts as its tags, so the tags must also own
themselves in the tailnet policy; with only `autogroup:admin` as owner, key
creation fails with "requested tags [tag:server] are invalid or not permitted":

```json
"tagOwners": {
  "tag:server": ["autogroup:admin", "tag:server"],
  "tag:web":    ["autogroup:admin", "tag:server"]
},
```

Prometheus alerts go through Alertmanager to Pushover. Critical alerts (Attic or runner VM
down, disk over 90 %, a runner inactive for 30 minutes, an NVMe SMART warning)
use priority 1; the rest use priority 0. Each runner's job hooks write per-slot
metrics (busy, job count, job time) to `/var/lib/ci-metrics` in the runner VM;
workflow results come from Grafana's GitHub data source.

Attic has no metrics endpoint. Every minute `attic-metrics.service` probes
`/home/nix-cache-info` on loopback and on the tailnet name, reads Attic's
SQLite database (paths, sizes, uploads and downloads per cache) and writes
`/var/lib/attic-metrics/attic.prom` for node_exporter. Grafana's "Attic"
dashboard shows them. `AtticDown` (critical) fires when atticd stops answering
on loopback; `AtticTailnetDown` (warning) when only `tailscale serve` fails.

### Runner VM on thekorn-server

The server runs GitHub Actions jobs in a NixOS QEMU/KVM guest managed with
`microvm.nix` (`microvm@github-runner`, SSH on host loopback port 2221). It has
24 vCPUs and 64 GiB RAM. Its disks live on the CI drive under
`/srv/ci/microvms/github-runner/`: a 256 GiB root disk (including the guest's
writable Nix store) and a 1.5 TiB cache disk at `/var/cache/ci` (Docker data and
per-repository caches such as Gradle). Both are sparse.

Runners are listed per repository in
`hosts/linux/shared/github-runners/runners.nix`, per host:

| Repository | Slots | Extras |
| --- | --- | --- |
| `bunte-app` | 2 | `/dev/kvm` for the Android emulator |
| `mini-fever` | 1 | Linux `devenv test` with the guest's Nix store |
| `the-news-portal` | 2 | `/dev/kvm`, Docker |
| `whatif` | 3 | Docker |

Each slot is an ephemeral runner named `thekorn-server-<repo>-<n>` with the
labels `self-hosted`, `Linux`, `X64`, `nixos`, `thekorn-server` and `homelab`.
`homelab` is on thekorn-server-2's runners too, so a job with
`runs-on: [self-hosted, homelab]` runs on whichever host has a free slot. A
repository's runners run as their own user (`ci-<repo>`) and share one memory
cap (`ci-runners.slice`). A runner on a personal account serves only its own
repository, so adding a repository means one more entry and one more PAT.

Each repository needs a fine-grained PAT with "Administration: read & write" on
that repository only, stored in 1Password as
`op://thekorn-server/github-runner-pat-<repo>/credential`. opnix writes the PATs
to `/var/lib/runner-secrets/` on the host, which the guest mounts read-only;
the runner services hide the file from jobs. A runner is skipped until its PAT
exists.

The guest uses outbound QEMU user-mode NAT, key-only SSH and the same authorized
key as the host. The secrets directory is its only host share. The guest user
`thekorn` has passwordless sudo **inside the guest only**. NAT is not an
outbound security policy: jobs can still reach the host and LAN, and jobs with
Docker access are root in the guest.

Connect through the server from your workstation:

```bash
ssh -J thekorn@thekorn-server.tail07da8f.ts.net -p 2221 thekorn@127.0.0.1
```

#### Operations and verification

Host rebuilds update the guest system and restart the guest when its
configuration changed. Drain jobs first: this is not a job-aware restart. The
root disk survives rebuilds, restarts and host reboots.

On the host, inspect `systemctl status microvm@github-runner` and
`journalctl -u microvm@github-runner`. In the guest, inspect
`systemctl status 'github-runner-*'`, check that `/dev/kvm` exists, then
run a real Android emulator workflow to verify nested acceleration. Verify
`cat /sys/module/kvm_amd/parameters/nested` reports `1` or `Y` on the host.
Neither VM boot nor nested KVM can be tested in an Amp orb without `/dev/kvm`.

### thekorn-server-2

A second runner host with **opening hours**. It runs the same runner VM as
thekorn-server (`hosts/linux/shared/github-runners`) and only exporters;
thekorn-server's Prometheus scrapes it over the tailnet, so it shows up on the
Grafana dashboards (Node Exporter Full, CI, Attic), in the Alertmanager alerts
and on the Glance landing page. Its runner VM reaches Attic through a proxy on
the host's `127.0.0.1:8080`.

**Opening hours** (Europe/Berlin), set in `hosts/linux/thekorn-server-2.nix`:
Monday to Friday 08:00–20:00, Saturday and Sunday 09:00–22:00, with at most
15 minutes of overtime. The VM keeps running; timers inside it open and close
the runners:

- At closing time, 15 minutes before the end (19:45 and 21:45), idle runners
  stop at once. A runner in the middle of a job finishes it and then stays
  down (`ExecCondition` on a flag in `/run`). Jobs still running 30 minutes
  after closing (`drainMinutes`), at 20:15 and 22:15, are stopped, which
  cancels them on GitHub.
- At opening time, all runners start.
- When the VM boots, it opens or closes the runners for the current time, so
  a restart at night stays closed.
- Closed runners show as offline on GitHub. Jobs that need them wait in
  GitHub's queue (up to 24 hours) until the next opening; jobs with
  `runs-on: [self-hosted, homelab]` go to thekorn-server instead.
- `ci_runners_open` (1/0) is on the CI dashboard, and the runner-offline alerts
  ignore closed runners.

Check the state in the guest with `systemctl list-timers 'github-runners-*'`,
`journalctl -u github-runners-close` and `ls /run/github-runners-closed`.

**Hardware**: Intel, 12 threads, 62 GiB RAM. The runner VM gets 10 vCPUs and
52 GiB (runners capped at 42/46 GiB), the host keeps the rest. The system
goes on the Samsung 960 EVO 250 GB NVMe (`nvme0n1`); the two SATA SSDs,
840 EVO 250 GB (`sda`) and 850 PRO 256 GB (`sdb`), form one btrfs filesystem
on `/srv/ci` for the runner VM (data striped, metadata mirrored, about
465 GiB; it is all rebuildable, so either drive failing only costs the CI
caches). The VM's sparse disks are capped at 128 GiB root and 320 GiB cache
to fit. `disko.nix` names the drives by `/dev/disk/by-id`.

The hardware configuration is a placeholder until the install generates it.
The slots in `hosts/linux/shared/github-runners/runners.nix` (bunte-app 1,
the-news-portal 1, whatif 2) are a default.

**Before the install**:

1. In 1Password, make the vault `thekorn-server-2` and a read-only service
   account that sees only it; store its token as
   `op://Personal/thekorn-server-2 service account/credential`. The vault
   needs:

   | Item / field | Used by |
   | --- | --- |
   | `tailscale-oauth/credential` | System Tailscale node `thekorn-server-2` (`tag:server`); the same OAuth client secret as thekorn-server works |
   | `rex-tailscale-auth-key/credential` | rex's node, `thekorn-server-2-rex` (one-off, untagged auth key) |
   | `github-runner-pat-<repo>/credential` | Runner registration; the same per-repository PATs as thekorn-server work |
   | `healthchecks-thekorn-server-2/ping-url` | A new healthchecks.io check (5-minute period) with Pushover |

2. Tailscale: delete any leftover `thekorn-server-2` machine (the retired
   server), or the new node becomes `thekorn-server-3`.
3. The machine runs a NixOS on the NVMe; nixos-anywhere replaces it. Make
   sure root accepts your SSH key there (copy thekorn's key from
   `/etc/ssh/authorized_keys.d/thekorn` to `/root/.ssh/authorized_keys`,
   `PermitRootLogin prohibit-password`), and note its IP.
4. If drives change, update `disko.nix` from `ls -l /dev/disk/by-id` (whole
   disks, not `-partN`; never `sdX` names, they can change between boots).
   Android emulators need VT-x enabled in the firmware: `grep -c vmx
   /proc/cpuinfo` must not print 0.

**Install** in three steps from a checkout of this branch (the hardware
configuration is written into the checkout; commit it afterwards).

First, switch the running system into the NixOS installer in RAM (kexec).
This ends the running system:

```bash
nix run github:nix-community/nixos-anywhere -- \
  --flake .#thekorn-server-2 --phases kexec \
  --target-host root@<ip>
```

Then wipe the three drives from the installer (`ssh root@<ip>`; check the
names with `lsblk` first). This is required: `sda` and `sdb` still carry
Windows partitions whose 100 MB EFI partition starts where the new CI
partition starts, and disko skips formatting a partition when it finds an
old signature there. If `blkdiscard` fails on a SATA SSD, run `wipefs -a` on
each of its partitions and then on the disk.

```bash
blkdiscard -f /dev/nvme0n1 && blkdiscard -f /dev/sda && blkdiscard -f /dev/sdb
```

Finally, partition and install:

```bash
tmp=$(mktemp -d) && install -d -m 755 "$tmp/etc"
op read "op://Personal/thekorn-server-2 service account/credential" > "$tmp/etc/opnix-token"
chmod 600 "$tmp/etc/opnix-token"
nix run github:nix-community/nixos-anywhere -- \
  --flake .#thekorn-server-2 --phases disko,install,reboot \
  --generate-hardware-config nixos-generate-config ./hosts/linux/configurations/thekorn-server-2/hardware-configuration.nix \
  --extra-files "$tmp" --chown /etc/opnix-token 0:0 \
  --build-on remote --target-host root@<ip>
```

**After the install**: set thekorn's password with `passwd`, check
`systemctl --failed`, `tailscale status`, and in the guest
(`ssh -J thekorn@thekorn-server-2.tail07da8f.ts.net -p 2221 thekorn@127.0.0.1`)
the runners and timers. Commit the generated hardware configuration and
`disko.nix`, deploy thekorn-server (its Prometheus starts scraping
`thekorn-server-2`), and add `thekorn-server-2` to the `update-server` loop in
`home/shared/programs/zsh.nix`. Later deploys:
`nix run .#deploy-thekorn-server-2`.

### thekorn-mini

The homelab's iOS build host (Mac mini, M5 Pro, 24 GB RAM, 512 GB).
`hosts/darwin/thekornMini.nix` runs GitHub Actions runners on the Mac itself
as launchd daemons: two ephemeral slots for `the-news-portal` and one for
`mini-fever`'s macOS `devenv test`
(`hosts/linux/shared/github-runners/runners.nix`; `bunte-app` gets one back
once its iOS app exists), named `thekorn-mini-<repo>-<n>`, with the labels `self-hosted`, `macOS`, `ARM64`,
`xcode` and `thekorn-mini` (not `homelab`, which means Linux). iOS jobs use
`runs-on: [self-hosted, macOS, xcode]`.

- Each repository's runner runs as its own user (`ci-<repo>`), so one
  repository's jobs can't read the other's PAT or caches.
- The runner empties its `HOME` before every job. Caches live in
  `/var/lib/ci-cache/<repo>` (`$CI_CACHE_DIR`; Gradle, CocoaPods and the pnpm
  store are already pointed there; lanes pass `$CI_CACHE_DIR/DerivedData` to
  `xcodebuild`). DerivedData untouched for 3 days is deleted nightly.
- Signing happens per job in a temporary keychain (fastlane `match`); the
  signing and App Store Connect secrets are `testflight` environment secrets
  in each app repository, not on the Mac.
- The Attic uploader is off here: the runners share the Nix store, and CI
  pushes only to the `ci` cache from the workflow.
- thekorn-server's Prometheus scrapes node_exporter on `thekorn-mini:9100`
  (including the job metrics and `ci_runner_up`), Glance reads glance-agent on
  `:27973`, and a launchd job pings healthchecks.io every 5 minutes.

The 1Password vault `thekorn-mini` needs:

| Item / field | Used by |
| --- | --- |
| `github-runner-pat-the-news-portal/credential`, `github-runner-pat-mini-fever/credential` (and `github-runner-pat-bunte-app/credential` once bunte-app has a slot) | Runner registration; the same per-repository PATs as on the servers |
| `healthchecks-thekorn-mini/ping-url` | A new healthchecks.io check (5-minute period) with Pushover |

**Bootstrap**, in order:

1. **macOS setup assistant**: account name `thekorn`, **FileVault off**, then
   install all macOS updates. In System Settings: Users & Groups →
   Automatically log in as `thekorn` (only offered with FileVault off).
2. **Command line tools** (for `git`): `xcode-select --install`.
3. **Lix**: `curl -sSf -L https://install.lix.systems/lix | sh -s -- install`,
   then open a new terminal.
4. **First switch**:

   ```bash
   git clone https://github.com/thekorn/nix-config.git ~/.config/nix
   cd ~/.config/nix
   sudo -H nix run nix-darwin/master#darwin-rebuild -- switch --flake .#thekorn-mini
   ```

   This sets the host name, turns on SSH (key only), sleep off and restart
   after power failure. Later switches: `sudo darwin-rebuild switch --flake
   ~/.config/nix#thekorn-mini` on the Mac, or from another machine on the
   tailnet `nix run .#deploy-thekorn-mini` (copies your checkout to
   `~/.cache/nix-config-deploy` on the Mac and switches there; it asks for
   the sudo password). `update-server` includes the mini.
5. **1Password**: create the vault `thekorn-mini` with the items above and a
   read-only service account for it, and keep its token in your personal
   vault. From your laptop:

   ```bash
   op service-account create thekorn-mini --vault thekorn-mini:read_items
   # store the printed token as op://Personal/thekorn-mini service account/credential
   op read "op://Personal/thekorn-mini service account/credential" \
     | ssh thekorn@thekorn-mini.local 'sudo install -m 600 /dev/stdin /etc/opnix-token'
   ssh thekorn@thekorn-mini.local 'sudo launchctl kickstart -k system/org.nixos.opnix-secrets'
   ```

   The runners register as soon as their PAT files appear.
6. **Tailscale**: delete any old `thekorn-mini` machine in the admin console,
   then enroll with the OAuth client secret (tagged nodes don't expire):

   ```bash
   key=$(op read "op://thekorn-server/tailscale-oauth/credential")
   ssh -t thekorn@thekorn-mini.local "sudo tailscale up --advertise-tags=tag:server --auth-key='$key?ephemeral=false&preauthorized=true'"
   ```

7. **Xcode** (on the mini; `xcodes` asks for your Apple ID once):

   ```bash
   xcodes install 27.2 --experimental-unxip
   sudo xcode-select -s /Applications/Xcode-27.2.0.app/Contents/Developer
   sudo xcodebuild -license accept && sudo xcodebuild -runFirstLaunch
   sudo xcodebuild -downloadPlatform iOS
   xcrun simctl list runtimes   # must list an iOS 27 runtime
   ```

   If `xcrun` can't find `simctl`, `xcode-select -p` still points at the
   command line tools; repeat the `xcode-select -s` line.

   The runners use the Xcode `xcode-select` points at; upgrading is
   installing the next one and switching the link.
8. **Rex**: install Rex.app and sign in (it reaches the tailnet through the
   system `tailscaled`).
9. **Homelab**: deploy thekorn-server (`nix run .#deploy-thekorn-server`) so
   Prometheus, the CI dashboard, the alerts and Glance pick up the mini's
   runners. Check with `checkGHWorker` and on Grafana.

On the Mac, `sudo launchctl print system/org.nixos.github-runner-the-news-portal-1`
shows a runner's state; logs are in `/var/log/github-runners/<name>/`, opnix's
in `/var/log/opnix-secrets.log`.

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

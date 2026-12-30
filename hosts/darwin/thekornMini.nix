# thekorn-mini: Mac mini (M5 Pro, 24 GB RAM, 512 GB), the homelab's iOS build
# host. GitHub Actions runners run on the Mac itself as launchd daemons, one
# ephemeral slot per repository from
# ../linux/shared/github-runners/runners.nix, each as its own user. Secrets
# come from the 1Password vault `thekorn-mini` through opnix. thekorn-server's
# Prometheus scrapes node_exporter over the tailnet; that includes the
# runners' job metrics. Bootstrap steps are in the README ("thekorn-mini").
{
  config,
  inputs,
  lib,
  pkgs,
  username,
  ...
}: let
  host = config.networking.hostName;
  runners = (import ../linux/shared/github-runners/runners.nix).${host};
  secrets = config.services.onepassword-secrets.secretPaths;

  cacheRoot = "/var/lib/ci-cache";
  # opnix's own directory is root-only (0750), so the runner users read their
  # PATs from here; each file is readable only by its user.
  secretsDir = "/var/lib/runner-secrets";
  metricsDir = "/var/lib/ci-metrics";
  glanceAgentPort = 27973;

  # Fixed ids: nix-darwin doesn't pick them. Clear of macOS (< 500), the Lix
  # build users, nix-darwin's own (533, 534) and opnix's group (600).
  ids = {
    bunte-app = 560;
    the-news-portal = 561;
    mini-fever = 563;
  };
  metricsGid = 562;

  # opnix wants camelCase secret names: bunte-app -> runnerPatBunteApp.
  patSecret = repo:
    "runnerPat"
    + lib.concatMapStrings (w: lib.toUpper (lib.substring 0 1 w) + lib.substring 1 (-1) w)
    (lib.splitString "-" repo);

  slots = lib.concatLists (lib.mapAttrsToList (repo: cfg:
      map (i: {
        inherit repo;
        name = "${repo}-${toString i}";
      }) (lib.range 1 cfg.slots))
    runners);
  mkHook = import ../shared/ci-job-hook.nix {inherit lib pkgs metricsDir;};

  # node_exporter has no launchd collector, so this reports whether each
  # runner daemon is running, with the `name` the Linux runners' systemd
  # units have (thekorn-server's RunnerOffline alerts use both).
  runnerStatus = pkgs.writeShellScript "ci-runner-status" ''
    export PATH=${lib.makeBinPath [pkgs.coreutils]}:/bin:/usr/bin
    tmp=$(mktemp ${metricsDir}/runners.prom.XXXXXX)
    ${lib.concatMapStrings (slot: ''
        if launchctl print system/org.nixos.github-runner-${slot.name} 2>/dev/null | grep -q 'state = running'; then up=1; else up=0; fi
        echo "ci_runner_up{repo=\"${slot.repo}\",runner=\"${slot.name}\",name=\"github-runner-${slot.name}\"} $up" >> "$tmp"
      '')
      slots}
    chmod 0644 "$tmp"
    mv "$tmp" ${metricsDir}/runners.prom
  '';

  # Unsigned Nix binaries that listen on the network; the application
  # firewall would otherwise drop their connections.
  listeners = [
    (lib.getExe config.services.prometheus.exporters.node.package)
    (lib.getExe pkgs.glance-agent)
  ];

  # The intermediate that issues Apple Distribution certificates. codesign in
  # a TestFlight job needs it to build the chain to Apple's root; without it
  # signing fails with errSecInternalComponent.
  wwdrG3 = pkgs.fetchurl {
    url = "https://www.apple.com/certificateauthority/AppleWWDRCAG3.cer";
    hash = "sha256-3PIYeMd/QZjktGFPA9aW2JxmxmAI1CROG5kWGqyRYB8=";
  };
in {
  imports = [
    inputs.opnix.darwinModules.default
    ./shared/home.private.nix
    ./shared/preferences.nix
    ./shared/networking.nix
  ];

  # Prometheus and Glance on thekorn-server reach the exporters over the
  # tailnet.
  custom.preferences.blockAllIncoming = false;

  # Always on, also after a power cut. Auto-login (FileVault off) brings up
  # the GUI session the Rex app and simulator UI tests need.
  power = {
    sleep = {
      computer = "never";
      harddisk = "never";
    };
    restartAfterPowerFailure = true;
  };
  system.defaults.loginwindow.autoLoginUser = username;
  services.openssh.enable = true;

  # The service account token is written once to /etc/opnix-token (README).
  services.onepassword-secrets = {
    enable = true;
    tokenFile = "/etc/opnix-token";
    users = [username];
    secrets =
      {
        healthchecksPingUrl.reference = "op://${host}/healthchecks-${host}/ping-url";
      }
      // lib.mapAttrs' (repo: _:
        lib.nameValuePair (patSecret repo) {
          # One fine-grained PAT per repository ("Administration: read &
          # write" on that repository only), readable only by its runner user.
          reference = "op://${host}/github-runner-pat-${repo}/credential";
          path = "${secretsDir}/${repo}.token";
          owner = "ci-${repo}";
          group = "ci-${repo}";
          mode = "0400";
        })
      runners;
  };

  # One user per repository, so one repository's jobs can't read another's
  # token or caches. `ci-metrics` lets the job hooks write their metrics.
  users = {
    knownUsers = map (repo: "ci-${repo}") (lib.attrNames runners);
    knownGroups = ["ci-metrics"] ++ map (repo: "ci-${repo}") (lib.attrNames runners);
    users =
      lib.mapAttrs' (repo: _:
        lib.nameValuePair "ci-${repo}" {
          uid = ids.${repo};
          gid = ids.${repo};
          home = "${cacheRoot}/${repo}";
          createHome = false;
          isHidden = true;
          shell = "/bin/bash";
          description = "GitHub runner for ${repo}";
        })
      runners;
    groups =
      {
        ci-metrics = {
          gid = metricsGid;
          members = map (repo: "ci-${repo}") (lib.attrNames runners);
        };
      }
      // lib.mapAttrs' (repo: _: lib.nameValuePair "ci-${repo}" {gid = ids.${repo};}) runners;
  };

  # Before the launchd daemons start. The sticky bit keeps one repository's
  # hooks from replacing another's metrics file.
  system.activationScripts.launchd.text = lib.mkBefore ''
    install -d -m 1775 -o root -g ci-metrics ${metricsDir}
    install -d -m 0755 -o root -g wheel ${cacheRoot} ${secretsDir}
    ${lib.concatMapStrings (repo: ''
      install -d -m 0700 -o ci-${repo} -g ci-${repo} ${cacheRoot}/${repo}
    '') (lib.attrNames runners)}
    # In the System keychain, which every session searches, also the runner
    # daemons' own sessions.
    if ! /usr/bin/security find-certificate -a -Z /Library/Keychains/System.keychain | grep -q 06EC06599F4ED0027CC58956B4D3AC1255114F35; then
      /usr/bin/security add-certificates -k /Library/Keychains/System.keychain ${wwdrG3}
    fi
  '';

  services.github-runners = lib.listToAttrs (map (slot: let
      cache = "${cacheRoot}/${slot.repo}";
    in
      lib.nameValuePair slot.name {
        enable = true;
        name = "${host}-${slot.name}";
        url = "https://github.com/thekorn/${slot.repo}";
        tokenFile = secrets.${patSecret slot.repo};
        # A fresh registration and an empty work directory and HOME for every
        # job; take over the registration a restart left behind.
        ephemeral = true;
        replace = true;
        user = "ci-${slot.repo}";
        group = "ci-${slot.repo}";
        # Plus the default self-hosted, macOS, ARM64. No `homelab`: that
        # label means a Linux runner.
        extraLabels = ["xcode" host];
        extraPackages = with pkgs; [
          attic-client
          cocoapods
          fastlane
          gh
          jq
          nodejs_26
          pnpm
          xcbeautify
          zulu17
        ];
        # The ephemeral runner empties HOME (its state directory) before every
        # job, so the caches live outside it and survive. The lanes pass
        # $CI_CACHE_DIR/DerivedData and $CI_CACHE_DIR/SourcePackages to
        # xcodebuild. Xcode is the one `xcode-select` points at.
        extraEnvironment = {
          CI_CACHE_DIR = cache;
          GRADLE_USER_HOME = "${cache}/gradle";
          CP_HOME_DIR = "${cache}/cocoapods";
          npm_config_store_dir = "${cache}/pnpm-store";
          LANG = "en_US.UTF-8";
          LC_ALL = "en_US.UTF-8";
          ACTIONS_RUNNER_HOOK_JOB_STARTED = "${mkHook slot "started"}";
          ACTIONS_RUNNER_HOOK_JOB_COMPLETED = "${mkHook slot "completed"}";
        };
      })
    slots);

  services.prometheus.exporters.node = {
    enable = true;
    extraFlags = ["--collector.textfile.directory=${metricsDir}"];
  };

  launchd.daemons =
    # nix-darwin starts the runners with only Nix store directories on PATH;
    # jobs also need macOS's own tools (xcrun, xcodebuild, security, ditto).
    # SessionCreate gives each daemon its own security session: without it the
    # keychain search list fastlane sets for a TestFlight job never reaches
    # xcodebuild, which then finds no signing identity.
    # nix-darwin restarts a runner only after a clean exit, so one that fails
    # at boot (no network yet) would stay down; launchd now retries it every
    # ThrottleInterval (30 s).
    lib.listToAttrs (map (slot:
        lib.nameValuePair "github-runner-${slot.name}" {
          path = lib.mkAfter ["/usr/bin" "/bin" "/usr/sbin" "/sbin"];
          serviceConfig = {
            SessionCreate = true;
            KeepAlive = lib.mkForce true;
          };
        })
      slots)
    // {
      ci-runner-status = {
        command = toString runnerStatus;
        serviceConfig = {
          RunAtLoad = true;
          StartInterval = 60;
        };
      };

      # DerivedData of builds nobody touched for 3 days.
      ci-cache-cleanup = {
        script = ''
          /usr/bin/find ${cacheRoot}/*/DerivedData -mindepth 1 -maxdepth 1 -mtime +3 -exec rm -rf {} + 2>/dev/null || true
        '';
        serviceConfig.StartCalendarInterval = [
          {
            Hour = 3;
            Minute = 30;
          }
        ];
      };

      # Heartbeat: healthchecks.io alerts when it stops.
      healthchecks-ping = {
        script = ''
          file=${secrets.healthchecksPingUrl}
          [ -s "$file" ] && ${lib.getExe pkgs.curl} -fsS -m 10 --retry 3 -o /dev/null "$(cat "$file")"
        '';
        serviceConfig = {
          RunAtLoad = true;
          StartInterval = 300;
        };
      };

      # For Glance's Server stats widget on thekorn-server. Without a config
      # file it reads its settings from the environment. It reports only "/":
      # the APFS volumes all share one container, while devfs and the iOS
      # simulator runtimes (read-only cryptex images, always about 97 % full)
      # would show the disk as full.
      glance-agent = {
        command = lib.getExe pkgs.glance-agent;
        environment = {
          PORT = toString glanceAgentPort;
          HIDE_MOUNTPOINTS_BY_DEFAULT = "true";
          MOUNTPOINTS = "/:Macintosh HD";
        };
        serviceConfig = {
          KeepAlive = true;
          RunAtLoad = true;
          UserName = "nobody";
          WorkingDirectory = "/var/empty";
        };
      };
    };

  system.activationScripts.postActivation.text =
    lib.concatMapStrings (bin: ''
      /usr/libexec/ApplicationFirewall/socketfilterfw --add ${bin} >/dev/null
      /usr/libexec/ApplicationFirewall/socketfilterfw --unblockapp ${bin} >/dev/null
    '')
    listeners;

  # A build host, not a workstation: no editor or terminal apps in the Dock
  # (the shared layout would pull Zed and Ghostty in).
  system.defaults.dock.persistent-apps = lib.mkForce ["/Applications/Rex.app"];

  # Only a shell to work in over SSH; the runners bring their own tools.
  home-manager.users.${username} = {pkgs, ...}: {
    imports = [../../home/shared/common.nix];

    programs.home-manager.enable = true;
    home.stateVersion = "25.05";

    # xcodes installs Xcode and simulator runtimes (README).
    home.packages = with pkgs; [devenv fd glab httpie jq llm-agents.amp xcodes];

    custom = {
      profile = "server";
      zsh.enable = true;
      git.enable = true;
      tmux.enable = true;
      ripgrep.enable = true;
      fzf.enable = true;
      eza.enable = true;
      bat.enable = true;
      btop.enable = true;
      # Neovim with thekorn/config.nvim, as on the other hosts.
      nvim.enable = true;
      flutterDevenv.enable = false;
      ctfDevenv.enable = false;
      rex.enable = true;
      # The runners share this Nix store; CI pushes only to the `ci` cache.
      attic.watchStore = false;
    };
  };
}

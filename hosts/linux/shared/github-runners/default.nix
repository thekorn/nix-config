# A runner host: GitHub Actions runners in a microVM, one ephemeral slot per
# entry of the host's list in ./runners.nix. The runner PATs come from the
# host's own 1Password vault (named after the host) and reach the guest through
# one read-only share. The guest's node_exporter is forwarded to the host.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.custom.githubRunners;
  host = config.networking.hostName;
  runners = (import ./runners.nix).${host};

  # Host directory with the runners' secrets, shared read-only into the guest.
  secretsDir = "/var/lib/runner-secrets";
  cacheDir = "/var/cache/ci";

  # opnix wants camelCase secret names: bunte-app -> runnerPatBunteApp.
  patSecret = repo:
    "runnerPat"
    + lib.concatMapStrings (w: lib.toUpper (lib.substring 0 1 w) + lib.substring 1 (-1) w)
    (lib.splitString "-" repo);

  slotsOf = repo: lib.genList (i: "${repo}-${toString (i + 1)}") runners.${repo}.slots;
in {
  imports = [
    ../runner-vms.nix
    ./hours.nix
    ./job-metrics.nix
  ];

  options.custom.githubRunners = {
    cpuVendor = lib.mkOption {
      type = lib.types.enum ["amd" "intel"];
      default = "amd";
      description = "Host CPU vendor, for nested KVM (Android emulators in the guest).";
    };
    vcpu = lib.mkOption {
      type = lib.types.ints.positive;
      description = "vCPUs of the runner VM.";
    };
    mem = lib.mkOption {
      type = lib.types.ints.positive;
      description = "RAM of the runner VM in MiB.";
    };
    rootSize = lib.mkOption {
      type = lib.types.ints.positive;
      description = "Size cap of the guest's sparse root disk (including its Nix store) in MiB.";
    };
    cacheSize = lib.mkOption {
      type = lib.types.ints.positive;
      description = "Size cap of the guest's sparse cache disk (Docker, Gradle) in MiB.";
    };
    memoryHigh = lib.mkOption {
      type = lib.types.str;
      description = "MemoryHigh of the slice all runners share.";
    };
    memoryMax = lib.mkOption {
      type = lib.types.str;
      description = "MemoryMax of the slice all runners share.";
    };
    stateDir = lib.mkOption {
      type = lib.types.str;
      default = "/srv/ci/microvms";
      description = "Where the VM disk images live (the CI drive).";
    };
    metricsAddress = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      description = "Host address the guest's node_exporter is forwarded to.";
    };
    metricsPort = lib.mkOption {
      type = lib.types.port;
      default = 9101;
      description = "Host port the guest's node_exporter is forwarded to.";
    };
  };

  config = {
    custom.runnerVMs.github = {
      enable = true;
      hostName = lib.mkDefault "${host}-github-runner";
    };

    microvm.stateDir = cfg.stateDir;

    # One fine-grained PAT per repository ("Administration: read & write" on
    # that repository only). QEMU reads the shared files as the microvm user.
    services.onepassword-secrets.secrets =
      lib.mapAttrs' (repo: _:
        lib.nameValuePair (patSecret repo) {
          reference = "op://${host}/github-runner-pat-${repo}/credential";
          path = "${secretsDir}/${repo}.token";
          owner = "microvm";
          group = "kvm";
          mode = "0400";
        })
      runners;
    systemd.tmpfiles.rules = ["d ${secretsDir} 0750 microvm kvm -"];
    systemd.services."microvm@github-runner" = {
      after = ["opnix-secrets.service"];
      wants = ["opnix-secrets.service"];
    };

    # Expose SVM/VMX so Android emulators in the GitHub guest can use /dev/kvm.
    boot.extraModprobeConfig = ''
      options kvm_${cfg.cpuVendor} nested=1
    '';

    microvm.vms.github-runner.config = {
      boot.kernelModules = ["kvm-${cfg.cpuVendor}"];

      microvm = {
        inherit (cfg) vcpu mem;
        # Sparse images: the sizes are caps, not allocations.
        volumes = lib.mkForce [
          {
            image = "root.img";
            label = "root";
            mountPoint = "/";
            size = cfg.rootSize;
          }
          {
            image = "cache.img";
            label = "ci-cache";
            mountPoint = cacheDir;
            size = cfg.cacheSize;
          }
        ];
        shares = [
          {
            proto = "9p";
            tag = "runner-secrets";
            source = secretsDir;
            mountPoint = secretsDir;
            readOnly = true;
          }
        ];
      };

      # The guest isn't on the tailnet; QEMU maps 10.0.2.2 to the host's
      # loopback, where Attic (or a proxy to it) listens.
      nix.settings.extra-substituters = lib.mkForce ["http://10.0.2.2:8080/home"];

      virtualisation.docker = {
        enable = true;
        daemon.settings.data-root = "${cacheDir}/docker";
      };

      # All runners share one cap, so too many jobs at once slow down instead of
      # running the guest out of memory. Docker containers run outside it.
      systemd.slices.ci-runners.sliceConfig = {
        MemoryHigh = cfg.memoryHigh;
        MemoryMax = cfg.memoryMax;
      };

      users.groups = lib.mapAttrs' (repo: _: lib.nameValuePair "ci-${repo}" {}) runners;
      users.users =
        lib.mapAttrs' (repo: _:
          lib.nameValuePair "ci-${repo}" {
            isSystemUser = true;
            group = "ci-${repo}";
          })
        runners;

      # Each slot works on the cache disk, not on the /run RAM disk; the runner
      # module empties the directory as root before every job. Every level needs
      # its own rule: tmpfiles won't create a root-owned parent inside the
      # repo-owned directory (unsafe path transition), and the runner unit fails
      # to start without its work directory.
      systemd.tmpfiles.rules = lib.concatLists (lib.mapAttrsToList (repo: _:
          [
            "d ${cacheDir}/${repo} 0700 ci-${repo} ci-${repo} -"
            "d ${cacheDir}/${repo}/work 0700 ci-${repo} ci-${repo} -"
          ]
          ++ map (slot: "d ${cacheDir}/${repo}/work/${slot} 0700 ci-${repo} ci-${repo} -") (slotsOf repo))
        runners);

      services.github-runners = lib.listToAttrs (lib.concatMap (repo: let
        repoCfg = runners.${repo};
      in
        map (slot:
          lib.nameValuePair slot {
            enable = true;
            name = "${host}-${slot}";
            url = "https://github.com/thekorn/${repo}";
            tokenFile = "${secretsDir}/${repo}.token";
            ephemeral = true;
            # An ephemeral runner registers afresh on every start; take over the
            # registration a VM restart left behind instead of failing on the name.
            replace = true;
            user = "ci-${repo}";
            group = "ci-${repo}";
            # `homelab` is on both runner hosts, so a job can take either.
            extraLabels = ["nixos" host "homelab"];
            extraPackages = [pkgs.iproute2] ++ lib.optional (repoCfg.docker or false) pkgs.docker;
            workDir = "${cacheDir}/${repo}/work/${slot}";
            extraEnvironment.GRADLE_USER_HOME = "${cacheDir}/${repo}/gradle";
            serviceOverrides =
              {
                Slice = "ci-runners.slice";
                ReadWritePaths = ["${cacheDir}/${repo}"];
                SupplementaryGroups =
                  lib.optional (repoCfg.android or false) "kvm"
                  ++ lib.optional (repoCfg.docker or false) "docker";
              }
              // lib.optionalAttrs (repoCfg.android or false) {
                PrivateDevices = false;
                DevicePolicy = "closed";
                DeviceAllow = ["/dev/kvm rw"];
              };
          })
        (slotsOf repo)) (lib.attrNames runners));

      services.prometheus.exporters.node = {
        enable = true;
        openFirewall = true;
        enabledCollectors = ["systemd"];
      };
      microvm.forwardPorts = [
        {
          from = "host";
          proto = "tcp";
          host.address = cfg.metricsAddress;
          host.port = cfg.metricsPort;
          guest.port = 9100;
        }
      ];
    };
  };
}

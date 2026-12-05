{
  lib,
  pkgs,
  ...
}: let
  # GitHub runners per repository. A runner on a personal account serves only
  # its own repository, so each repository gets its own slots; their total is
  # what the VM runs at once.
  runners = {
    bunte-app = {
      slots = 2;
      android = true;
    };
    the-news-portal = {
      slots = 2;
      android = true;
      docker = true;
    };
    whatif = {
      slots = 3;
      docker = true;
    };
  };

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
  imports = [../../shared/runner-vms.nix];

  custom.runnerVMs.github = {
    enable = true;
    hostName = "thekorn-github-runner";
  };

  # Keep the VM disk images on the dedicated CI drive (see ./disko.nix).
  microvm.stateDir = "/srv/ci/microvms";

  # One fine-grained PAT per repository ("Administration: read & write" on
  # that repository only). QEMU reads the shared files as the microvm user.
  services.onepassword-secrets.secrets = lib.mapAttrs' (repo: _:
    lib.nameValuePair (patSecret repo) {
      reference = "op://homelab-server/github-runner-pat-${repo}/credential";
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

  # Expose SVM so Android emulators in the GitHub guest can use /dev/kvm.
  boot.extraModprobeConfig = ''
    options kvm_amd nested=1
  '';

  microvm.vms.github-runner.config = {
    boot.kernelModules = ["kvm-amd"];

    microvm = {
      vcpu = 24;
      mem = 65536;
      # Sparse images: the sizes are caps, not allocations.
      volumes = lib.mkForce [
        {
          image = "root.img";
          label = "root";
          mountPoint = "/";
          size = 262144;
        }
        {
          image = "cache.img";
          label = "ci-cache";
          mountPoint = cacheDir;
          size = 1572864;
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
    # loopback, where atticd listens.
    nix.settings.extra-substituters = lib.mkForce ["http://10.0.2.2:8080/home"];

    virtualisation.docker = {
      enable = true;
      daemon.settings.data-root = "${cacheDir}/docker";
    };

    # All runners share one cap, so too many jobs at once slow down instead of
    # running the guest out of memory. Docker containers run outside it.
    systemd.slices.ci-runners.sliceConfig = {
      MemoryHigh = "52G";
      MemoryMax = "58G";
    };

    users.groups = lib.mapAttrs' (repo: _: lib.nameValuePair "ci-${repo}" {}) runners;
    users.users = lib.mapAttrs' (repo: _:
      lib.nameValuePair "ci-${repo}" {
        isSystemUser = true;
        group = "ci-${repo}";
      })
    runners;

    systemd.tmpfiles.rules =
      lib.mapAttrsToList (repo: _: "d ${cacheDir}/${repo} 0700 ci-${repo} ci-${repo} -") runners;

    services.github-runners = lib.listToAttrs (lib.concatMap (repo: let
      cfg = runners.${repo};
    in
      map (slot:
        lib.nameValuePair slot {
          enable = true;
          name = "thekorn-server-${slot}";
          url = "https://github.com/thekorn/${repo}";
          tokenFile = "${secretsDir}/${repo}.token";
          ephemeral = true;
          user = "ci-${repo}";
          group = "ci-${repo}";
          extraLabels = ["nixos" "thekorn-server"];
          extraPackages = [pkgs.iproute2] ++ lib.optional (cfg.docker or false) pkgs.docker;
          extraEnvironment.GRADLE_USER_HOME = "${cacheDir}/${repo}/gradle";
          serviceOverrides =
            {
              Slice = "ci-runners.slice";
              ReadWritePaths = ["${cacheDir}/${repo}"];
              SupplementaryGroups =
                lib.optional (cfg.android or false) "kvm"
                ++ lib.optional (cfg.docker or false) "docker";
            }
            // lib.optionalAttrs (cfg.android or false) {
              PrivateDevices = false;
              DevicePolicy = "closed";
              DeviceAllow = ["/dev/kvm rw"];
            };
        })
      (slotsOf repo)) (lib.attrNames runners));
  };
}

{inputs, ...}: {
  imports = [
    inputs.disko.nixosModules.disko
    ./configurations/thekorn-server/attic-metrics.nix
    ./configurations/thekorn-server/disko.nix
    ./configurations/thekorn-server/ci-metrics.nix
    ./configurations/thekorn-server/hardware-configuration.nix
    ./configurations/thekorn-server/monitoring.nix
    ./configurations/thekorn-server/nas-metrics.nix
    ./configurations/thekorn-server/web.nix
    ./shared/attic.nix
    ./shared/github-runners
    ./shared/healthchecks.nix
    ./shared/home.private.nix
    ./shared/opnix.nix
    ./shared/server-base.nix
    ./shared/tailscale-server.nix
    ./shared/virtualisation.nix
  ];

  networking.hostName = "thekorn-server";
  system.stateVersion = "25.11";

  custom.runnerVMs.github.hostName = "thekorn-github-runner";
  custom.githubRunners = {
    vcpu = 24;
    mem = 65536;
    rootSize = 262144;
    cacheSize = 1572864;
    memoryHigh = "52G";
    memoryMax = "58G";
  };
}

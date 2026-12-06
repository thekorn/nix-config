# Second runner host: GitHub Actions runners in a microVM, open only on a
# schedule. thekorn-server's Prometheus scrapes it over the tailnet, so it
# shows up on the Grafana dashboards, in the alerts and on the landing page.
#
# The machine hasn't arrived yet. Values marked PLACEHOLDER are guesses to
# replace once its hardware is known (README: "thekorn-server-2").
{inputs, ...}: {
  imports = [
    inputs.disko.nixosModules.disko
    ./configurations/thekorn-server-2/attic-proxy.nix
    ./configurations/thekorn-server-2/disko.nix
    ./configurations/thekorn-server-2/hardware-configuration.nix
    ./configurations/thekorn-server-2/monitoring.nix
    ./shared/github-runners
    ./shared/healthchecks.nix
    ./shared/home.private.nix
    ./shared/opnix.nix
    ./shared/server-base.nix
    ./shared/tailscale-server.nix
  ];

  networking.hostName = "thekorn-server-2";
  system.stateVersion = "26.11";

  custom.githubRunners = {
    # PLACEHOLDER: set to the CPU's vendor (nested KVM for Android emulators).
    cpuVendor = "amd";
    # PLACEHOLDER sizing, for a machine with about 16 threads and 64 GiB RAM:
    # leave the host 2 to 4 threads and 8 to 16 GiB, and keep the runners'
    # memory cap about 10 % below the VM's RAM.
    vcpu = 12;
    mem = 49152;
    rootSize = 262144;
    # PLACEHOLDER: about 75 % of the CI drive.
    cacheSize = 786432;
    memoryHigh = "38G";
    memoryMax = "42G";
    # The guest's node_exporter, for thekorn-server's Prometheus. The firewall
    # opens it on the tailnet only (./configurations/thekorn-server-2/monitoring.nix).
    metricsAddress = "0.0.0.0";

    # Runners run 08:00-20:00 on weekdays and 09:00-22:00 on weekends
    # (Europe/Berlin), with at most 15 minutes of overtime: they stop taking
    # jobs 15 minutes before the end, and a job still running 30 minutes
    # after that is cancelled.
    hours = [
      {
        days = ["Mon" "Tue" "Wed" "Thu" "Fri"];
        open = "08:00";
        close = "19:45";
      }
      {
        days = ["Sat" "Sun"];
        open = "09:00";
        close = "21:45";
      }
    ];
    drainMinutes = 30;
  };
}

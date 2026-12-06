# Second runner host: GitHub Actions runners in a microVM, open only on a
# schedule. thekorn-server's Prometheus scrapes it over the tailnet, so it
# shows up on the Grafana dashboards, in the alerts and on the landing page.
#
# Hardware: Intel, 12 threads, 62 GiB RAM, a 250 GB NVMe for the system and
# two 250 GB SATA SSDs for CI (./configurations/thekorn-server-2/disko.nix).
# Install steps are in the README ("thekorn-server-2").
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
    # Intel CPU with 12 threads and 62 GiB RAM. Nested KVM (Android emulators)
    # uses kvm_intel. The host keeps 2 threads and about 10 GiB; the VM gets
    # the rest.
    cpuVendor = "intel";
    vcpu = 10;
    mem = 53248;
    # Both sparse images live on the ~465 GiB CI pool (./configurations/
    # thekorn-server-2/disko.nix); together they stay below it, so a full
    # guest disk can't run the pool out of space: 128 GiB root (including the
    # guest's Nix store) and 320 GiB cache (Docker, Gradle).
    rootSize = 131072;
    cacheSize = 327680;
    # The runners' shared cap leaves the guest room for Docker containers,
    # which run outside it.
    memoryHigh = "42G";
    memoryMax = "46G";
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

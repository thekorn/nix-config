# thekorn-server-2 runs exporters only; thekorn-server's Prometheus scrapes
# them over the tailnet (job `thekorn-server-2`, and `thekorn-server-2-runner-vm`
# for the guest). The ports are open on tailscale0 only, not on the LAN.
{config, ...}: let
  exporters = config.services.prometheus.exporters;
in {
  services.prometheus.exporters = {
    node = {
      enable = true;
      enabledCollectors = ["systemd"];
      extraFlags = ["--collector.textfile.directory=/var/lib/node-exporter-textfiles"];
    };
    smartctl.enable = true;
  };
  systemd.tmpfiles.rules = ["d /var/lib/node-exporter-textfiles 0755 root root -"];

  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
    exporters.node.port
    exporters.smartctl.port
    config.custom.githubRunners.metricsPort
  ];
}

# thekorn-server-2 runs exporters only; thekorn-server's Prometheus scrapes
# them over the tailnet (job `thekorn-server-2`, and `thekorn-server-2-runner-vm`
# for the guest). Glance on thekorn-server reads glance-agent for its Server
# stats widget. The ports are open on tailscale0 only, not on the LAN.
{
  config,
  lib,
  pkgs,
  ...
}: let
  exporters = config.services.prometheus.exporters;
  glanceAgentPort = 27973;
in {
  # nixpkgs has the package but no module. Without a config file the agent
  # reads PORT and TOKEN from the environment; no token, like the exporters.
  systemd.services.glance-agent = {
    description = "Glance agent (system stats for Glance's Server stats widget)";
    wantedBy = ["multi-user.target"];
    after = ["network.target"];
    environment.PORT = toString glanceAgentPort;
    serviceConfig = {
      ExecStart = lib.getExe pkgs.glance-agent;
      DynamicUser = true;
      Restart = "on-failure";
    };
  };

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
    glanceAgentPort
  ];
}

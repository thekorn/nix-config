# Metrics for thekorn-server, its runner VM and thekorn-mini: Prometheus
# scrapes node_exporter on each, Grafana shows them. Everything listens on
# loopback; Grafana is published on the tailnet by the web front door.
{
  config,
  lib,
  pkgs,
  ...
}: let
  secrets = config.services.onepassword-secrets.secretPaths;
  exporters = config.services.prometheus.exporters;
  # Host port forwarded to the runner VM's node_exporter.
  guestNodePort = 9101;

  nodeExporterFull = pkgs.fetchurl {
    name = "node-exporter-full.json";
    url = "https://grafana.com/api/dashboards/1860/revisions/41/download";
    sha256 = "0fwm95q12pjsc342ckdbvbixv8p7s87riliv314073xj8v220b0k";
  };
  dashboards = pkgs.linkFarm "grafana-dashboards" [
    {
      name = "node-exporter-full.json";
      path = nodeExporterFull;
    }
  ];

  scrape = job: targets: {
    job_name = job;
    static_configs = [{inherit targets;}];
  };
in {
  services.onepassword-secrets.secrets = {
    grafanaSecretKey = {
      reference = "op://homelab-server/grafana/secret-key";
      owner = "grafana";
      group = "grafana";
      mode = "0400";
      services = ["grafana"];
    };
    healthchecksPingUrl = {
      reference = "op://homelab-server/healthchecks-thekorn-server/ping-url";
    };
  };

  services.prometheus = {
    enable = true;
    listenAddress = "127.0.0.1";
    retentionTime = "365d";
    globalConfig.scrape_interval = "30s";
    scrapeConfigs = [
      (scrape "thekorn-server" [
        "127.0.0.1:${toString exporters.node.port}"
        "127.0.0.1:${toString exporters.smartctl.port}"
      ])
      (scrape "github-runner-vm" ["127.0.0.1:${toString guestNodePort}"])
      # Over MagicDNS; shows as down until the mini is on the tailnet.
      (scrape "thekorn-mini" ["thekorn-mini:9100"])
    ];

    exporters = {
      node = {
        enable = true;
        listenAddress = "127.0.0.1";
        enabledCollectors = ["systemd"];
      };
      smartctl = {
        enable = true;
        listenAddress = "127.0.0.1";
      };
    };
  };

  services.grafana = {
    enable = true;
    settings = {
      server = {
        http_addr = "127.0.0.1";
        http_port = 3000;
      };
      security.secret_key = "$__file{${secrets.grafanaSecretKey}}";
      analytics.reporting_enabled = false;
    };
    provision = {
      enable = true;
      datasources.settings.datasources = [
        {
          name = "Prometheus";
          type = "prometheus";
          url = "http://127.0.0.1:${toString config.services.prometheus.port}";
          isDefault = true;
        }
      ];
      dashboards.settings.providers = [
        {
          name = "nix-config";
          options.path = dashboards;
        }
      ];
    };
  };

  # Heartbeat to healthchecks.io: it alerts when the pings stop, which
  # Grafana on this host can't do for itself.
  systemd.services.healthchecks-ping = {
    description = "Ping healthchecks.io";
    after = ["network-online.target" "opnix-secrets.service"];
    wants = ["network-online.target"];
    serviceConfig.Type = "oneshot";
    script = ''
      ${lib.getExe pkgs.curl} -fsS -m 10 --retry 3 -o /dev/null "$(cat ${secrets.healthchecksPingUrl})"
    '';
  };
  systemd.timers.healthchecks-ping = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnBootSec = "2min";
      OnUnitActiveSec = "5min";
    };
  };

  microvm.vms.github-runner.config = {
    services.prometheus.exporters.node = {
      enable = true;
      openFirewall = true;
      enabledCollectors = ["systemd"];
    };
    microvm.forwardPorts = [
      {
        from = "host";
        proto = "tcp";
        host.address = "127.0.0.1";
        host.port = guestNodePort;
        guest.port = 9100;
      }
    ];
  };
}

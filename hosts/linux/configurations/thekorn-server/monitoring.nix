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

  # Opens on the last 3 hours, like the other dashboards.
  nodeExporterFull =
    pkgs.runCommand "node-exporter-full.json" {
      nativeBuildInputs = [pkgs.jq];
      src = pkgs.fetchurl {
        name = "node-exporter-full-raw.json";
        url = "https://grafana.com/api/dashboards/1860/revisions/41/download";
        sha256 = "0fwm95q12pjsc342ckdbvbixv8p7s87riliv314073xj8v220b0k";
      };
    } ''
      jq '.time.from = "now-3h"' $src > $out
    '';
  dashboards = pkgs.linkFarm "grafana-dashboards" [
    {
      name = "node-exporter-full.json";
      path = nodeExporterFull;
    }
  ];

  # Alertmanager runs with DynamicUser, so it reads the Pushover keys as
  # systemd credentials.
  credential = name: "/run/credentials/alertmanager.service/${name}";
  pushover = priority: {
    user_key_file = credential "pushover-user-key";
    token_file = credential "pushover-app-token";
    inherit priority;
  };

  rule = alert: severity: for: expr: summary: {
    inherit alert expr for;
    labels.severity = severity;
    annotations.summary = summary;
  };
  diskUsage = ''1 - node_filesystem_avail_bytes{fstype!~"tmpfs|ramfs|vfat|9p"} / node_filesystem_size_bytes'';
  runnerActive = ''node_systemd_unit_state{job="github-runner-vm",name=~"github-runner-.*",state="active"}'';
  # thekorn-server and thekorn-mini being down is reported by the
  # healthchecks.io heartbeat, which keeps working when this host is down.
  hostAlerts = pkgs.writeText "host-alerts.yml" (builtins.toJSON {
    groups = [
      {
        name = "hosts";
        rules = [
          (rule "RunnerVmDown" "critical" "5m" ''up{job="github-runner-vm"} == 0'' "The GitHub runner VM is unreachable")
          (rule "DiskFilling" "warning" "15m" "${diskUsage} > 0.85" "{{ $labels.instance }} {{ $labels.mountpoint }} is over 85 % full")
          (rule "DiskFull" "critical" "5m" "${diskUsage} > 0.90" "{{ $labels.instance }} {{ $labels.mountpoint }} is over 90 % full")
          (rule "RunnerOffline" "warning" "10m" "${runnerActive} == 0" "{{ $labels.name }} has been inactive for 10 minutes")
          (rule "RunnerOfflineLong" "critical" "30m" "${runnerActive} == 0" "{{ $labels.name }} has been inactive for 30 minutes")
          (rule "NvmeCriticalWarning" "critical" "5m" "smartctl_device_critical_warning > 0" "{{ $labels.device }} reports a SMART critical warning")
        ];
      }
    ];
  });

  scrape = job: targets: {
    job_name = job;
    static_configs = [{inherit targets;}];
  };
in {
  services.onepassword-secrets.secrets = {
    grafanaSecretKey = {
      reference = "op://thekorn-server/grafana/secret-key";
      owner = "grafana";
      group = "grafana";
      mode = "0400";
      services = ["grafana"];
    };
    pushoverUserKey = {
      reference = "op://thekorn-server/pushover/user-key";
      services = ["alertmanager"];
    };
    pushoverAppToken = {
      reference = "op://thekorn-server/pushover/app-token";
      services = ["alertmanager"];
    };
    healthchecksPingUrl = {
      reference = "op://thekorn-server/healthchecks-thekorn-server/ping-url";
    };
  };

  services.prometheus = {
    enable = true;
    listenAddress = "127.0.0.1";
    retentionTime = "365d";
    globalConfig.scrape_interval = "30s";
    ruleFiles = [hostAlerts];
    alertmanagers = [
      {
        static_configs = [{targets = ["127.0.0.1:${toString config.services.prometheus.alertmanager.port}"];}];
      }
    ];
    scrapeConfigs = [
      (scrape "thekorn-server" [
        "127.0.0.1:${toString exporters.node.port}"
        "127.0.0.1:${toString exporters.smartctl.port}"
      ])
      (scrape "github-runner-vm" ["127.0.0.1:${toString guestNodePort}"])
      # Over MagicDNS; shows as down until the mini is on the tailnet.
      (scrape "thekorn-mini" ["thekorn-mini:9100"])
    ];

    alertmanager = {
      enable = true;
      listenAddress = "127.0.0.1";
      # A single instance: no cluster gossip port.
      extraFlags = ["--cluster.listen-address="];
      configuration = {
        route = {
          receiver = "pushover";
          group_by = ["alertname" "instance"];
          routes = [
            {
              matchers = [''severity="critical"''];
              receiver = "pushover-critical";
            }
          ];
        };
        # Alertmanager's default Pushover priority is 2 (emergency, repeats
        # until acknowledged). Critical alerts use 1, which bypasses quiet hours.
        receivers = [
          {
            name = "pushover";
            pushover_configs = [(pushover "0")];
          }
          {
            name = "pushover-critical";
            pushover_configs = [(pushover ''{{ if eq .Status "firing" }}1{{ else }}0{{ end }}'')];
          }
        ];
      };
    };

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
    # Grafana 13 no longer bundles the Prometheus data source.
    declarativePlugins = [pkgs.grafanaPlugins.prometheus];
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
          uid = "prometheus";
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

  systemd.services.alertmanager.serviceConfig.LoadCredential = [
    "pushover-user-key:${secrets.pushoverUserKey}"
    "pushover-app-token:${secrets.pushoverAppToken}"
  ];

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

# Metrics for thekorn-server, thekorn-server-2, their runner VMs and
# thekorn-mini: Prometheus scrapes node_exporter on each, Grafana shows them.
# Everything here listens on loopback; Grafana is published on the tailnet by
# the web front door.
{
  config,
  lib,
  pkgs,
  ...
}: let
  notifications.enable = false;
  secrets = config.services.onepassword-secrets.secretPaths;
  exporters = config.services.prometheus.exporters;
  # Host port forwarded to the runner VM's node_exporter.
  guestNodePort = config.custom.githubRunners.metricsPort;
  runnerHosts = import ./runner-hosts.nix;
  # The other runner hosts with a VM, scraped over MagicDNS (their default
  # ports). thekorn-mini has its own scrape job below.
  remoteRunnerHosts = lib.filterAttrs (host: h: host != "thekorn-server" && h.vm) runnerHosts;
  vmJobs = lib.concatStringsSep "|" (lib.mapAttrsToList (_: h: h.vmJob) (lib.filterAttrs (_: h: h.vm) runnerHosts));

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

  # Alertmanager reads the Pushover keys as systemd credentials.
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
  # macOS mounts each iOS simulator runtime as a read-only cryptex image
  # under this path, always about 97 % full.
  diskFilter = ''fstype!~"tmpfs|ramfs|vfat|9p",mountpoint!~"/private/var/run/com\\.apple\\.security\\.cryptexd/.*"'';
  diskUsage = "1 - node_filesystem_avail_bytes{${diskFilter}} / node_filesystem_size_bytes{${diskFilter}}";
  # Runners on a schedule (ci_runners_open == 0) are meant to be down.
  runnerActive = ''node_systemd_unit_state{job=~"${vmJobs}",name=~"github-runner-.*",state="active"}'';
  runnerClosed = "on(job) ci_runners_open == 0";
  # thekorn-mini's runners are launchd daemons; a launchd job there reports
  # them as ci_runner_up, with the same `name` as the systemd units.
  runnerDown = "(${runnerActive} == 0 unless ${runnerClosed}) or ci_runner_up == 0";
  # Only a VM that has been up in the last 30 days: a runner host that isn't
  # installed yet stays quiet.
  vmDown = ''up{job=~"${vmJobs}"} == 0 and on(job) max_over_time(up{job=~"${vmJobs}"}[30d]) == 1'';
  # thekorn-server, thekorn-server-2 and thekorn-mini being down is reported
  # by their healthchecks.io heartbeats, which keep working when this host is
  # down.
  hostAlerts = pkgs.writeText "host-alerts.yml" (builtins.toJSON {
    groups = [
      {
        name = "hosts";
        rules = [
          (rule "RunnerVmDown" "critical" "5m" vmDown "{{ $labels.job }} (GitHub runner VM) is unreachable")
          (rule "DiskFilling" "warning" "15m" "${diskUsage} > 0.85" "{{ $labels.instance }} {{ $labels.mountpoint }} is over 85 % full")
          (rule "DiskFull" "critical" "5m" "${diskUsage} > 0.90" "{{ $labels.instance }} {{ $labels.mountpoint }} is over 90 % full")
          (rule "RunnerOffline" "warning" "10m" runnerDown "{{ $labels.job }} {{ $labels.name }} has been inactive for 10 minutes")
          (rule "RunnerOfflineLong" "critical" "30m" runnerDown "{{ $labels.job }} {{ $labels.name }} has been inactive for 30 minutes")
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
  services.onepassword-secrets.secrets =
    {
      grafanaSecretKey = {
        reference = "op://thekorn-server/grafana/secret-key";
        owner = "grafana";
        group = "grafana";
        mode = "0400";
        services = ["grafana"];
      };
    }
    // lib.optionalAttrs notifications.enable {
      pushoverUserKey = {
        reference = "op://thekorn-server/pushover/user-key";
        services = ["alertmanager"];
      };
      pushoverAppToken = {
        reference = "op://thekorn-server/pushover/app-token";
        services = ["alertmanager"];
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
    scrapeConfigs =
      [
        (scrape "thekorn-server" [
          "127.0.0.1:${toString exporters.node.port}"
          "127.0.0.1:${toString exporters.smartctl.port}"
        ])
        (scrape "github-runner-vm" ["127.0.0.1:${toString guestNodePort}"])
        # Over MagicDNS; shows as down until the mini is on the tailnet. Its
        # node_exporter also carries the runners' job metrics.
        (scrape "thekorn-mini" ["thekorn-mini:9100"])
      ]
      ++ lib.concatLists (lib.mapAttrsToList (host: h: [
          (scrape host ["${host}:9100" "${host}:9633"])
          (scrape h.vmJob ["${host}:9101"])
        ])
        remoteRunnerHosts);

    alertmanager = {
      enable = true;
      listenAddress = "127.0.0.1";
      # A single instance: no cluster gossip port.
      extraFlags = ["--cluster.listen-address="];
      configuration =
        if notifications.enable
        then {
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
          # Critical alerts bypass quiet hours without repeating until acknowledged.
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
        }
        else {
          route = {
            receiver = "none";
            group_by = ["alertname" "instance"];
          };
          receivers = [{name = "none";}];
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

  systemd.services.alertmanager.serviceConfig.LoadCredential = lib.mkIf notifications.enable [
    "pushover-user-key:${secrets.pushoverUserKey}"
    "pushover-app-token:${secrets.pushoverAppToken}"
  ];
}

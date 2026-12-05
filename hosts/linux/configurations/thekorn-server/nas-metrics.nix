# Metrics for the Synology NAS over SNMPv3: Prometheus asks snmp_exporter on
# loopback to walk nas.thekorn.dev with the upstream modules, and Grafana shows
# them on the "Synology NAS Details" dashboard.
{
  config,
  pkgs,
  ...
}: let
  opnix = config.services.onepassword-secrets;
  exporter = config.services.prometheus.exporters.snmp;
  auth = "synology_v3";

  # snmp_exporter expands environment variables only in the username and
  # passwords, so the protocols are fixed here and must match DSM's Control
  # Panel > Terminal & SNMP > SNMPv3 settings.
  authFile = pkgs.writeText "snmp-auth.yml" (builtins.toJSON {
    auths.${auth} = {
      version = 3;
      security_level = "authPriv";
      username = "\${SNMP_USERNAME}";
      password = "\${SNMP_PASSWORD}";
      auth_protocol = "SHA";
      priv_protocol = "AES";
      priv_password = "\${SNMP_PRIV_PASSWORD}";
    };
  });

  # hrStorage, hrSystem and the ucd modules fill the dashboard's memory, file
  # system, CPU and load panels; synology adds disks, RAID, SMART and services.
  modules = ["system" "if_mib" "hrSystem" "hrStorage" "ucd_la_table" "ucd_memory" "ucd_system_stats" "synology"];

  synologyDashboard =
    pkgs.runCommand "synology-nas-details.json" {
      src = pkgs.fetchurl {
        name = "synology-nas-details-raw.json";
        url = "https://grafana.com/api/dashboards/14284/revisions/10/download";
        sha256 = "0q9055cxqamar2g98g0rrn5j3ddrmar698cclw2hil8cwrwah9zb";
      };
    } ''
      sed -e 's/''${DS_PROMETHEUS}/prometheus/g' -e 's/''${VAR_NASDEVICES}/1/g' $src > $out
    '';
in {
  services.onepassword-secrets = {
    secrets = {
      snmpUsername.reference = "op://thekorn-server/synology-snmp/username";
      snmpPassword.reference = "op://thekorn-server/synology-snmp/password";
      snmpPrivPassword.reference = "op://thekorn-server/synology-snmp/privacy-password";
    };
    templates.snmpExporterEnv = {
      path = "snmp-exporter.env";
      content = ''
        SNMP_USERNAME=${opnix.placeholder.snmpUsername}
        SNMP_PASSWORD=${opnix.placeholder.snmpPassword}
        SNMP_PRIV_PASSWORD=${opnix.placeholder.snmpPrivPassword}
      '';
      mode = "0400";
      services = ["prometheus-snmp-exporter"];
    };
  };

  services.prometheus = {
    exporters.snmp = {
      enable = true;
      listenAddress = "127.0.0.1";
      # The module checks a config only when it is a store path of its own.
      configurationPath = pkgs.runCommand "snmp.yml" {} ''
        cp ${pkgs.prometheus-snmp-exporter.src}/snmp.yml $out
      '';
      extraFlags = ["--config.file=${authFile}"];
      environmentFile = opnix.templatePaths.snmpExporterEnv;
    };
    scrapeConfigs = [
      {
        job_name = "nas";
        metrics_path = "/snmp";
        params = {
          auth = [auth];
          module = modules;
        };
        # Walking the Synology tables takes a few seconds.
        scrape_interval = "1m";
        scrape_timeout = "50s";
        static_configs = [{targets = ["nas.thekorn.dev"];}];
        relabel_configs = [
          {
            source_labels = ["__address__"];
            target_label = "__param_target";
          }
          {
            source_labels = ["__param_target"];
            target_label = "instance";
          }
          {
            target_label = "__address__";
            replacement = "127.0.0.1:${toString exporter.port}";
          }
        ];
      }
    ];
  };

  systemd.services.prometheus-snmp-exporter = {
    after = ["opnix-secrets.service"];
    wants = ["opnix-secrets.service"];
  };

  services.grafana.provision.dashboards.settings.providers = [
    {
      name = "nas";
      options.path = pkgs.linkFarm "grafana-nas-dashboards" [
        {
          name = "synology-nas-details.json";
          path = synologyDashboard;
        }
      ];
    }
  ];
}

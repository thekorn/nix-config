# Attic metrics. atticd has no metrics endpoint and `tailscale serve` keeps no
# request counts, so a timer probes both URLs and reads Attic's SQLite
# database every minute, and node_exporter's textfile collector exports the
# result. Downloads come from each store path's `last_accessed_at`, which Attic
# bumps when it serves the NAR; narinfo lookups and misses are not recorded,
# so there is no hit rate.
{
  config,
  lib,
  pkgs,
  ...
}: let
  metricsDir = "/var/lib/attic-metrics";
  # The NixOS module's default database; root reads it through the
  # /var/lib/atticd symlink to DynamicUser's /var/lib/private/atticd.
  database = "/var/lib/atticd/server.db";
  # Both caches are public, so nix-cache-info answers without a token.
  endpoints = {
    local = "http://127.0.0.1:8080/home/nix-cache-info";
    tailnet = "https://thekorn-server.tail07da8f.ts.net/home/nix-cache-info";
  };
  # Uploads and downloads are counted over this window.
  window = 300;

  # One row per cache, then one row of totals; awk turns them into metrics.
  query = pkgs.writeText "attic-metrics.sql" ''
    .timeout 10000
    .mode tabs
    SELECT 'cache', c.name, c.is_public, coalesce(c.retention_period, -1),
      count(o.id),
      coalesce(sum(n.nar_size), 0),
      count(CASE WHEN unixepoch(o.created_at) > unixepoch('now') - ${toString window} THEN 1 END),
      count(CASE WHEN unixepoch(o.last_accessed_at) > unixepoch('now') - ${toString window} THEN 1 END),
      coalesce(max(unixepoch(o.created_at)), 0)
    FROM cache c
    LEFT JOIN object o ON o.cache_id = c.id
    LEFT JOIN nar n ON n.id = o.nar_id
    WHERE c.deleted_at IS NULL
    GROUP BY c.id;
    SELECT 'total',
      (SELECT count(*) FROM nar WHERE state = 'V'),
      (SELECT coalesce(sum(nar_size), 0) FROM nar WHERE state = 'V'),
      (SELECT count(*) FROM chunk WHERE state = 'V'),
      (SELECT coalesce(sum(file_size), 0) FROM chunk WHERE state = 'V'),
      (SELECT count(*) FROM nar WHERE state = 'P');
  '';

  collect = pkgs.writeShellScript "attic-metrics" ''
    export PATH=${lib.makeBinPath [pkgs.coreutils pkgs.curl pkgs.gawk pkgs.sqlite]}
    out=${metricsDir}/attic.prom
    tmp=$(mktemp "$out.XXXXXX")
    {
      ${lib.concatStrings (lib.mapAttrsToList (name: url: ''
        if t=$(curl -fsS -m 10 -o /dev/null -w '%{time_total}' ${lib.escapeShellArg url}); then
          echo "attic_up{endpoint=\"${name}\"} 1"
          echo "attic_probe_duration_seconds{endpoint=\"${name}\"} $t"
        else
          echo "attic_up{endpoint=\"${name}\"} 0"
        fi
      '')
      endpoints)}
      if [ -f ${database} ] && rows=$(sqlite3 -readonly ${database} < ${query}); then
        echo attic_database_up 1
        echo "attic_database_bytes $(stat -c %s ${database} ${database}-wal 2>/dev/null | awk '{ s += $1 } END { print s + 0 }')"
        echo "$rows" | awk -F '\t' '
          $1 == "cache" {
            l = "{cache=\"" $2 "\"}"
            print "attic_cache_public" l, $3
            if ($4 >= 0) print "attic_cache_retention_seconds" l, $4
            print "attic_cache_paths" l, $5
            print "attic_cache_nar_bytes" l, $6
            print "attic_cache_paths_uploaded_recent" l, $7
            print "attic_cache_paths_downloaded_recent" l, $8
            print "attic_cache_last_upload_timestamp_seconds" l, $9
          }
          $1 == "total" {
            print "attic_nars", $2
            print "attic_nar_bytes", $3
            print "attic_chunks", $4
            print "attic_chunk_bytes", $5
            print "attic_nars_pending_upload", $6
          }'
      else
        echo attic_database_up 0
      fi
      echo "attic_metrics_window_seconds ${toString window}"
      echo "attic_metrics_timestamp_seconds $(date +%s)"
    } > "$tmp"
    chmod 0644 "$tmp"
    mv "$tmp" "$out"
  '';

  prometheus = {
    type = "prometheus";
    uid = "prometheus";
  };
  panel = type: title: w: h: x: y: unit: targets: extra:
    {
      inherit type title;
      datasource = prometheus;
      gridPos = {inherit x y w h;};
      fieldConfig.defaults = {inherit unit;};
      targets =
        lib.imap0 (i: t: {
          refId = lib.elemAt ["A" "B" "C" "D"] i;
          expr = t.expr;
          legendFormat = t.legend or "";
        })
        targets;
    }
    // extra;
  target = expr: legend: {inherit expr legend;};
  upDown = {
    fieldConfig.defaults = {
      unit = "none";
      mappings = [
        {
          type = "value";
          options = {
            "0" = {
              text = "DOWN";
              color = "red";
            };
            "1" = {
              text = "UP";
              color = "green";
            };
          };
        }
      ];
      thresholds = {
        mode = "absolute";
        steps = [
          {
            color = "red";
            value = null;
          }
          {
            color = "green";
            value = 1;
          }
        ];
      };
    };
    options.colorMode = "background";
  };
  # Sizes are informational; without this Grafana colours them red above 80.
  neutral = {
    fieldConfig.defaults = {
      unit = "bytes";
      color = {
        mode = "fixed";
        fixedColor = "blue";
      };
    };
  };
  stat = title: x: y: unit: expr: extra: panel "stat" title 4 4 x y unit [(target expr "")] extra;
  graph = title: x: y: unit: targets: panel "timeseries" title 12 8 x y unit targets {};
  # Hosts whose runner VM reaches Attic through a proxy (not thekorn-mini).
  remoteRunnerHosts = lib.attrNames (lib.filterAttrs (host: h: host != "thekorn-server" && h.vm) (import ./runner-hosts.nix));
  varLib = ''{job="thekorn-server",mountpoint="/var/lib"}'';

  dashboard = {
    title = "Attic";
    uid = "attic";
    tags = ["service"];
    schemaVersion = 39;
    time = {
      from = "now-3h";
      to = "now";
    };
    panels =
      lib.imap0 (i: p: p // {id = i + 1;}) [
        (stat "Attic (loopback)" 0 0 "none" ''attic_up{endpoint="local"}'' upDown)
        (stat "Attic (tailnet)" 4 0 "none" ''attic_up{job="thekorn-server",endpoint="tailnet"}'' upDown)
        (stat "atticd.service" 8 0 "none" ''node_systemd_unit_state{job="thekorn-server",name="atticd.service",state="active"}'' upDown)
        (stat "Chunks on disk" 12 0 "bytes" "attic_chunk_bytes" neutral)
        (stat "Database" 16 0 "bytes" "attic_database_bytes" neutral)
        (stat "/var/lib free" 20 0 "bytes" "node_filesystem_avail_bytes${varLib}" neutral)
        (graph "Store paths per cache" 0 4 "short" [(target "attic_cache_paths" "{{cache}}")])
        (graph "NAR size per cache (uncompressed)" 12 4 "bytes" [(target "attic_cache_nar_bytes" "{{cache}}")])
        (graph "Paths uploaded (last 5 min)" 0 12 "short" [(target "attic_cache_paths_uploaded_recent" "{{cache}}")])
        (graph "Paths downloaded (last 5 min, distinct)" 12 12 "short" [(target "attic_cache_paths_downloaded_recent" "{{cache}}")])
        (graph "Storage" 0 20 "bytes" [
          (target "attic_nar_bytes" "NARs (uncompressed, deduplicated)")
          (target "attic_chunk_bytes" "chunks on disk (zstd)")
          (target "attic_database_bytes" "database")
        ])
        (graph "Probe latency" 12 20 "s" [(target "attic_probe_duration_seconds" "{{job}}: {{endpoint}}")])
      ]
      # The other runner hosts probe Attic over the tailnet and through the proxy
      # their runner VM uses (../thekorn-server-2/attic-proxy.nix).
      ++ lib.concatLists (lib.imap0 (i: host: [
          (panel "stat" "${host}: Attic (tailnet)" 6 4 (i * 12) 28 "none" [(target ''attic_up{job="${host}",endpoint="tailnet"}'' "")] upDown)
          (panel "stat" "${host}: runner proxy" 6 4 (i * 12 + 6) 28 "none" [(target ''attic_up{job="${host}",endpoint="runner-proxy"}'' "")] upDown)
        ])
        remoteRunnerHosts);
  };

  rule = alert: severity: for: expr: summary: {
    inherit alert expr for;
    labels.severity = severity;
    annotations.summary = summary;
  };
  # Clients fall back to cache.nixos.org and building, so the tailnet path
  # alone being down is a warning; atticd itself down is critical.
  alerts = pkgs.writeText "attic-alerts.yml" (builtins.toJSON {
    groups = [
      {
        name = "attic";
        rules = [
          (rule "AtticDown" "critical" "3m" ''attic_up{endpoint="local"} == 0 or node_systemd_unit_state{job="thekorn-server",name="atticd.service",state="active"} == 0'' "Attic is down on thekorn-server")
          (rule "AtticTailnetDown" "warning" "5m" ''attic_up{job="thekorn-server",endpoint="tailnet"} == 0 and on() attic_up{endpoint="local"} == 1'' "Attic runs, but https://thekorn-server.tail07da8f.ts.net doesn't answer")
          # Probes from the other runner hosts (job = host).
          (rule "AtticUnreachable" "warning" "5m" ''attic_up{job!="thekorn-server",endpoint="tailnet"} == 0 and on() attic_up{endpoint="local"} == 1'' "Attic runs, but {{ $labels.job }} can't reach it over the tailnet")
          (rule "AtticRunnerProxyDown" "warning" "5m" ''attic_up{endpoint="runner-proxy"} == 0 and on(job) attic_up{endpoint="tailnet"} == 1'' "{{ $labels.job }} reaches Attic, but its runner VM's proxy on 127.0.0.1:8080 doesn't")
          (rule "AtticMetricsStale" "warning" "10m" "time() - attic_metrics_timestamp_seconds > 300 or attic_database_up == 0" "Attic metrics haven't updated for 5 minutes")
        ];
      }
    ];
  });
in {
  systemd.tmpfiles.rules = ["d ${metricsDir} 0755 root root -"];

  systemd.services.attic-metrics = {
    description = "Write Attic metrics for node_exporter";
    after = ["atticd.service"];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = collect;
      # Keeps Attic's state read-only: a root-owned server.db-shm created while
      # atticd is stopped would lock atticd out of its own database.
      ProtectSystem = "strict";
      ReadWritePaths = [metricsDir];
      PrivateTmp = true;
    };
  };
  systemd.timers.attic-metrics = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnBootSec = "1min";
      OnUnitActiveSec = "1min";
    };
  };

  services.prometheus = {
    exporters.node.extraFlags = ["--collector.textfile.directory=${metricsDir}"];
    ruleFiles = [alerts];
  };

  services.grafana.provision.dashboards.settings.providers = [
    {
      name = "attic";
      options.path = pkgs.linkFarm "grafana-attic-dashboards" [
        {
          name = "attic.json";
          path = pkgs.writeText "attic.json" (builtins.toJSON dashboard);
        }
      ];
    }
  ];
}

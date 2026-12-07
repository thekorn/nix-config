# Attic runs on thekorn-server. The runner guest isn't on the tailnet and
# reaches the cache at http://10.0.2.2:8080 (QEMU's alias for the host's
# loopback), as on thekorn-server, so a proxy on loopback forwards that to
# https://thekorn-server.<tailnet>. Attic accepts only its tailnet name, which
# the proxy sends as Host.
#
# A one-minute probe checks both paths for the Attic dashboard and alerts:
# attic_up{endpoint="tailnet"} and attic_up{endpoint="runner-proxy"}.
{
  lib,
  pkgs,
  ...
}: let
  attic = "thekorn-server.tail07da8f.ts.net";
  textfile = "/var/lib/node-exporter-textfiles/attic.prom";
  endpoints = {
    tailnet = "https://${attic}/home/nix-cache-info";
    runner-proxy = "http://127.0.0.1:8080/home/nix-cache-info";
  };
  probe = pkgs.writeShellScript "attic-probe" ''
    export PATH=${lib.makeBinPath [pkgs.coreutils pkgs.curl]}
    tmp=$(mktemp "${textfile}.XXXXXX")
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
    } > "$tmp"
    chmod 0644 "$tmp"
    mv "$tmp" ${textfile}
  '';
in {
  services.nginx = {
    enable = true;
    virtualHosts.attic-proxy = {
      listen = [
        {
          addr = "127.0.0.1";
          port = 8080;
        }
      ];
      locations."/".extraConfig = ''
        # Resolved per request through MagicDNS, so nginx starts before the
        # tailnet is up.
        resolver 100.100.100.100 valid=60s;
        set $attic https://${attic};
        proxy_pass $attic;
        proxy_set_header Host ${attic};
        proxy_ssl_server_name on;
        proxy_ssl_name ${attic};
        # Pushes stream NAR chunks of any size.
        client_max_body_size 0;
        proxy_request_buffering off;
        proxy_buffering off;
        proxy_read_timeout 600s;
        proxy_send_timeout 600s;
      '';
    };
  };
  systemd.services.attic-probe = {
    description = "Probe Attic on the tailnet and through the runner proxy";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = probe;
    };
  };
  systemd.timers.attic-probe = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnBootSec = "1min";
      OnUnitActiveSec = "1min";
    };
  };
}

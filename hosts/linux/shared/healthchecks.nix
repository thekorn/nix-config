# Heartbeat to healthchecks.io: it alerts when the pings stop, which nothing on
# the host itself can do. The ping URL comes from the host's own vault.
{
  config,
  lib,
  pkgs,
  ...
}: let
  host = config.networking.hostName;
in {
  services.onepassword-secrets.secrets.healthchecksPingUrl = {
    reference = "op://${host}/healthchecks-${host}/ping-url";
  };

  systemd.services.healthchecks-ping = {
    description = "Ping healthchecks.io";
    after = ["network-online.target" "opnix-secrets.service"];
    wants = ["network-online.target"];
    serviceConfig.Type = "oneshot";
    script = ''
      ${lib.getExe pkgs.curl} -fsS -m 10 --retry 3 -o /dev/null "$(cat ${config.services.onepassword-secrets.secretPaths.healthchecksPingUrl})"
    '';
  };
  systemd.timers.healthchecks-ping = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnBootSec = "2min";
      OnUnitActiveSec = "5min";
    };
  };
}

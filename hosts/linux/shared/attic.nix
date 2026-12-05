# Attic listens on loopback only. Tailnet machines reach it through the
# server's own Tailscale node (`tailscale serve`), and the runner VM through
# QEMU's host alias 10.0.2.2.
{
  config,
  lib,
  pkgs,
  ...
}: let
  opnix = config.services.onepassword-secrets;
  tailnetHost = "thekorn-server.tail07da8f.ts.net";
in {
  # The JWT signing secret comes from 1Password, so client tokens stay valid
  # across reinstalls. Attic keeps each cache's Nix signing key in its database.
  services.onepassword-secrets = {
    secrets.atticJwtSecret = {
      reference = "op://thekorn-server/atticd/jwt-secret-base64";
      services = ["atticd"];
    };
    templates.atticdEnv = {
      path = "atticd.env";
      content = ''
        ATTIC_SERVER_TOKEN_RS256_SECRET_BASE64=${opnix.placeholder.atticJwtSecret}
      '';
      services = ["atticd"];
    };
  };

  services.atticd = {
    enable = true;
    environmentFile = opnix.templatePaths.atticdEnv;

    settings = {
      listen = "127.0.0.1:8080";
      # 127.0.0.1:8080 lets local health checks (Glance) reach it directly.
      allowed-hosts = [tailnetHost "10.0.2.2:8080" "127.0.0.1:8080"];
      api-endpoint = "https://${tailnetHost}/";

      compression.type = "zstd";
      garbage-collection = {
        interval = "1 day";
        # Caches can override this, e.g. `attic cache configure ci --retention-period 14d`.
        default-retention-period = "60 days";
      };
    };
  };

  # Publish Attic at https://thekorn-server.tail07da8f.ts.net on the system
  # node. The serve config persists in tailscaled's state; this re-applies it.
  systemd.services.tailscale-serve-attic = {
    description = "Publish Attic on the tailnet";
    after = ["tailscaled-autoconnect.service" "atticd.service"];
    wants = ["tailscaled-autoconnect.service"];
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      # Keep trying until the node is logged in, instead of giving up when
      # tailscaled-autoconnect failed at boot.
      Restart = "on-failure";
      RestartSec = 30;
      ExecStart = "${lib.getExe config.services.tailscale.package} serve --bg --https=443 http://127.0.0.1:8080";
    };
  };

  environment.systemPackages = [pkgs.attic-client];
}

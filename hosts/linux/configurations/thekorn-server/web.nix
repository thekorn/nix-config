# Web front door: Caddy with the caddy-tailscale plugin gives each service its
# own tailnet node and ts.net certificate, and nothing listens on the LAN.
# One list drives both the Caddy sites and the Glance landing page.
{
  config,
  lib,
  pkgs,
  ...
}: let
  tailnet = "tail07da8f.ts.net";
  opnix = config.services.onepassword-secrets;
  glancePort = 8090;
  grafanaPort = config.services.grafana.settings.server.http_port;

  # name = tailnet node name. `port` is proxied by Caddy; `url` is a link only.
  services = {
    grafana = {
      title = "Grafana";
      port = grafanaPort;
      check = "http://127.0.0.1:${toString grafanaPort}/api/health";
      # Signs you in with your Tailscale identity.
      tailscaleAuth = true;
    };
    attic = {
      title = "Attic";
      url = "https://thekorn-server.${tailnet}/";
      check = "http://127.0.0.1:8080/";
    };
    nas = {
      title = "NAS";
      url = "https://nas.thekorn.dev/";
      check = "https://nas.thekorn.dev/";
    };
  };
  proxied = lib.filterAttrs (_: s: s ? port) services;
  urlOf = name: s: s.url or "https://${name}.${tailnet}/";

  site = node: port: auth: ''
    bind tailscale/${node}
    ${lib.optionalString auth ''
      tailscale_auth
    ''}
    reverse_proxy 127.0.0.1:${toString port} {
      ${lib.optionalString auth ''
      header_up X-Webauth-User {http.auth.user.tailscale_login}
      header_up X-Webauth-Email {http.auth.user.tailscale_user}
      header_up X-Webauth-Name {http.auth.user.tailscale_name}
      header_up X-Webauth-Role Viewer
    ''}
    }
  '';
in {
  # The OAuth client secret (tag:server, tag:web) also registers Caddy's nodes.
  services.onepassword-secrets.templates.caddyEnv = {
    path = "caddy.env";
    content = ''
      TS_AUTHKEY=${opnix.placeholder.tailscaleOauthSecret}?ephemeral=false&preauthorized=true
    '';
    owner = "caddy";
    group = "caddy";
    mode = "0400";
    services = ["caddy"];
  };

  services.caddy = {
    enable = true;
    package = pkgs.caddy.withPlugins {
      plugins = ["github.com/tailscale/caddy-tailscale@v0.0.0-20260826180304-de41b249af4f"];
      hash = "sha256-rEHeikLdkqExyUj2yB/RNyU4nknsAaBWjtRDVQYqWjw=";
    };
    environmentFile = opnix.templatePaths.caddyEnv;
    globalConfig = ''
      tailscale {
        state_dir ${config.services.caddy.dataDir}/tailscale
        tags tag:web
      }
    '';
    virtualHosts =
      {
        "https://lab.${tailnet}".extraConfig = site "lab" glancePort false;
      }
      // lib.mapAttrs' (name: s:
        lib.nameValuePair "https://${name}.${tailnet}" {
          extraConfig = site name s.port (s.tailscaleAuth or false);
        })
      proxied;
  };
  systemd.services.caddy = {
    after = ["opnix-secrets.service"];
    wants = ["opnix-secrets.service"];
  };

  # Caddy passes the Tailscale user; Grafana trusts it only from loopback.
  services.grafana.settings = {
    server.root_url = "https://grafana.${tailnet}/";
    "auth.proxy" = {
      enabled = true;
      header_name = "X-Webauth-User";
      header_property = "username";
      headers = "Email:X-Webauth-Email Name:X-Webauth-Name Role:X-Webauth-Role";
      whitelist = "127.0.0.1, ::1";
      auto_sign_up = true;
    };
    # Grafana is configured only in this repo, so the web UI is read-only:
    # every user is a Viewer, synced from the Role header on each sign-in.
    users.auto_assign_org_role = "Viewer";
    # Alerts go through Alertmanager; this drops Grafana's Alerting section.
    unified_alerting.enabled = false;
    # The legacy folder list has no "My team folders" entry.
    feature_toggles.foldersAppPlatformAPI = false;
  };

  services.glance = {
    enable = true;
    settings = {
      server = {
        host = "127.0.0.1";
        port = glancePort;
      };
      pages = [
        {
          name = "Home lab";
          columns = [
            {
              size = "full";
              widgets = [
                {
                  type = "monitor";
                  title = "Services";
                  cache = "1m";
                  sites =
                    lib.mapAttrsToList (name: s: {
                      inherit (s) title;
                      url = urlOf name s;
                      check-url = s.check;
                    })
                    services;
                }
                {
                  type = "monitor";
                  title = "Hosts";
                  cache = "1m";
                  sites = [
                    {
                      title = "thekorn-server";
                      url = "https://grafana.${tailnet}/";
                      check-url = "http://127.0.0.1:9100/metrics";
                    }
                    {
                      title = "thekorn-mini";
                      url = "https://grafana.${tailnet}/";
                      check-url = "http://thekorn-mini:9100/metrics";
                    }
                    {
                      title = "thekorn-kvm";
                      url = "https://thekorn-kvm.${tailnet}/#/";
                      # GLKVM serves a self-signed cert for "localhost".
                      allow-insecure = true;
                    }
                  ];
                }
                {
                  type = "server-stats";
                  servers = [
                    {
                      type = "local";
                      name = "thekorn-server";
                    }
                  ];
                }
              ];
            }
          ];
        }
      ];
    };
  };
}

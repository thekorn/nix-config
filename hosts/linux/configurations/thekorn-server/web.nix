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

  # Glance replaces ${VAR} anywhere in its config with values from glance.env.
  env = name: "\${${name}}";

  # Every tailnet node with its address, last-seen time and key expiry.
  tailscaleTemplate = ''
    <ul class="list list-gap-14">
    {{ range .JSON.Array "devices" }}
      <li>
        <div class="flex justify-between items-center">
          <span class="size-h4 color-highlight">{{ replaceAll ".${tailnet}" "" (.String "name") }}</span>
          <span class="size-h5">{{ .String "addresses.0" }}</span>
        </div>
        <ul class="list-horizontal-text size-h6">
          <li>seen {{ if .Bool "connectedToControl" }}now{{ else }}<span {{ .String "lastSeen" | parseRelativeTime "rfc3339" }}></span> ago{{ end }}</li>
          <li>key {{ $expiry := .String "keyExpiry" }}{{ if or (.Bool "keyExpiryDisabled") (eq $expiry "") (findMatch "^0001" $expiry) }}never expires{{ else }}expires <span {{ parseRelativeTime "rfc3339" $expiry }}></span>{{ end }}</li>
        </ul>
      </li>
    {{ end }}
    </ul>
  '';

  githubActions = repo: {
    type = "custom-api";
    title = repo;
    title-url = "https://github.com/thekorn/${repo}/actions";
    url = "https://api.github.com/repos/thekorn/${repo}/actions/runs";
    cache = "5m";
    parameters = {
      branch = "main";
      exclude_pull_requests = true;
      per_page = 6;
    };
    headers = {
      Authorization = "Bearer ${env "GITHUB_TOKEN"}";
      Accept = "application/vnd.github+json";
    };
    template = builtins.readFile ./glance/github-actions.html;
  };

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

  # API keys for the Glance widgets. systemd reads the file as root before
  # starting Glance's DynamicUser.
  services.onepassword-secrets = {
    secrets = {
      glanceTailscaleApiKey.reference = "op://thekorn-server/glance-tailscale-api-key/credential";
      glanceSynologyUsername.reference = "op://thekorn-server/glance-synology/username";
      glanceSynologyPassword.reference = "op://thekorn-server/glance-synology/password";
      glanceUnifiHost.reference = "op://thekorn-server/glance-unifi/host";
      glanceUnifiApiKey.reference = "op://thekorn-server/glance-unifi/credential";
      glanceHealthchecksApiKey.reference = "op://thekorn-server/glance-healthchecks/credential";
    };
    templates.glanceEnv = {
      path = "glance.env";
      content = ''
        GITHUB_TOKEN=${opnix.placeholder.grafanaGithubToken}
        TAILSCALE_API_KEY=${opnix.placeholder.glanceTailscaleApiKey}
        SYNOLOGY_USERNAME=${opnix.placeholder.glanceSynologyUsername}
        SYNOLOGY_PASSWORD=${opnix.placeholder.glanceSynologyPassword}
        UNIFI_CONSOLE_IP=${opnix.placeholder.glanceUnifiHost}
        UNIFI_API_KEY=${opnix.placeholder.glanceUnifiApiKey}
        HEALTHCHECKS_API_KEY=${opnix.placeholder.glanceHealthchecksApiKey}
      '';
      mode = "0400";
      services = ["glance"];
    };
  };
  systemd.services.glance = {
    after = ["opnix-secrets.service"];
    wants = ["opnix-secrets.service"];
  };

  services.glance = {
    enable = true;
    environmentFile = opnix.templatePaths.glanceEnv;
    settings = {
      server = {
        host = "127.0.0.1";
        port = glancePort;
      };
      # Gruvbox Dark from Glance's docs/themes.md.
      theme = {
        background-color = "0 0 16";
        primary-color = "43 59 81";
        positive-color = "61 66 44";
        negative-color = "6 96 59";
      };
      pages = [
        {
          name = "Home lab";
          columns = [
            {
              size = "small";
              widgets = [
                {
                  type = "server-stats";
                  servers = [
                    {
                      type = "local";
                      name = "thekorn-server";
                    }
                    {
                      # glance-agent (../thekorn-server-2/monitoring.nix).
                      type = "remote";
                      name = "thekorn-server-2";
                      url = "http://thekorn-server-2:27973";
                    }
                    {
                      # glance-agent (../../../darwin/thekornMini.nix).
                      type = "remote";
                      name = "thekorn-mini";
                      url = "http://thekorn-mini:27973";
                    }
                  ];
                }
                {
                  type = "custom-api";
                  title = "NAS";
                  title-url = "https://nas.thekorn.dev/";
                  cache = "5m";
                  options.url = "https://nas.thekorn.dev";
                  template = builtins.readFile ./glance/synology.html;
                }
                {
                  type = "custom-api";
                  title = "UniFi";
                  cache = "1m";
                  # The console serves a self-signed certificate.
                  allow-insecure = true;
                  url = "https://${env "UNIFI_CONSOLE_IP"}/proxy/network/api/stat/sites";
                  headers = {
                    X-API-KEY = env "UNIFI_API_KEY";
                    Accept = "application/json";
                  };
                  template = builtins.readFile ./glance/unifi.html;
                }
                {
                  type = "custom-api";
                  title = "Tailscale";
                  title-url = "https://login.tailscale.com/admin/machines";
                  cache = "1m";
                  url = "https://api.tailscale.com/api/v2/tailnet/-/devices";
                  headers.Authorization = "Bearer ${env "TAILSCALE_API_KEY"}";
                  template = tailscaleTemplate;
                }
              ];
            }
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
                      title = "thekorn-server-2";
                      url = "https://grafana.${tailnet}/";
                      check-url = "http://thekorn-server-2:9100/metrics";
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
                  type = "group";
                  # Each repository once, whichever runner hosts serve it.
                  widgets = map githubActions (lib.unique (lib.concatMap builtins.attrNames (builtins.attrValues (import ../../shared/github-runners/runners.nix))));
                }
              ];
            }
            {
              size = "small";
              widgets = [
                {
                  type = "custom-api";
                  title = "Weather";
                  body-type = "string";
                  cache = "1h";
                  options.location = "Munich, Germany";
                  template = builtins.readFile ./glance/weather.html;
                }
                {
                  type = "custom-api";
                  title = "Healthchecks";
                  title-url = "https://healthchecks.io/";
                  cache = "5m";
                  url = "https://healthchecks.io/api/v3/checks/";
                  headers.X-Api-Key = env "HEALTHCHECKS_API_KEY";
                  template = builtins.readFile ./glance/healthchecks.html;
                }
              ];
            }
          ];
        }
      ];
    };
  };
}

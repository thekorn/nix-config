{config, ...}: {
  # The host's system node, named after the host and tagged tag:server. It enrolls with an
  # OAuth client secret, which doesn't expire like an auth key does.
  services.onepassword-secrets.secrets.tailscaleOauthSecret = {
    reference = "op://${config.networking.hostName}/tailscale-oauth/credential";
    services = ["tailscaled-autoconnect"];
  };

  services.tailscale = {
    enable = true;
    openFirewall = true;
    authKeyFile = config.services.onepassword-secrets.secretPaths.tailscaleOauthSecret;
    authKeyParameters = {
      ephemeral = false;
      preauthorized = true;
    };
    extraUpFlags = ["--advertise-tags=tag:server"];
  };
}

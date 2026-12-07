# Base of the NixOS home servers (thekorn-server, thekorn-server-2), on top of
# ./base.nix: root SSH access, thekorn's home-manager profile and rex on its own
# Tailscale node `<host>-rex`, which enrolls with an auth key from the host's
# vault.
{
  config,
  users,
  ...
}: let
  host = config.networking.hostName;
in {
  # Root takes the same key, so a fresh install can be reached for recovery
  # and nixos-anywhere without a password. thekorn's sudo password is set
  # once with `passwd` (users are mutable).
  users.users.root.openssh.authorizedKeys.keys = config.users.users.${users.private}.openssh.authorizedKeys.keys;

  home-manager.users.${users.private} = {
    imports = [
      ../../../home/shared/profiles/linux-server.nix
      ../../../home/shared/private.nix
    ];

    custom.git.commitMessageModel = "gpt-5.6-luna";
    custom.rex.enable = true;
    services.rex.enable = true;
    # Rex runs its own Tailscale node next to the host's system node, and
    # enrolls with a one-time auth key.
    services.rex.tailscale = {
      enable = true;
      hostname = "${host}-rex";
      authKeyFile = config.services.onepassword-secrets.secretPaths.rexTailscaleAuthKey;
    };
  };

  services.onepassword-secrets.secrets.rexTailscaleAuthKey = {
    reference = "op://${host}/rex-tailscale-auth-key/credential";
    owner = users.private;
    group = "users";
    mode = "0400";
  };
}

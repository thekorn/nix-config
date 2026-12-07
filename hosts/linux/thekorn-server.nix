{
  config,
  inputs,
  users,
  ...
}: {
  imports = [
    inputs.disko.nixosModules.disko
    ./configurations/thekorn-server/attic-metrics.nix
    ./configurations/thekorn-server/disko.nix
    ./configurations/thekorn-server/ci-metrics.nix
    ./configurations/thekorn-server/hardware-configuration.nix
    ./configurations/thekorn-server/monitoring.nix
    ./configurations/thekorn-server/nas-metrics.nix
    ./configurations/thekorn-server/runner-vms.nix
    ./configurations/thekorn-server/secrets.nix
    ./configurations/thekorn-server/tailscale.nix
    ./configurations/thekorn-server/web.nix
    ./shared/attic.nix
    ./shared/virtualisation.nix
  ];

  system.stateVersion = "25.11";

  # Root takes the same key, so a fresh install can be reached for recovery
  # and nixos-anywhere without a password. thekorn's sudo password is set
  # once with `passwd` (users are mutable).
  users.users.root.openssh.authorizedKeys.keys = config.users.users.${users.private}.openssh.authorizedKeys.keys;

  home-manager.users.${users.private} = {
    imports = [
      ../../home/shared/profiles/linux-server.nix
      ../../home/shared/private.nix
    ];

    custom.git.commitMessageModel = "gpt-5.6-luna";
    custom.rex.enable = true;
    services.rex.enable = true;
    # Rex runs its own Tailscale node next to the system node
    # `thekorn-server`, and enrolls with a one-time auth key.
    services.rex.tailscale = {
      enable = true;
      hostname = "thekorn-server-rex";
      authKeyFile = config.services.onepassword-secrets.secretPaths.rexTailscaleAuthKey;
    };
  };

  services.onepassword-secrets.secrets.rexTailscaleAuthKey = {
    reference = "op://thekorn-server/rex-tailscale-auth-key/credential";
    owner = users.private;
    group = "users";
    mode = "0400";
  };
}

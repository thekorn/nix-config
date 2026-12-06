# Base of the NixOS home servers (thekorn-server, thekorn-server-2): boot,
# locale, SSH, thekorn's home-manager profile and rex on its own Tailscale
# node `<host>-rex`, which enrolls with an auth key from the host's vault.
{
  config,
  lib,
  pkgs,
  users,
  ...
}: let
  host = config.networking.hostName;
in {
  nixpkgs.config.allowUnfree = true;

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  networking.networkmanager.enable = true;

  time.timeZone = "Europe/Berlin";

  i18n = {
    defaultLocale = "en_US.UTF-8";
    extraLocaleSettings = {
      LC_ADDRESS = "de_DE.UTF-8";
      LC_IDENTIFICATION = "de_DE.UTF-8";
      LC_MEASUREMENT = "de_DE.UTF-8";
      LC_MONETARY = "de_DE.UTF-8";
      LC_NAME = "de_DE.UTF-8";
      LC_NUMERIC = "de_DE.UTF-8";
      LC_PAPER = "de_DE.UTF-8";
      LC_TELEPHONE = "de_DE.UTF-8";
      LC_TIME = "de_DE.UTF-8";
    };
  };

  programs.zsh.enable = true;
  programs.nix-ld.enable = true;

  environment.shells = with pkgs; [bash zsh];
  environment.systemPackages = with pkgs; [
    neovim
    wget
  ];

  # Root takes the same key, so a fresh install can be reached for recovery
  # and nixos-anywhere without a password. thekorn's sudo password is set
  # once with `passwd` (users are mutable).
  users.users.root.openssh.authorizedKeys.keys = config.users.users.${users.private}.openssh.authorizedKeys.keys;

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "prohibit-password";
    };
  };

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

  # dbus-broker does not reload reliably during remote activation; failed
  # reloads make nixos-rebuild exit non-zero even when the system switched.
  systemd.services.dbus-broker = {
    reloadIfChanged = lib.mkForce false;
    restartIfChanged = lib.mkForce false;
  };
  systemd.user.services.dbus-broker = {
    reloadIfChanged = lib.mkForce false;
    restartIfChanged = lib.mkForce false;
  };

  nix.settings.experimental-features = ["nix-command" "flakes"];
}

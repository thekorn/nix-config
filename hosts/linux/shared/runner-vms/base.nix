{
  config,
  lib,
  ...
}: {
  imports = [
    ../home.private.nix
    ../../../shared/attic-cache.nix
  ];

  system.stateVersion = "25.11";
  time.timeZone = "Europe/Berlin";
  networking.useDHCP = true;
  programs.zsh.enable = true;
  programs.nix-ld.enable = true;
  security.sudo.wheelNeedsPassword = false;
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };
  nix.settings.experimental-features = ["nix-command" "flakes"];

  # Each rebuild boots a new read-only store disk, but the Nix database on the
  # persistent root still registers paths from earlier disks. Nix then treats
  # those vanished paths as valid and never fetches them again, so builds that
  # share them (such as an older bash) fail with "No such file or directory".
  # Drop vanished registrations and re-fetch those that present paths reference.
  systemd.services.nix-store-reconcile = {
    description = "Reconcile the Nix database with the current store disk";
    wantedBy = ["multi-user.target"];
    before = ["nix-daemon.service"];
    wants = ["network-online.target"];
    after = ["network-online.target"];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${config.nix.package.out}/bin/nix-store --verify --repair";
    };
  };

  microvm = {
    hypervisor = "qemu";
    vcpu = lib.mkDefault 4;
    mem = lib.mkDefault 8192;
    # Ship the guest closure as a disk, never expose host filesystems.
    storeOnDisk = true;
    shares = [];
    writableStoreOverlay = "/nix/.rw-store";
    volumes = [
      {
        image = "root.img";
        label = "root";
        mountPoint = "/";
        size = 65536;
      }
    ];
  };
}

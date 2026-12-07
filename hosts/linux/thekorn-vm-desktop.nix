{
  pkgs,
  users,
  ...
}: {
  imports = [
    ./configurations/thekorn-vm-desktop/hardware-configuration.nix
  ];

  system.stateVersion = "26.05";

  services.xserver.xkb = {
    layout = "us";
    variant = "";
  };

  hardware.graphics.enable = true;

  programs.hyprland = {
    enable = true;
    withUWSM = true;
    xwayland.enable = true;
  };

  services.displayManager = {
    defaultSession = "hyprland-uwsm";
    autoLogin = {
      enable = true;
      user = users.private;
    };
    sddm = {
      enable = true;
      wayland.enable = true;
    };
  };

  security.polkit.enable = true;

  environment.sessionVariables = {
    AQ_NO_HARDWARE_CURSORS = "1";
    WLR_RENDERER_ALLOW_SOFTWARE = "1";
    WLR_NO_HARDWARE_CURSORS = "1";
  };

  fonts.packages = with pkgs; [
    nerd-fonts.jetbrains-mono
  ];

  home-manager.users.${users.private} = {
    imports = [
      ../../home/shared/profiles/linux-vm-desktop.nix
    ];

    custom.git.commitMessageModel = "gpt-5.6-luna";
  };
}

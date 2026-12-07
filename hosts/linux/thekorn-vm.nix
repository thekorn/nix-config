{users, ...}: {
  imports = [
    ./configurations/thekorn-vm/hardware-configuration.nix
  ];

  system.stateVersion = "25.11";

  home-manager.users.${users.private} = {
    imports = [
      ../../home/shared/profiles/linux-vm.nix
    ];

    custom.git.commitMessageModel = "gpt-5.6-luna";
  };
}
